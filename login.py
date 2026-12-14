"""
Login inicial da conta Telegram via MTProto.

Uso:
  python login.py

O script pede telefone, código recebido e senha 2FA se existir.
A sessão gerada é salva no arquivo .env, sem imprimir a sessão na tela.

ATENÇÃO: TELEGRAM_SESSION equivale ao acesso à conta. Proteja o .env.
"""

from __future__ import annotations

import asyncio
import getpass
import os
from pathlib import Path

from dotenv import load_dotenv
from telethon import TelegramClient
from telethon.sessions import StringSession

BASE_DIR = Path(__file__).resolve().parent
ENV_PATH = BASE_DIR / ".env"
load_dotenv(ENV_PATH)


def ask_env(name: str, label: str) -> str:
    value = os.getenv(name, "").strip()
    if value:
        return value
    return input(f"{label}: ").strip()


def update_env(values: dict[str, str]) -> None:
    lines: list[str] = []
    if ENV_PATH.exists():
        lines = ENV_PATH.read_text(encoding="utf-8").splitlines()

    remaining = dict(values)
    output: list[str] = []

    for line in lines:
        stripped = line.strip()
        if stripped and not stripped.startswith("#") and "=" in line:
            key = line.split("=", 1)[0].strip()
            if key in remaining:
                output.append(f"{key}={remaining.pop(key)}")
                continue
        output.append(line)

    for key, value in remaining.items():
        output.append(f"{key}={value}")

    ENV_PATH.write_text("\n".join(output).rstrip() + "\n", encoding="utf-8")

    try:
        os.chmod(ENV_PATH, 0o600)
    except OSError:
        pass


async def main() -> None:
    api_id_raw = ask_env("TELEGRAM_API_ID", "TELEGRAM_API_ID")
    api_hash = ask_env("TELEGRAM_API_HASH", "TELEGRAM_API_HASH")
    phone = ask_env("TELEGRAM_PHONE", "Telefone da conta (+55DDDNUMERO)")

    try:
        api_id = int(api_id_raw)
    except ValueError as exc:
        raise SystemExit("TELEGRAM_API_ID deve ser numérico.") from exc

    if not api_hash or not phone:
        raise SystemExit("api_hash e telefone são obrigatórios.")

    client = TelegramClient(StringSession(), api_id, api_hash)

    await client.start(
        phone=phone,
        password=lambda: getpass.getpass(
            "Senha de verificação em duas etapas do Telegram (se pedir): "
        ),
        code_callback=lambda: input("Código recebido no Telegram: ").strip(),
    )

    me = await client.get_me()
    session = client.session.save()

    update_env(
        {
            "TELEGRAM_API_ID": str(api_id),
            "TELEGRAM_API_HASH": api_hash,
            "TELEGRAM_PHONE": phone,
            "TELEGRAM_SESSION": session,
        }
    )

    await client.disconnect()

    print("Login concluído e sessão salva no .env.")
    print(f"Conta: id={me.id} username={me.username or '-'} nome={me.first_name or '-'}")
    print("Não compartilhe o arquivo .env.")


if __name__ == "__main__":
    asyncio.run(main())
