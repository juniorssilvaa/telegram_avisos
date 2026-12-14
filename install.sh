#!/usr/bin/env bash
# Instalador Telegram Avisos (VPS / Linux)
# Uso (depois de subir o projeto na VPS):
#   chmod +x install.sh && ./install.sh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

echo "========================================"
echo "  Telegram Avisos — instalador VPS"
echo "========================================"
echo

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERRO: python3 não encontrado. Instale com: sudo apt install -y python3 python3-venv python3-pip"
  exit 1
fi

PYTHON_BIN="$(command -v python3)"
echo "Python: $($PYTHON_BIN --version)"

if [[ ! -d .venv ]]; then
  echo "Criando ambiente virtual (.venv)..."
  "$PYTHON_BIN" -m venv .venv
fi

# shellcheck disable=SC1091
source .venv/bin/activate

echo "Instalando dependências..."
python -m pip install --upgrade pip >/dev/null
python -m pip install -r requirements.txt

API_KEY=""
if [[ -f .env ]]; then
  # Reaproveita API_KEY existente, se houver
  API_KEY="$(grep -E '^API_KEY=' .env | head -n1 | cut -d= -f2- | tr -d '\r' || true)"
fi

if [[ -z "${API_KEY}" ]]; then
  API_KEY="$(python -c 'import secrets; print(secrets.token_urlsafe(32))')"
fi

if [[ ! -f .env ]]; then
  if [[ -f .env.example ]]; then
    cp .env.example .env
  else
    cat > .env <<'EOF'
API_KEY=
PROVIDER_NAME=Provedor
TELEGRAM_API_ID=
TELEGRAM_API_HASH=
TELEGRAM_PHONE=+5511999999999
TELEGRAM_SESSION=
HOST=0.0.0.0
PORT=8000
ENABLE_DOCS=false
EOF
  fi
fi

# Garante valores de produção na VPS
export TELEGRAM_AVISOS_API_KEY="$API_KEY"
python - <<'PY'
import os
from pathlib import Path

env_path = Path(".env")
text = env_path.read_text(encoding="utf-8")
lines = text.splitlines()
wanted = {
    "API_KEY": os.environ["TELEGRAM_AVISOS_API_KEY"],
    "HOST": "0.0.0.0",
    "PORT": "8000",
    "ENABLE_DOCS": "false",
}
seen = set()
out = []
for line in lines:
    stripped = line.strip()
    if stripped and not stripped.startswith("#") and "=" in line:
        key = line.split("=", 1)[0].strip()
        if key in wanted:
            out.append(f"{key}={wanted[key]}")
            seen.add(key)
            continue
    out.append(line)
for key, value in wanted.items():
    if key not in seen:
        out.append(f"{key}={value}")
env_path.write_text("\n".join(out).rstrip() + "\n", encoding="utf-8")
try:
    env_path.chmod(0o600)
except OSError:
    pass
PY

# Detecta IP público (melhor esforço)
PUBLIC_IP="$(curl -4 -fsS --max-time 5 ifconfig.me 2>/dev/null || true)"
if [[ -z "$PUBLIC_IP" ]]; then
  PUBLIC_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
fi
if [[ -z "$PUBLIC_IP" ]]; then
  PUBLIC_IP="IP_DA_VPS"
fi

GATEWAY_URL="http://${PUBLIC_IP}:8000/telegram/enviar"

cat <<EOF

========================================
  Instalação concluída
========================================

X-API-Key (copie para o gateway do ERP):
$API_KEY

JSON pronto para colar no ERP / gateway:

{
  "url": "$GATEWAY_URL",
  "timeout": 60,
  "do_post": 1,
  "request_json": 1,
  "ignore_errors": 0,
  "headers": {
    "X-API-Key": "$API_KEY",
    "Content-Type": "application/json",
    "User-Agent": "Telegram"
  },
  "set_to": "telefone",
  "set_msg": "mensagem"
}

Próximos passos:
  1) Edite o .env e preencha TELEGRAM_API_ID, TELEGRAM_API_HASH e TELEGRAM_PHONE
     (obtenha em https://my.telegram.org)
  2) Faça login uma vez:
       source .venv/bin/activate
       python login.py
  3) Suba a API:
       python app.py
     ou em segundo plano:
       nohup python app.py > api.log 2>&1 &

Arquivo .env: $ROOT_DIR/.env
Endpoint local: http://127.0.0.1:8000/telegram/enviar
Endpoint VPS:   $GATEWAY_URL

EOF
