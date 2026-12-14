# Telegram Avisos

API em Python (FastAPI) para enviar avisos pelo Telegram usando a conta real do provedor. Pensada para montar no ERP/gateway via `POST /telegram/enviar`.

---

## Instalação na VPS (recomendado)

Depois de subir o projeto no servidor:

```bash
cd telegram_avisos
chmod +x install.sh
./install.sh
```

O instalador:

1. Cria o `.venv` e instala as dependências
2. Gera o `.env` com `HOST=0.0.0.0`
3. **Mostra a `X-API-Key` e o JSON pronto** para colar no gateway do ERP

Exemplo do que aparece ao final:

```text
X-API-Key (copie para o gateway do ERP):
xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
```

### Depois do install

```bash
# 1) Preencha no .env: TELEGRAM_API_ID, TELEGRAM_API_HASH, TELEGRAM_PHONE
nano .env

# 2) Login uma vez (código que chega no Telegram)
source .venv/bin/activate
python login.py

# 3) Subir a API
python app.py
# ou em segundo plano:
# nohup python app.py > api.log 2>&1 &
```

Credenciais Telegram: https://my.telegram.org → API Development Tools.

---

## Montagem no ERP / gateway

Cole no ERP (ajuste só a `url` se precisar):

```json
{
  "url": "http://IP_DA_VPS:8000/telegram/enviar",
  "timeout": 60,
  "do_post": 1,
  "request_json": 1,
  "ignore_errors": 0,
  "headers": {
    "X-API-Key": "COLE_AQUI_A_CHAVE_MOSTRADA_NO_INSTALL",
    "Content-Type": "application/json",
    "User-Agent": "Telegram"
  },
  "set_to": "telefone",
  "set_msg": "mensagem"
}
```

- `url`: IP ou domínio da VPS + `/telegram/enviar`
- `X-API-Key`: a mesma chave impressa pelo `./install.sh` (também fica em `.env` como `API_KEY`)
- `set_to` / `set_msg`: mapeiam telefone e mensagem do ERP para o body da API

### Body enviado

```json
{
  "telefone": "5511987654321",
  "mensagem": "Olá! Seu boleto vence amanhã."
}
```

Telefone aceito: `DDD+número`, `55DDD...` ou `+55DDD...`.

---

## Endpoints principais

| Método | Rota | Auth | Uso |
|--------|------|------|-----|
| `GET` | `/health` | não | Health check |
| `GET` | `/telegram/status` | `X-API-Key` | Status da conta |
| `POST` | `/telegram/enviar` | `X-API-Key` | **Usar no ERP** |

### Teste

```bash
curl -X POST http://127.0.0.1:8000/telegram/enviar \
  -H "X-API-Key: SUA_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "telefone": "5511987654321",
    "mensagem": "Teste de aviso pelo Telegram."
  }'
```

---

## Erros comuns

| Código | Significado |
|--------|-------------|
| `401` | `X-API-Key` inválida |
| `404` | Número sem Telegram ou privacidade bloqueando busca |
| `403` | Cliente bloqueou a conta do provedor |
| `429` | Flood — pause os envios |
| `500` | Credenciais/sessão Telegram não configuradas |

---

## Observações

- Rode **uma única** instância por sessão Telegram.
- Não versionar o `.env` (já está no `.gitignore`).
- Em VPS, abra a porta `8000` no firewall (ou use Nginx/Caddy com HTTPS na frente).
