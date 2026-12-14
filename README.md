# Telegram Avisos

API em Python (FastAPI) para enviar avisos pelo Telegram usando a conta real do provedor. Pensada para montar no ERP/gateway via `POST /telegram/enviar`.

Porta padrão na VPS: **9647** (para não conflitar com outros serviços).

---

## Instalação na VPS (recomendado)

```bash
cd ~/telegram_avisos
git pull
chmod +x install.sh
./install.sh
```

O instalador:

1. Instala **somente** o necessário (`python3`, `python3-venv`, `pip`, `curl`) — **não** faz `apt upgrade`
2. Cria o `.venv` e instala as dependências
3. Gera o `.env` com `HOST=0.0.0.0` e `PORT=9647`
4. **Mostra a `X-API-Key` e o JSON pronto** para colar no gateway do ERP

### Depois do install

```bash
# 1) Preencha no .env: TELEGRAM_API_ID, TELEGRAM_API_HASH, TELEGRAM_PHONE
nano .env

# 2) Login uma vez (código que chega no Telegram)
source .venv/bin/activate
python login.py

# 3) Subir a API na porta 9647
python app.py
# ou em segundo plano:
# nohup python app.py > api.log 2>&1 &
```

Credenciais Telegram: https://my.telegram.org → API Development Tools.

---

## Montagem no ERP / gateway

```json
{
  "url": "http://IP_DA_VPS:9647/telegram/enviar",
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

- `url`: IP/domínio da VPS + porta **9647** + `/telegram/enviar`
- `X-API-Key`: a mesma chave impressa pelo `./install.sh`
- `set_to` / `set_msg`: mapeiam telefone e mensagem do ERP

### Body enviado

```json
{
  "telefone": "5511987654321",
  "mensagem": "Olá! Seu boleto vence amanhã."
}
```

---

## Endpoints principais

| Método | Rota | Auth | Uso |
|--------|------|------|-----|
| `GET` | `/health` | não | Health check |
| `GET` | `/telegram/status` | `X-API-Key` | Status da conta |
| `POST` | `/telegram/enviar` | `X-API-Key` | **Usar no ERP** |

### Teste

```bash
curl -X POST http://127.0.0.1:9647/telegram/enviar \
  -H "X-API-Key: SUA_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "telefone": "5511987654321",
    "mensagem": "Teste de aviso pelo Telegram."
  }'
```

---

## Observações

- Rode **uma única** instância por sessão Telegram.
- Não versionar o `.env`.
- Abra a porta `9647` no firewall se o ERP for chamar de fora.
- O instalador **não** atualiza o sistema inteiro (`apt upgrade`), só instala pacotes Python faltantes.
