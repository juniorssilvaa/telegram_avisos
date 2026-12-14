# Telegram Avisos

API em Python (FastAPI) para enviar avisos pelo Telegram usando a conta real do provedor. Pensada para montar no ERP/gateway via `POST /telegram/enviar`.

Porta padrão na VPS: **9647**.

---

## Instalação na VPS (interativa)

```bash
cd ~
rm -rf telegram_avisos   # só se for reinstalar do zero
git clone https://github.com/juniorssilvaa/telegram_avisos.git
cd telegram_avisos
chmod +x install.sh
./install.sh
```

O `./install.sh` faz tudo no terminal:

1. Instala só o necessário (`python3`, `venv`, `pip`) — **sem** `apt upgrade`
2. Cria `.venv` e instala dependências
3. **Pede interativamente:** nome do provedor, `TELEGRAM_API_ID`, `TELEGRAM_API_HASH`, telefone
4. **Pede o código** recebido no Telegram (e 2FA, se houver)
5. Cria o serviço **systemd** `telegram-avisos` na porta `9647`, inicia agora e **sobe sozinho no reboot**
6. **Mostra a `X-API-Key` e o JSON** pronto para o gateway do ERP

Credenciais Telegram: https://my.telegram.org → API Development Tools.

```bash
systemctl status telegram-avisos
systemctl restart telegram-avisos
journalctl -u telegram-avisos -f
```

---

## Montagem no ERP / gateway

Use o JSON impresso no final do instalador (já vem com a chave e o IP). Modelo:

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
- Abra a porta `9647` no firewall se o ERP chamar de fora.
