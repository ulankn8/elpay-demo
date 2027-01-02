"""Шифрование ключей в базе, сотрудник кабинета и счётчик попыток. Сам вход – app/auth.py."""

from __future__ import annotations

import json
import time
from collections import defaultdict, deque
from dataclasses import dataclass
from typing import Any

from cryptography.fernet import Fernet

from app.config import get_settings


def _box() -> Fernet:
    return Fernet(get_settings().master_key.get_secret_value())


def seal(value: Any) -> bytes:
    return _box().encrypt(json.dumps(value).encode())


def unseal(value: bytes, ttl: int | None = None) -> Any:
    return json.loads(_box().decrypt(value, ttl))


@dataclass(frozen=True)
class Staff:
    email: str
    org: str | None  # None – админ ElTolom, ему доступны все службы
    name: str = ""

    @property
    def admin(self) -> bool:
        return self.org is None


class Limiter:
    """Не больше `times` раз за `seconds` с одного адреса. Живёт в памяти: процесс у сервера один."""

    def __init__(self, times: int, seconds: int) -> None:
        self._times, self._seconds = times, seconds
        self._seen: dict[str, deque[float]] = defaultdict(deque)

    def allows(self, who: str) -> bool:
        moment = time.monotonic()
        if len(self._seen) > 10_000:
            self._seen = defaultdict(deque, {k: v for k, v in self._seen.items() if v[-1] > moment - self._seconds})
        seen = self._seen[who]
        while seen and seen[0] <= moment - self._seconds:
            seen.popleft()
        if len(seen) >= self._times:
            return False
        seen.append(moment)
        return True
