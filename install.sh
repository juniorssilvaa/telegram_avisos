#!/usr/bin/env bash
# Instalador Telegram Avisos (VPS / Linux)
# Uso:
#   chmod +x install.sh && ./install.sh
#
# Não faz apt upgrade (seguro para VPS com outros serviços).
# Porta padrão: 9647

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

APP_PORT="${APP_PORT:-9647}"

echo "========================================"
echo "  Telegram Avisos — instalador VPS"
echo "  Porta: ${APP_PORT}"
echo "========================================"
echo

need_root_apt() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    echo "ERRO: precisa de root/sudo para instalar pacotes do sistema."
    exit 1
  fi
}

install_system_deps() {
  if ! command -v apt-get >/dev/null 2>&1; then
    echo "ERRO: apt-get não encontrado. Instale python3, venv e pip manualmente."
    exit 1
  fi

  echo "[INFO] Instalando apenas pacotes necessários (sem apt upgrade)..."
  need_root_apt apt-get update -y

  local pkgs=(python3 python3-pip python3-venv curl)
  # Pacote venv alinhado à versão do Python (ex.: python3.13-venv no Debian)
  if command -v python3 >/dev/null 2>&1; then
    local py_ver
    py_ver="$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")' 2>/dev/null || true)"
    if [[ -n "${py_ver}" ]]; then
      pkgs+=("python${py_ver}-venv")
    fi
  else
    pkgs+=(python3-venv)
  fi

  need_root_apt apt-get install -y "${pkgs[@]}"
}

ensure_python() {
  if ! command -v python3 >/dev/null 2>&1; then
    install_system_deps
  fi

  PYTHON_BIN="$(command -v python3)"
  echo "Python: $($PYTHON_BIN --version)"

  # Testa se venv/ensurepip funciona; se não, instala deps e tenta de novo
  if ! "$PYTHON_BIN" -c 'import ensurepip' >/dev/null 2>&1; then
    echo "[INFO] python3-venv / ensurepip ausente — instalando..."
    install_system_deps
  fi
}

ensure_python

# Remove .venv quebrado de tentativas anteriores (sem activate / sem python)
if [[ -d .venv ]] && { [[ ! -f .venv/bin/activate ]] || [[ ! -x .venv/bin/python3 ]]; }; then
  echo "[INFO] Removendo .venv incompleto..."
  rm -rf .venv
fi

if [[ ! -d .venv ]]; then
  echo "Criando ambiente virtual (.venv)..."
  # Garante python3-venv antes de criar (Debian precisa disso)
  install_system_deps
  rm -rf .venv
  "$PYTHON_BIN" -m venv .venv
fi

if [[ ! -f .venv/bin/activate ]]; then
  echo "ERRO: .venv/bin/activate não existe. Rode: rm -rf .venv && ./install.sh"
  exit 1
fi

# shellcheck disable=SC1091
source .venv/bin/activate

echo "Instalando dependências Python..."
python -m pip install --upgrade pip >/dev/null
python -m pip install -r requirements.txt

API_KEY=""
if [[ -f .env ]]; then
  API_KEY="$(grep -E '^API_KEY=' .env | head -n1 | cut -d= -f2- | tr -d '\r' || true)"
fi

if [[ -z "${API_KEY}" ]]; then
  API_KEY="$(python -c 'import secrets; print(secrets.token_urlsafe(32))')"
fi

if [[ ! -f .env ]]; then
  if [[ -f .env.example ]]; then
    cp .env.example .env
  else
    cat > .env <<EOF
API_KEY=
PROVIDER_NAME=Provedor
TELEGRAM_API_ID=
TELEGRAM_API_HASH=
TELEGRAM_PHONE=+5511999999999
TELEGRAM_SESSION=
HOST=0.0.0.0
PORT=${APP_PORT}
ENABLE_DOCS=false
EOF
  fi
fi

export TELEGRAM_AVISOS_API_KEY="$API_KEY"
export TELEGRAM_AVISOS_PORT="$APP_PORT"
python - <<'PY'
import os
from pathlib import Path

env_path = Path(".env")
text = env_path.read_text(encoding="utf-8")
lines = text.splitlines()
wanted = {
    "API_KEY": os.environ["TELEGRAM_AVISOS_API_KEY"],
    "HOST": "0.0.0.0",
    "PORT": os.environ["TELEGRAM_AVISOS_PORT"],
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

PUBLIC_IP="$(curl -4 -fsS --max-time 5 ifconfig.me 2>/dev/null || true)"
if [[ -z "$PUBLIC_IP" ]]; then
  PUBLIC_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
fi
if [[ -z "$PUBLIC_IP" ]]; then
  PUBLIC_IP="IP_DA_VPS"
fi

GATEWAY_URL="http://${PUBLIC_IP}:${APP_PORT}/telegram/enviar"

if command -v ss >/dev/null 2>&1; then
  if ss -lnt | awk '{print $4}' | grep -Eq "[:.]${APP_PORT}\$"; then
    echo
    echo "[AVISO] A porta ${APP_PORT} já parece em uso. Confira com: ss -lntp | grep ${APP_PORT}"
  fi
fi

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
  3) Suba a API (porta ${APP_PORT}):
       python app.py
     ou em segundo plano:
       nohup python app.py > api.log 2>&1 &

Arquivo .env: $ROOT_DIR/.env
Endpoint local: http://127.0.0.1:${APP_PORT}/telegram/enviar
Endpoint VPS:   $GATEWAY_URL

EOF
