# Telegram Avisos

API em Python (FastAPI) para enviar avisos pelo Telegram usando a conta real do provedor. Pensada para montar no ERP/SGP via `POST /telegram/enviar`.

Porta interna: **9647**. Em produção use **domínio + HTTPS** (o SGP costuma rejeitar IP com HTTP).

---

## Instalação na VPS (interativa)

1. Crie um DNS **A** do seu domínio apontando para o IP da VPS  
   Ex.: `telegram.seudominio.com.br` → `IP_DA_VPS`
2. Libere as portas **80** e **443** no firewall
3. Rode:

```bash
cd ~
git clone https://github.com/juniorssilvaa/telegram_avisos.git
cd telegram_avisos
chmod +x install.sh
./install.sh
```

O `./install.sh` faz:

1. Instala só o necessário (`python3`, `venv`, `pip`) — **sem** `apt upgrade`
2. Cria `.venv` e instala dependências
3. Pede: nome do provedor, `TELEGRAM_API_ID`, `TELEGRAM_API_HASH`, telefone
4. Pede o **código** do Telegram (e 2FA, se houver)
5. Cria o serviço **systemd** `telegram-avisos` (sobe no boot)
6. Pede o **domínio** e configura **Nginx + Let's Encrypt (HTTPS)**
7. Mostra a **X-API-Key** e o JSON com `https://SEU_DOMINIO/telegram/enviar`

```bash
systemctl status telegram-avisos
journalctl -u telegram-avisos -f
```

---

## Montagem no ERP / SGP

Use o JSON impresso no final do instalador. Modelo:

```json
{
  "url": "https://telegram.seudominio.com.br/telegram/enviar",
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

> Não use `http://IP:9647/...` no SGP — configure o domínio com HTTPS no instalador.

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
| `POST` | `/telegram/enviar` | `X-API-Key` | **Usar no ERP/SGP** |

### Teste

```bash
curl -X POST https://telegram.seudominio.com.br/telegram/enviar \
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
- Com HTTPS, a API fica em `127.0.0.1:9647` e o Nginx publica o domínio.
- Certificado renova com o timer do Certbot (`certbot renew`).
