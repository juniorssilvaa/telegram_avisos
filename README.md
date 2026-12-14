# Telegram Avisos — API SGP + Telegram MTProto

Microsserviço em Python (FastAPI) para enviar avisos pelo Telegram usando a conta real do provedor.

O que faz:

1. Consulta cliente no SGP por CPF/CNPJ, contrato, nome ou login.
2. Extrai celular/WhatsApp da resposta do SGP, quando existir.
3. Resolve o telefone no Telegram via MTProto.
4. Envia mensagem pela conta autenticada do provedor.
5. Também permite envio direto por telefone (`/telegram/enviar`).

> POC: em produção, use fila persistente, banco, idempotência, opt-out, auditoria e **uma única** instância por sessão Telegram.

---

## Montagem no ERP (webhook / integração HTTP)

No ERP, configure a integração de aviso/Telegram com o JSON abaixo.

- `url`: aponte para o endpoint `/telegram/enviar` do servidor (IP/domínio da VPS, ou URL do ngrok em teste).
- `set_to` e `set_msg`: mapeiam telefone e mensagem do ERP para o corpo JSON da API.
- `X-API-Key`: deve ser **a mesma** `API_KEY` do arquivo `.env` da API.

```json
{
  "url": "https://SEU_IP_OU_DOMINIO/telegram/enviar",
  "timeout": 60,
  "do_post": 1,
  "request_json": 1,
  "ignore_errors": 0,
  "headers": {
    "X-API-Key": "SUA_API_KEY_DO_ENV",
    "Content-Type": "application/json",
    "ngrok-skip-browser-warning": "true",
    "User-Agent": "Telegram"
  },
  "set_to": "telefone",
  "set_msg": "mensagem"
}
```

### Exemplos de `url`

| Ambiente | URL |
|----------|-----|
| VPS / servidor | `http://IP_DA_VPS:8000/telegram/enviar` ou `https://api.seudominio.com/telegram/enviar` |
| Teste com ngrok | `https://SEU-TUNEL.ngrok-free.app/telegram/enviar` |

Com ngrok, mantenha o header `ngrok-skip-browser-warning: true`. Em produção na VPS com domínio próprio, esse header pode ser removido.

### Body esperado pela API

O ERP deve montar (via `set_to` / `set_msg`) um POST JSON assim:

```json
{
  "telefone": "5563992484773",
  "mensagem": "Olá! Seu boleto vence amanhã."
}
```

Telefone aceito: `DDD+número`, `55DDD...` ou `+55DDD...`.

---

## 1. Instalar

Linux/macOS:

```bash
cd telegram_avisos
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
```

Windows PowerShell:

```powershell
cd telegram_avisos
py -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
```

## 2. Preencher o `.env`

```env
API_KEY=uma-chave-longa-e-aleatoria
PROVIDER_NAME=Nome do Provedor

TELEGRAM_API_ID=12345678
TELEGRAM_API_HASH=seu_api_hash
TELEGRAM_PHONE=+5594999999999
TELEGRAM_SESSION=

SGP_BASE_URL=https://provedor.sgp.net.br
SGP_APP=app_gerado_no_sgp
SGP_TOKEN=token_gerado_no_sgp
SGP_CONSULTA_CLIENTE_PATH=/api/ura/consultacliente/

HOST=127.0.0.1
PORT=8000
ENABLE_DOCS=false
```

- `TELEGRAM_API_ID` / `TELEGRAM_API_HASH`: https://my.telegram.org → API Development Tools.
- `SGP_APP` / `SGP_TOKEN`: SGP → **Administração → Integrações → Tokens**.
- Nunca versionar o `.env` (já está no `.gitignore`).

## 3. Login no Telegram (uma vez)

```bash
python login.py
```

Informe o código recebido no Telegram (e 2FA, se houver). A `TELEGRAM_SESSION` é salva no `.env`.

## 4. Subir a API

```bash
python app.py
```

Escuta em `127.0.0.1:8000` por padrão.

### Produção na VPS

1. Suba a API (systemd, Docker ou screen/tmux).
2. Exponha com reverse proxy (Nginx/Caddy) + HTTPS, ou libere a porta com cuidado.
3. No ERP, use a URL pública apontando para `/telegram/enviar`.
4. Rode **somente uma** instância com a mesma sessão Telegram.

### Teste local com ngrok

```bash
ngrok config add-authtoken SEU_AUTHTOKEN
ngrok http 8000
```

Use a URL HTTPS do ngrok no campo `url` do ERP.

---

## Endpoints

| Método | Rota | Auth | Descrição |
|--------|------|------|-----------|
| `GET` | `/health` | não | Health check |
| `GET` | `/telegram/status` | `X-API-Key` | Status da conta Telegram |
| `POST` | `/telegram/enviar` | `X-API-Key` | Envio direto por telefone (**usar no ERP**) |
| `POST` | `/sgp/cliente` | `X-API-Key` | Consulta cliente no SGP |
| `POST` | `/sgp/telegram/enviar` | `X-API-Key` | Consulta SGP + envio Telegram |

### Teste rápido

```bash
curl -X POST http://127.0.0.1:8000/telegram/enviar \
  -H "X-API-Key: SUA_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "telefone": "5563999999999",
    "mensagem": "Teste de aviso pelo Telegram."
  }'
```

```bash
curl http://127.0.0.1:8000/telegram/status \
  -H "X-API-Key: SUA_API_KEY"
```

---

## Erros comuns

| Código | Significado |
|--------|-------------|
| `401` | `X-API-Key` inválida |
| `404` | Número sem Telegram ou privacidade bloqueando busca |
| `403` | Cliente bloqueou a conta do provedor |
| `429` | Flood wait / `PEER_FLOOD` — pause os envios |
| `500` | Credenciais/sessão Telegram não configuradas |
| `502` | Erro ao falar com SGP ou Telegram |

---

## Limites desta POC

- Só envia; ainda não recebe mensagens.
- Sem fila persistente nem banco.
- Layout de fatura do SGP varia por instância — valide com `/sgp/cliente` antes de mapear Pix/boleto.
- Uma sessão Telegram = uma instância da API.
