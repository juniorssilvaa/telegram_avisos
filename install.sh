#!/usr/bin/env bash
# Instalador interativo Telegram Avisos (VPS / Linux)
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

read_env_value() {
  local key="$1"
  if [[ -f .env ]]; then
    grep -E "^${key}=" .env | head -n1 | cut -d= -f2- | tr -d '\r' || true
  fi
}

prompt_value() {
  local label="$1"
  local current="${2:-}"
  local value=""
  if [[ -n "$current" ]]; then
    read -r -p "${label} [${current}]: " value
    if [[ -z "$value" ]]; then
      value="$current"
    fi
  else
    while [[ -z "$value" ]]; do
      read -r -p "${label}: " value
      if [[ -z "$value" ]]; then
        echo "  (obrigatório)"
      fi
    done
  fi
  printf '%s' "$value"
}

# ---------------------------------------------------------------------------
# 1) Sistema + venv + deps
# ---------------------------------------------------------------------------
install_system_deps

PYTHON_BIN="$(command -v python3)"
echo "Python: $($PYTHON_BIN --version)"

if [[ -d .venv ]]; then
  echo "[INFO] Removendo .venv anterior..."
  rm -rf .venv
fi

echo "Criando ambiente virtual (.venv)..."
"$PYTHON_BIN" -m venv .venv

if [[ ! -f .venv/bin/activate ]]; then
  echo "ERRO: falha ao criar .venv. Confira: apt install -y python3-venv python3.13-venv"
  exit 1
fi

# shellcheck disable=SC1091
source .venv/bin/activate

echo "Instalando dependências Python..."
python -m pip install --upgrade pip >/dev/null
python -m pip install -r requirements.txt

# ---------------------------------------------------------------------------
# 2) API_KEY + .env base
# ---------------------------------------------------------------------------
API_KEY="$(read_env_value API_KEY)"
if [[ -z "${API_KEY}" ]]; then
  API_KEY="$(python -c 'import secrets; print(secrets.token_urlsafe(32))')"
fi

if [[ ! -f .env ]]; then
  if [[ -f .env.example ]]; then
    cp .env.example .env
  else
    touch .env
  fi
fi

export TELEGRAM_AVISOS_API_KEY="$API_KEY"
export TELEGRAM_AVISOS_PORT="$APP_PORT"
export TELEGRAM_AVISOS_HOST="0.0.0.0"
export TELEGRAM_AVISOS_ENABLE_DOCS="false"
export TELEGRAM_AVISOS_PROVIDER_NAME
TELEGRAM_AVISOS_PROVIDER_NAME="$(read_env_value PROVIDER_NAME)"
if [[ -z "${TELEGRAM_AVISOS_PROVIDER_NAME}" ]]; then
  TELEGRAM_AVISOS_PROVIDER_NAME="Provedor"
fi

python - <<'PY'
import os
from pathlib import Path

env_path = Path(".env")
lines = env_path.read_text(encoding="utf-8").splitlines() if env_path.exists() else []
wanted = {
    "API_KEY": os.environ["TELEGRAM_AVISOS_API_KEY"],
    "HOST": os.environ["TELEGRAM_AVISOS_HOST"],
    "PORT": os.environ["TELEGRAM_AVISOS_PORT"],
    "ENABLE_DOCS": os.environ["TELEGRAM_AVISOS_ENABLE_DOCS"],
    "PROVIDER_NAME": os.environ["TELEGRAM_AVISOS_PROVIDER_NAME"],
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

# ---------------------------------------------------------------------------
# 3) Dados do Telegram (interativo)
# ---------------------------------------------------------------------------
echo
echo "----------------------------------------"
echo "  Configuração do Telegram"
echo "  Obtenha API ID/Hash em:"
echo "  https://my.telegram.org"
echo "----------------------------------------"
echo

CURRENT_API_ID="$(read_env_value TELEGRAM_API_ID)"
CURRENT_API_HASH="$(read_env_value TELEGRAM_API_HASH)"
CURRENT_PHONE="$(read_env_value TELEGRAM_PHONE)"
CURRENT_PROVIDER="$(read_env_value PROVIDER_NAME)"
CURRENT_SESSION="$(read_env_value TELEGRAM_SESSION)"

PROVIDER_NAME="$(prompt_value "Nome do provedor" "$CURRENT_PROVIDER")"
TELEGRAM_API_ID="$(prompt_value "TELEGRAM_API_ID" "$CURRENT_API_ID")"
TELEGRAM_API_HASH="$(prompt_value "TELEGRAM_API_HASH" "$CURRENT_API_HASH")"
TELEGRAM_PHONE="$(prompt_value "Telefone da conta (+55DDDNUMERO)" "$CURRENT_PHONE")"

if ! [[ "$TELEGRAM_API_ID" =~ ^[0-9]+$ ]]; then
  echo "ERRO: TELEGRAM_API_ID deve ser numérico."
  exit 1
fi

export TELEGRAM_AVISOS_PROVIDER_NAME="$PROVIDER_NAME"
export TELEGRAM_AVISOS_TELEGRAM_API_ID="$TELEGRAM_API_ID"
export TELEGRAM_AVISOS_TELEGRAM_API_HASH="$TELEGRAM_API_HASH"
export TELEGRAM_AVISOS_TELEGRAM_PHONE="$TELEGRAM_PHONE"
export TELEGRAM_AVISOS_API_KEY="$API_KEY"
export TELEGRAM_AVISOS_HOST="0.0.0.0"
export TELEGRAM_AVISOS_PORT="$APP_PORT"
export TELEGRAM_AVISOS_ENABLE_DOCS="false"

python - <<'PY'
import os
from pathlib import Path

env_path = Path(".env")
lines = env_path.read_text(encoding="utf-8").splitlines() if env_path.exists() else []
wanted = {
    "API_KEY": os.environ["TELEGRAM_AVISOS_API_KEY"],
    "PROVIDER_NAME": os.environ["TELEGRAM_AVISOS_PROVIDER_NAME"],
    "TELEGRAM_API_ID": os.environ["TELEGRAM_AVISOS_TELEGRAM_API_ID"],
    "TELEGRAM_API_HASH": os.environ["TELEGRAM_AVISOS_TELEGRAM_API_HASH"],
    "TELEGRAM_PHONE": os.environ["TELEGRAM_AVISOS_TELEGRAM_PHONE"],
    "HOST": os.environ["TELEGRAM_AVISOS_HOST"],
    "PORT": os.environ["TELEGRAM_AVISOS_PORT"],
    "ENABLE_DOCS": os.environ["TELEGRAM_AVISOS_ENABLE_DOCS"],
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
# Garante chave de sessão presente (login.py preenche)
if "TELEGRAM_SESSION" not in seen and not any(
    ln.strip().startswith("TELEGRAM_SESSION=") for ln in out
):
    out.append("TELEGRAM_SESSION=")
env_path.write_text("\n".join(out).rstrip() + "\n", encoding="utf-8")
try:
    env_path.chmod(0o600)
except OSError:
    pass
PY

# ---------------------------------------------------------------------------
# 4) Login Telegram (código + 2FA)
# ---------------------------------------------------------------------------
echo
echo "----------------------------------------"
echo "  Login no Telegram"
echo "  Vai chegar um código no app/Telegram."
echo "----------------------------------------"
echo

DO_LOGIN="s"
if [[ -n "$CURRENT_SESSION" ]]; then
  read -r -p "Já existe TELEGRAM_SESSION. Fazer login de novo? [s/N]: " DO_LOGIN
  DO_LOGIN="${DO_LOGIN:-n}"
fi

if [[ "$DO_LOGIN" =~ ^[sSyY]$ ]]; then
  # Limpa sessão antiga para forçar novo código
  if [[ -n "$CURRENT_SESSION" ]]; then
    python - <<'PY'
from pathlib import Path
path = Path(".env")
lines = []
for line in path.read_text(encoding="utf-8").splitlines():
    if line.strip().startswith("TELEGRAM_SESSION="):
        lines.append("TELEGRAM_SESSION=")
    else:
        lines.append(line)
path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8")
PY
  fi
  python login.py
else
  echo "[INFO] Mantendo sessão Telegram existente."
fi

# ---------------------------------------------------------------------------
# 5) Serviço systemd (sobe agora + no reboot)
# ---------------------------------------------------------------------------
SERVICE_NAME="telegram-avisos"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
VENV_PYTHON="${ROOT_DIR}/.venv/bin/python"

echo
echo "[INFO] Configurando serviço systemd (${SERVICE_NAME}) na porta ${APP_PORT}..."

# Para processo manual antigo (nohup), se existir
if [[ -f api.pid ]]; then
  OLD_PID="$(tr -d ' \r\n' < api.pid || true)"
  if [[ -n "${OLD_PID}" ]] && kill -0 "${OLD_PID}" 2>/dev/null; then
    echo "[INFO] Encerrando processo antigo PID ${OLD_PID}..."
    kill "${OLD_PID}" 2>/dev/null || true
    sleep 1
  fi
  rm -f api.pid
fi

need_root_apt tee "$SERVICE_FILE" >/dev/null <<EOF
[Unit]
Description=Telegram Avisos API
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${ROOT_DIR}
# O app carrega o .env via python-dotenv (evita quebrar com TELEGRAM_SESSION)
ExecStart=${VENV_PYTHON} ${ROOT_DIR}/app.py
Restart=always
RestartSec=5
User=root
Group=root

# Logs no journald
StandardOutput=journal
StandardError=journal
SyslogIdentifier=${SERVICE_NAME}

[Install]
WantedBy=multi-user.target
EOF

need_root_apt systemctl daemon-reload
need_root_apt systemctl enable "${SERVICE_NAME}.service"
need_root_apt systemctl restart "${SERVICE_NAME}.service"
sleep 2

if need_root_apt systemctl is-active --quiet "${SERVICE_NAME}.service"; then
  echo "[OK] Serviço ${SERVICE_NAME} ativo e habilitado no boot."
else
  echo "[ERRO] Serviço não ficou ativo. Veja: journalctl -u ${SERVICE_NAME} -n 50 --no-pager"
  need_root_apt systemctl status "${SERVICE_NAME}.service" --no-pager || true
fi

# ---------------------------------------------------------------------------
# 6) Domínio + HTTPS (obrigatório para SGP / ERP)
# ---------------------------------------------------------------------------
PUBLIC_IP="$(curl -4 -fsS --max-time 5 ifconfig.me 2>/dev/null || true)"
if [[ -z "$PUBLIC_IP" ]]; then
  PUBLIC_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
fi
if [[ -z "$PUBLIC_IP" ]]; then
  PUBLIC_IP="IP_DA_VPS"
fi

echo
echo "----------------------------------------"
echo "  Domínio com HTTPS (SGP / ERP)"
echo "----------------------------------------"
echo "O SGP normalmente NÃO aceita URL só com IP e HTTP."
echo "Use um domínio apontando (DNS A) para este servidor: ${PUBLIC_IP}"
echo "Exemplo: telegram.seudominio.com.br"
echo

CURRENT_DOMAIN="$(read_env_value PUBLIC_DOMAIN)"
DOMAIN=""
read -r -p "Domínio para HTTPS (Enter para pular — não recomendado no SGP)${CURRENT_DOMAIN:+ [${CURRENT_DOMAIN}]}: " DOMAIN
DOMAIN="$(echo "${DOMAIN:-$CURRENT_DOMAIN}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
DOMAIN="${DOMAIN#http://}"
DOMAIN="${DOMAIN#https://}"
DOMAIN="${DOMAIN%%/*}"

GATEWAY_URL="http://${PUBLIC_IP}:${APP_PORT}/telegram/enviar"
HTTPS_OK="n"

if [[ -n "$DOMAIN" ]]; then
  CURRENT_EMAIL="$(read_env_value CERTBOT_EMAIL)"
  CERTBOT_EMAIL="$(prompt_value "E-mail para o certificado Let's Encrypt" "$CURRENT_EMAIL")"

  echo
  echo "[INFO] Instalando Nginx + Certbot (sem apt upgrade)..."
  need_root_apt apt-get update -y
  need_root_apt apt-get install -y nginx certbot python3-certbot-nginx

  NGINX_SITE="/etc/nginx/sites-available/${SERVICE_NAME}"
  need_root_apt tee "$NGINX_SITE" >/dev/null <<EOF
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN};

    location / {
        proxy_pass http://127.0.0.1:${APP_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 120s;
        proxy_connect_timeout 30s;
    }
}
EOF

  need_root_apt ln -sfn "$NGINX_SITE" "/etc/nginx/sites-enabled/${SERVICE_NAME}"
  # Remove default se atrapalhar o mesmo server_name (não remove outros sites)
  need_root_apt nginx -t
  need_root_apt systemctl enable nginx
  need_root_apt systemctl reload nginx || need_root_apt systemctl restart nginx

  echo "[INFO] Emitindo certificado HTTPS para ${DOMAIN}..."
  echo "       Confirme no DNS que ${DOMAIN} aponta para ${PUBLIC_IP} (portas 80/443 abertas)."
  if need_root_apt certbot --nginx -d "$DOMAIN" \
      --non-interactive --agree-tos -m "$CERTBOT_EMAIL" --redirect; then
    HTTPS_OK="s"
    GATEWAY_URL="https://${DOMAIN}/telegram/enviar"

    # API só escuta localmente; Nginx publica o HTTPS
    python - <<PY
from pathlib import Path
path = Path(".env")
wanted = {
    "HOST": "127.0.0.1",
    "PORT": "${APP_PORT}",
    "PUBLIC_DOMAIN": "${DOMAIN}",
    "CERTBOT_EMAIL": "${CERTBOT_EMAIL}",
}
lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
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
path.write_text("\\n".join(out).rstrip() + "\\n", encoding="utf-8")
PY
    need_root_apt systemctl restart "${SERVICE_NAME}.service"
    echo "[OK] HTTPS ativo: ${GATEWAY_URL}"
  else
    echo "[ERRO] Certbot falhou. Verifique DNS (A -> ${PUBLIC_IP}) e portas 80/443."
    echo "       Depois rode de novo: ./install.sh"
    GATEWAY_URL="http://${PUBLIC_IP}:${APP_PORT}/telegram/enviar"
  fi
else
  echo
  echo "[AVISO] Sem domínio HTTPS o SGP pode rejeitar a URL (IP + HTTP)."
  echo "        Crie um DNS A apontando para ${PUBLIC_IP} e rode ./install.sh de novo."
fi

# ---------------------------------------------------------------------------
# 7) Gateway / X-API-Key
# ---------------------------------------------------------------------------
cat <<EOF

========================================
  Instalação concluída
========================================

Serviço: ${SERVICE_NAME} (porta interna ${APP_PORT})
  Sobe automaticamente se o servidor reiniciar.
HTTPS/domínio: ${DOMAIN:-não configurado}

X-API-Key (copie para o gateway do ERP / SGP):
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

Arquivo .env: $ROOT_DIR/.env
Endpoint interno: http://127.0.0.1:${APP_PORT}/telegram/enviar
Endpoint público: $GATEWAY_URL

Comandos úteis:
  systemctl status ${SERVICE_NAME}
  systemctl restart ${SERVICE_NAME}
  journalctl -u ${SERVICE_NAME} -f
  nginx -t && systemctl reload nginx
  certbot renew --dry-run

EOF
