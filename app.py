"""
Zulia Atende - POC SGP + Telegram MTProto

Endpoints:
  GET  /health
  GET  /telegram/status
  POST /telegram/enviar
  POST /sgp/cliente
  POST /sgp/telegram/enviar

Segurança:
  - Todas as rotas, exceto /health, exigem o header X-API-Key.
  - Token do SGP, api_hash e sessão do Telegram ficam somente no .env/cofre.
  - Nunca coloque esses valores no código ou em logs.
"""

from __future__ import annotations

import asyncio
import os
import re
import secrets
import time
import unicodedata
from contextlib import asynccontextmanager
from dataclasses import dataclass
from typing import Any, Optional

import httpx
from dotenv import load_dotenv
from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel, Field
from telethon import TelegramClient, errors
from telethon.sessions import StringSession
from telethon.tl.functions.contacts import ResolvePhoneRequest

load_dotenv()


def env(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


@dataclass(frozen=True)
class Settings:
    api_key: str = env("API_KEY")

    telegram_api_id: str = env("TELEGRAM_API_ID")
    telegram_api_hash: str = env("TELEGRAM_API_HASH")
    telegram_session: str = env("TELEGRAM_SESSION")
    telegram_phone: str = env("TELEGRAM_PHONE")

    sgp_base_url: str = env("SGP_BASE_URL").rstrip("/")
    sgp_app: str = env("SGP_APP")
    sgp_token: str = env("SGP_TOKEN")
    sgp_consulta_cliente_path: str = env(
        "SGP_CONSULTA_CLIENTE_PATH", "/api/ura/consultacliente/"
    )

    provider_name: str = env("PROVIDER_NAME", "seu provedor")
    enable_docs: bool = env("ENABLE_DOCS", "true").lower() in ("1", "true", "yes", "sim")


settings = Settings()


# ---------------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------------

def normalize_phone_br(value: Any) -> Optional[str]:
    """Normaliza telefone brasileiro para +55DDDNUMERO. Retorna None se inválido."""
    if value is None:
        return None

    digits = re.sub(r"\D", "", str(value))

    # Remove zero de operadora/tronco quando vier como 0DDD...
    if digits.startswith("0") and len(digits) in (11, 12):
        digits = digits[1:]

    if len(digits) in (10, 11):
        digits = "55" + digits

    if len(digits) not in (12, 13) or not digits.startswith("55"):
        return None

    return "+" + digits


def _normalize_key(key: Any) -> str:
    text = unicodedata.normalize("NFKD", str(key))
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    return re.sub(r"[^a-z0-9]", "", text.lower())


def _walk_values(data: Any, wanted_keys: set[str]) -> list[Any]:
    found: list[Any] = []

    if isinstance(data, dict):
        # Primeiro as chaves mais específicas deste nível.
        for key, value in data.items():
            if _normalize_key(key) in wanted_keys and value not in (None, ""):
                found.append(value)
        for value in data.values():
            found.extend(_walk_values(value, wanted_keys))
    elif isinstance(data, list):
        for item in data:
            found.extend(_walk_values(item, wanted_keys))

    return found


def extract_phone_from_sgp(data: Any) -> Optional[str]:
    """Procura celular/whatsapp/telefone na resposta do SGP, sem presumir um layout único."""
    priority_groups = [
        {"celular", "whatsapp", "telefonewhatsapp", "celularwhatsapp"},
        {"telefone", "fone", "contato", "uracontato", "telefonecelular"},
        {"telefonefixo", "fixo"},
    ]

    for keys in priority_groups:
        for value in _walk_values(data, keys):
            # Alguns retornos trazem vários números no mesmo campo.
            parts = re.split(r"[;/|]", str(value))
            for part in parts:
                phone = normalize_phone_br(part)
                if phone:
                    return phone
    return None


def extract_name_from_sgp(data: Any) -> Optional[str]:
    keys = {"nome", "cliente", "razaosocial", "nomecliente", "assinante"}
    for value in _walk_values(data, keys):
        if isinstance(value, str) and value.strip():
            return value.strip()
    return None


def first_name(full_name: Optional[str]) -> str:
    if not full_name:
        return "cliente"
    return full_name.strip().split()[0]


# ---------------------------------------------------------------------------
# Telegram MTProto
# ---------------------------------------------------------------------------

class TelegramService:
    def __init__(self) -> None:
        self.client: Optional[TelegramClient] = None
        self.lock = asyncio.Lock()
        self.entity_cache: dict[str, Any] = {}
        self.last_resolve_at = 0.0

    async def ensure_client(self) -> TelegramClient:
        if not settings.telegram_api_id or not settings.telegram_api_hash:
            raise HTTPException(
                status_code=500,
                detail="TELEGRAM_API_ID e TELEGRAM_API_HASH não configurados.",
            )
        if not settings.telegram_session:
            raise HTTPException(
                status_code=500,
                detail="TELEGRAM_SESSION vazia. Rode primeiro: python login.py",
            )

        if self.client is None:
            try:
                api_id = int(settings.telegram_api_id)
            except ValueError as exc:
                raise HTTPException(
                    status_code=500, detail="TELEGRAM_API_ID deve ser numérico."
                ) from exc

            self.client = TelegramClient(
                StringSession(settings.telegram_session),
                api_id,
                settings.telegram_api_hash,
                flood_sleep_threshold=0,  # devolve o erro para a fila tratar
            )

        if not self.client.is_connected():
            await self.client.connect()

        if not await self.client.is_user_authorized():
            raise HTTPException(
                status_code=401,
                detail="Sessão do Telegram não autorizada ou revogada. Rode login.py novamente.",
            )

        return self.client

    async def status(self) -> dict[str, Any]:
        client = await self.ensure_client()
        me = await client.get_me()
        return {
            "connected": True,
            "authorized": True,
            "telegram_user_id": me.id,
            "username": me.username,
            "first_name": me.first_name,
        }

    async def _resolve_phone(self, client: TelegramClient, phone: str) -> Any:
        cached = self.entity_cache.get(phone)
        if cached is not None:
            return cached

        # A documentação do Telegram pede no máximo 1 resolvePhone a cada 3s.
        wait = 3.1 - (time.monotonic() - self.last_resolve_at)
        if wait > 0:
            await asyncio.sleep(wait)

        self.last_resolve_at = time.monotonic()
        resolved = await client(ResolvePhoneRequest(phone))

        if not resolved.users:
            raise HTTPException(
                status_code=404,
                detail=(
                    "Cliente não localizado no Telegram pelo telefone. "
                    "Pode não ter conta ou ter bloqueado a busca pelo número."
                ),
            )

        user = resolved.users[0]
        self.entity_cache[phone] = user
        return user

    async def send_to_phone(self, phone_value: str, text: str) -> dict[str, Any]:
        phone = normalize_phone_br(phone_value)
        if not phone:
            raise HTTPException(
                status_code=422,
                detail="Telefone inválido. Use DDD + número ou formato +55DDDNUMERO.",
            )

        # Uma conta MTProto deve enviar de forma serializada nesta POC.
        async with self.lock:
            client = await self.ensure_client()
            try:
                user = await self._resolve_phone(client, phone)
                message = await client.send_message(user, text)
            except HTTPException:
                raise
            except errors.FloodWaitError as exc:
                raise HTTPException(
                    status_code=429,
                    detail={
                        "error": "telegram_flood_wait",
                        "retry_after_seconds": exc.seconds,
                        "message": "Telegram pediu espera. Pause a fila pelo tempo informado.",
                    },
                ) from exc
            except errors.RPCError as exc:
                name = exc.__class__.__name__
                message = str(exc)

                if "PhoneNotOccupied" in name or "PHONE_NOT_OCCUPIED" in message:
                    raise HTTPException(
                        status_code=404,
                        detail="Cliente não localizado no Telegram pelo telefone ou privacidade bloqueando a busca.",
                    ) from exc
                if "PeerFlood" in name or "PEER_FLOOD" in message:
                    raise HTTPException(
                        status_code=429,
                        detail="Conta do Telegram restrita para iniciar conversas (PEER_FLOOD). Pare os envios novos e verifique a conta.",
                    ) from exc
                if "UserIsBlocked" in name or "USER_IS_BLOCKED" in message:
                    raise HTTPException(
                        status_code=403,
                        detail="Cliente bloqueou a conta do provedor no Telegram.",
                    ) from exc
                if "UserPrivacyRestricted" in name or "USER_PRIVACY_RESTRICTED" in message:
                    raise HTTPException(
                        status_code=403,
                        detail="Privacidade do cliente impede esta ação no Telegram.",
                    ) from exc

                raise HTTPException(
                    status_code=502,
                    detail=f"Erro do Telegram: {name}: {message}",
                ) from exc

            return {
                "ok": True,
                "phone": phone,
                "telegram_user_id": user.id,
                "telegram_username": getattr(user, "username", None),
                "telegram_message_id": message.id,
            }

    async def close(self) -> None:
        if self.client is not None and self.client.is_connected():
            await self.client.disconnect()


telegram_service = TelegramService()


# ---------------------------------------------------------------------------
# SGP
# ---------------------------------------------------------------------------

class SGPService:
    async def consultar_cliente(self, filters: dict[str, Any]) -> Any:
        if not settings.sgp_base_url or not settings.sgp_app or not settings.sgp_token:
            raise HTTPException(
                status_code=500,
                detail="SGP_BASE_URL, SGP_APP e SGP_TOKEN não configurados.",
            )

        clean_filters = {
            key: value
            for key, value in filters.items()
            if value is not None and str(value).strip() != ""
        }
        if not clean_filters:
            raise HTTPException(
                status_code=422,
                detail="Informe ao menos um filtro: cpfcnpj, contrato, nome ou login.",
            )

        url = settings.sgp_base_url + "/" + settings.sgp_consulta_cliente_path.lstrip("/")
        payload = {
            "token": settings.sgp_token,
            "app": settings.sgp_app,
            **clean_filters,
        }

        try:
            async with httpx.AsyncClient(timeout=20) as client:
                response = await client.post(url, data=payload)
        except httpx.HTTPError as exc:
            raise HTTPException(
                status_code=502, detail=f"Falha ao conectar no SGP: {exc}"
            ) from exc

        try:
            data: Any = response.json()
        except ValueError:
            data = {"raw": response.text}

        if response.status_code >= 400:
            raise HTTPException(
                status_code=502,
                detail={
                    "error": "sgp_error",
                    "sgp_status": response.status_code,
                    "sgp_response": data,
                },
            )

        return data


sgp_service = SGPService()


# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------

@asynccontextmanager
async def lifespan(_: FastAPI):
    yield
    await telegram_service.close()


app = FastAPI(
    title="Zulia Atende - SGP + Telegram MTProto",
    version="0.1.0",
    lifespan=lifespan,
    docs_url="/docs" if settings.enable_docs else None,
    redoc_url="/redoc" if settings.enable_docs else None,
    openapi_url="/openapi.json" if settings.enable_docs else None,
)


async def require_api_key(x_api_key: str = Header(default="", alias="X-API-Key")) -> None:
    if not settings.api_key:
        raise HTTPException(
            status_code=500,
            detail="API_KEY não configurada no servidor.",
        )
    if not secrets.compare_digest(x_api_key, settings.api_key):
        raise HTTPException(status_code=401, detail="X-API-Key inválida.")


class TelegramSendRequest(BaseModel):
    telefone: str = Field(..., examples=["+5594999999999"])
    mensagem: str = Field(..., min_length=1, max_length=4096)


class SGPClienteRequest(BaseModel):
    cpfcnpj: Optional[str] = None
    contrato: Optional[int] = None
    nome: Optional[str] = None
    login: Optional[str] = None


class SGPEnviarTelegramRequest(SGPClienteRequest):
    telefone: Optional[str] = Field(
        default=None,
        description="Opcional. Se vazio, tenta extrair celular/whatsapp da resposta do SGP.",
    )
    mensagem: Optional[str] = Field(default=None, max_length=4096)
    valor: Optional[str] = None
    vencimento: Optional[str] = None
    pix_copia_e_cola: Optional[str] = None
    link_boleto: Optional[str] = None


@app.get("/health")
async def health() -> dict[str, Any]:
    return {"ok": True, "service": "sgp-telegram-mtproto"}


@app.get("/telegram/status", dependencies=[Depends(require_api_key)])
async def telegram_status() -> dict[str, Any]:
    return await telegram_service.status()


@app.post("/telegram/enviar", dependencies=[Depends(require_api_key)])
async def telegram_enviar(payload: TelegramSendRequest) -> dict[str, Any]:
    return await telegram_service.send_to_phone(payload.telefone, payload.mensagem)


@app.post("/sgp/cliente", dependencies=[Depends(require_api_key)])
async def sgp_cliente(payload: SGPClienteRequest) -> dict[str, Any]:
    data = await sgp_service.consultar_cliente(payload.model_dump())
    return {
        "ok": True,
        "nome_detectado": extract_name_from_sgp(data),
        "telefone_detectado": extract_phone_from_sgp(data),
        "sgp": data,
    }


def build_message(payload: SGPEnviarTelegramRequest, customer_name: Optional[str]) -> str:
    if payload.mensagem:
        return payload.mensagem

    lines = [
        f"Olá, {first_name(customer_name)}! Aqui é o atendimento da {settings.provider_name}.",
    ]

    if payload.valor or payload.vencimento:
        details = []
        if payload.valor:
            details.append(f"valor de {payload.valor}")
        if payload.vencimento:
            details.append(f"vencimento em {payload.vencimento}")
        lines.append("Sua fatura com " + " e ".join(details) + " está disponível.")

    if payload.pix_copia_e_cola:
        lines.append(f"Pix copia e cola:\n{payload.pix_copia_e_cola}")

    if payload.link_boleto:
        lines.append(f"Boleto: {payload.link_boleto}")

    if len(lines) == 1:
        lines.append("Como posso ajudar você hoje?")

    return "\n\n".join(lines)


@app.post("/sgp/telegram/enviar", dependencies=[Depends(require_api_key)])
async def sgp_telegram_enviar(payload: SGPEnviarTelegramRequest) -> dict[str, Any]:
    filters = {
        "cpfcnpj": payload.cpfcnpj,
        "contrato": payload.contrato,
        "nome": payload.nome,
        "login": payload.login,
    }
    sgp_data = await sgp_service.consultar_cliente(filters)

    customer_name = extract_name_from_sgp(sgp_data)
    phone = normalize_phone_br(payload.telefone) if payload.telefone else None
    phone = phone or extract_phone_from_sgp(sgp_data)

    if not phone:
        raise HTTPException(
            status_code=422,
            detail=(
                "Cliente consultado no SGP, mas nenhum celular válido foi encontrado "
                "na resposta. Informe o campo telefone na requisição."
            ),
        )

    text = build_message(payload, customer_name)
    sent = await telegram_service.send_to_phone(phone, text)

    return {
        **sent,
        "nome_detectado": customer_name,
        "mensagem_enviada": text,
    }


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "app:app",
        host=env("HOST", "127.0.0.1"),
        port=int(env("PORT", "8000")),
        reload=False,
    )
