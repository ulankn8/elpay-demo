"""Разговор со шлюзом: https://eltolom.kg/docs"""

from __future__ import annotations

import hashlib
import hmac
import json
import secrets
from typing import Any

import httpx


class GatewayError(Exception):
    """Шлюз ответил отказом. `code` – из таблицы кодов в его документации."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(f"{code}: {message}")
        self.code = code


class NoAnswer(Exception):
    """Ответа нет или он непонятен. Платёж мог успеть создаться."""


def signature(secret: str, nonce: str, body: bytes) -> str:
    return hmac.new(secret.encode(), nonce.encode() + b"\n" + body + b"\n", hashlib.sha512).hexdigest().upper()


def genuine(secret: str, nonce: str, body: bytes, given: str) -> bool:
    return hmac.compare_digest(signature(secret, nonce, body).encode(), given.encode())


class Gateway:
    def __init__(self, url: str, transport: httpx.AsyncBaseTransport | None = None) -> None:
        # Банк иногда отвечает долго, шлюз просит ждать до 70 секунд.
        self._http = httpx.AsyncClient(
            base_url=url, transport=transport, timeout=httpx.Timeout(70.0, connect=10.0), trust_env=False
        )

    async def close(self) -> None:
        await self._http.aclose()

    async def ask(self, path: str, data: dict[str, Any], keys: dict[str, str] | None = None) -> Any:
        body = json.dumps(data, ensure_ascii=False).encode()
        headers = {"Content-Type": "application/json"}
        if keys:
            nonce = secrets.token_hex(16)
            headers |= {
                "ElTolom-Api-Key": keys["api_key"],
                "ElTolom-Nonce": nonce,
                "ElTolom-Signature": signature(keys["secret"], nonce, body),
            }
        try:
            response = await self._http.post(path, content=body, headers=headers)
            answer = response.raise_for_status().json()
            if answer["status"] == "OK":
                return answer["data"]
            code, message = str(answer["code"]), str(answer.get("error_message", ""))
        except (httpx.HTTPError, ValueError, KeyError, TypeError) as error:
            raise NoAnswer(f"{path}: {type(error).__name__}") from error
        raise GatewayError(code, message)
