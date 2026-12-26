"""Сервер целиком, а вместо шлюза – маленький имитатор в памяти. В интернет тесты не ходят."""

from __future__ import annotations

import asyncio
import hashlib
import json
import os
import secrets
from urllib.parse import parse_qs, urlsplit

from cryptography.fernet import Fernet

os.environ |= {
    "APP_MASTER_KEY": Fernet.generate_key().decode(), "APP_PUBLIC_URL": "https://app.test",
    "APP_GATEWAY_URL": "https://gate.test", "APP_DEMO_CODE": "4815",
}

import httpx  # noqa: E402
import pytest  # noqa: E402

from app.config import get_settings  # noqa: E402
from app.db import now  # noqa: E402
from app.gateway import signature  # noqa: E402
from app.web import create_app  # noqa: E402

ORIGIN = {"Origin": "https://app.test"}


class FakeGate:
    """Ведёт себя по документации шлюза: подпись, коды ошибок, один order_id – один платёж."""

    def __init__(self) -> None:
        self.programs: dict[str, dict] = {}  # api_key → ключи
        self.codes: dict[str, dict] = {}  # код → что просила программа
        self.payments: dict[str, dict] = {}
        self.owner: dict[str, str] = {}  # order_id → магазин
        self.asked: list[tuple[str, dict]] = []
        self.refuse: dict[str, str] = {}  # адрес → код ошибки
        self.broken: set[str] = set()  # адреса, где ответ теряется после выполнения
        self.live = False
        self.shop = "p-1"  # какой магазин выберет продавец на странице шлюза

    def agree(self, link: str) -> dict[str, str]:
        """Продавец нажал «Подключить» на странице шлюза."""
        asked = {k: v[0] for k, v in parse_qs(urlsplit(link).query).items()}
        code = secrets.token_hex(8)
        self.codes[code] = asked
        return {"code": code, "state": asked["state"]}

    async def __call__(self, request: httpx.Request) -> httpx.Response:
        path, body = request.url.path, request.content
        data = json.loads(body)
        self.asked.append((path, data))
        answer = self._answer(path, data, request, body)
        if path in self.broken:
            raise httpx.ReadTimeout("оборвалось", request=request)
        if isinstance(answer, str):
            return httpx.Response(200, json={"status": "FAIL", "code": answer, "error_message": "нет"})
        return httpx.Response(200, json={"status": "OK", "code": "0000", "data": answer})

    def _answer(self, path: str, data: dict, request: httpx.Request, body: bytes) -> dict | list | str:
        if path in self.refuse:
            return self.refuse[path]
        if path == "/v1/connect":
            asked = self.codes.pop(data["code"], {})
            if asked.get("challenge") != hashlib.sha256(data["verifier"].encode()).hexdigest():
                return "4009"
            keys = {name: f"{name}_{secrets.token_hex(4)}" for name in ("api_key", "secret", "events_secret")}
            keys |= {"events_url": asked["events_url"], "program_id": self.shop}
            same = [k for k, p in self.programs.items()
                    if (p["events_url"], p["program_id"]) == (keys["events_url"], self.shop)]
            for old in same:
                del self.programs[old]  # прежний ключ этой службы перестаёт работать
            self.programs[keys["api_key"]] = keys
            return {**keys, "shop": "Водоканал", "testing_mode": not self.live,
                    "cabinet_url": "https://gate.test/cabinet/test/programs/p-1"}
        keys = self.programs.get(request.headers["ElTolom-Api-Key"])
        nonce = request.headers["ElTolom-Nonce"]
        if not keys or signature(keys["secret"], nonce, body) != request.headers["ElTolom-Signature"]:
            return "4001"
        if path == "/v1/payments/list":
            return {"items": [], "next": None}
        if path == "/v1/payment-app":
            return [{"code": "mbank", "name": "MBank", "order": 1, "url": "https://mbank.test/{qr_data}"}]
        if path == "/v1/payments/query":
            payment = self.payments.get(data["order_id"])
            return payment if payment and self.owner[data["order_id"]] == keys["program_id"] else "4041"
        if data["order_id"] in self.payments:
            return "4005"
        self.owner[data["order_id"]] = keys["program_id"]
        self.payments[data["order_id"]] = payment = {
            "payment_id": secrets.token_hex(16), "order_id": data["order_id"], "amount": data["amount"],
            "status": "CREATED", "testing_mode": True, "reason": None, "resolution": None, "checkout_url": "https://gate.test/pay/1",
            "qr_data": "0002", "app_links": {}, "committed_at": None, "expires_at": "2099-01-01T00:00:00Z",
        }
        return payment

    def event(self, order_id: str, status: str, name: str = "payment.committed", **change) -> tuple[bytes, dict]:
        paid = {"committed_at": f"{now():%Y-%m-%dT%H:%M:%SZ}"} if status != "EXPIRED" else {}
        self.payments[order_id] |= {"status": status, **paid, **change}
        return self.signed({"event": name, "event_id": secrets.token_hex(4), "data": self.payments[order_id]})

    def signed(self, event: dict, org: str = "ovk") -> tuple[bytes, dict]:
        shop = self.owner.get(event["data"]["order_id"], self.shop)
        body, nonce = json.dumps(event).encode(), secrets.token_hex(8)
        secret = next(p["events_secret"] for p in self.programs.values()
                      if p["events_url"].endswith(f"/{org}") and p["program_id"] == shop)
        return body, {"ElTolom-Nonce": nonce, "ElTolom-Signature": signature(secret, nonce, body)}


@pytest.fixture
def gate() -> FakeGate:
    return FakeGate()


@pytest.fixture
async def app(gate, tmp_path):
    get_settings.cache_clear()
    settings = get_settings()
    settings.data = tmp_path
    app = create_app(httpx.MockTransport(gate))
    async with app.router.lifespan_context(app):
        yield app


class Person(httpx.AsyncClient):
    """Браузер или телефон одного человека."""

    def __init__(self, app) -> None:
        super().__init__(transport=httpx.ASGITransport(app=app), base_url="https://app.test")

    async def sign_in(self, email: str = "jypar@oshvodokanal.kg", code: str = "4815") -> httpx.Response:
        return await self.post("/api/cabinet/login", json={"email": email, "code": code}, headers=ORIGIN)

    async def press(self, org: str = "ovk") -> str:
        return (await self.post(f"/api/cabinet/eltolom/connect?org={org}", headers=ORIGIN)).json()["url"]

    async def pay(self, key: str = "payments.pay-0123456789abcdef", **change) -> httpx.Response:
        body = {"providerId": "p-water", "account": "31-00562", "amount": "205.00", "period": "сентябрь 2026"}
        return await self.post("/api/payments", json=body | change, headers={"Idempotency-Key": key})

    async def look(self, key: str = "payments.pay-0123456789abcdef") -> dict:
        return (await self.get(f"/api/payments/{key}")).json()


async def quiet(person: Person) -> None:
    """Дождаться, пока сервер закончит начатое в фоне."""
    work = person._transport.app.state.payments
    while tasks := [*work._placing.values(), *work._asking.values(), *work._rechecks]:
        await asyncio.wait(tasks, timeout=5)
        await asyncio.sleep(0)


@pytest.fixture
async def staff(app):
    async with Person(app) as person:
        await person.sign_in()
        yield person


@pytest.fixture
async def phone(app):
    async with Person(app) as person:
        yield person


@pytest.fixture
async def connected(staff, gate):
    back = await staff.get("/connect/return", params=gate.agree(await staff.press()))
    assert back.headers["location"].endswith("eltolom=ok")
    return staff
