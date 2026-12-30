from __future__ import annotations

import asyncio
import sqlite3
from datetime import timedelta
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest
from cryptography.fernet import Fernet
from sqlalchemy import select

from app import links
from app.config import get_settings
from app.db import Asked, Link, open_db
from app.web import create_app
from tests.conftest import ORIGIN, Person, quiet


async def state(person, org="ovk"):
    return (await person.get(f"/api/cabinet/eltolom?org={org}")).json()


async def ready(phone):
    return {s["providerId"] for s in (await phone.get("/api/pay/services")).json()["items"] if s["ready"]}


async def test_one_button_connects_the_service(staff, phone, gate):
    assert (await state(staff))["status"] == "off"
    link = await staff.press()
    asked = parse_qs(urlsplit(link).query)
    assert link.startswith("https://gate.test/connect?")
    assert asked["events_url"] == ["https://app.test/api/eltolom/events/ovk"]
    assert len(asked["name"][0]) <= 60
    back = await staff.get("/connect/return", params=gate.agree(link))
    assert back.status_code == 303
    assert back.headers["location"] == "https://app.test/admin/#/svc/pay?eltolom=ok"
    now = await state(staff)
    assert (now["status"], now["shop"], now["test"]) == ("on", "Водоканал", True)
    assert now["cabinetUrl"].startswith("https://gate.test/cabinet/")
    assert await ready(phone) == {"p-water"}


async def test_keys_stay_on_the_server(connected, gate, tmp_path):
    keys = next(iter(gate.programs.values()))
    seen = (await connected.get("/api/cabinet/eltolom?org=ovk")).text
    stored = b"".join(p.read_bytes() for p in tmp_path.iterdir())
    for name in ("api_key", "secret", "events_secret"):
        assert keys[name] not in seen
        assert keys[name].encode() not in stored
    assert sqlite3.connect(tmp_path / "app.db").execute("select count(*) from links").fetchone() == (1,)


async def test_someone_elses_return_link_does_not_connect(app, staff, gate):
    """Злоумышленник согласился на свой магазин и подсунул ссылку возврата другому человеку."""
    link = gate.agree(await staff.press())
    async with Person(app) as stranger:
        assert "error" in (await stranger.get("/connect/return", params=link)).headers["location"]
        await stranger.sign_in("bakyt@oshvodokanal.kg")
        assert "error" in (await stranger.get("/connect/return", params=link)).headers["location"]
    assert (await state(staff))["status"] == "off"


async def test_browser_may_open_the_return_link_twice(connected, gate):
    link = gate.agree(await connected.press())
    assert (await connected.get("/connect/return", params=link)).headers["location"].endswith("=ok")
    asked = len(gate.asked)
    again = await connected.get("/connect/return", params=link)
    assert again.headers["location"].endswith("=ok")
    assert sum(path == "/v1/connect" for path, _ in gate.asked) == 2 and len(gate.asked) == asked


async def test_two_returns_at_once_leave_a_working_key(connected, gate):
    links = [gate.agree(await connected.press()) for _ in range(2)]
    backs = await asyncio.gather(*(connected.get("/connect/return", params=link) for link in links + links))
    assert all(back.headers["location"].endswith("=ok") for back in backs)
    assert (await state(connected))["status"] == "on"


async def test_refusal_and_broken_exchange_keep_the_old_connection(connected, gate):
    asked = gate.agree(await connected.press())
    back = await connected.get("/connect/return", params={"error": "cancelled", "state": asked["state"]})
    assert back.headers["location"].endswith("eltolom=cancelled")
    asked = gate.agree(await connected.press())
    gate.refuse["/v1/connect"] = "4009"
    assert (await connected.get("/connect/return", params=asked)).headers["location"].endswith("eltolom=error")
    assert (await state(connected))["status"] == "on"


async def test_real_money_keys_are_not_taken_while_everyone_knows_the_code(staff, gate):
    gate.live = True
    back = await staff.get("/connect/return", params=gate.agree(await staff.press()))
    assert back.headers["location"].endswith("eltolom=live")
    assert (await state(staff))["status"] == "off"


async def test_switched_off_in_eltolom_shows_the_button_again(connected, phone, gate):
    gate.programs.clear()
    assert (await state(connected))["status"] == "lost"
    assert await ready(phone) == set()
    await connected.get("/connect/return", params=gate.agree(await connected.press()))
    assert (await state(connected))["status"] == "on"


async def test_old_refusal_does_not_switch_off_the_new_connection(app, connected, gate, monkeypatch):
    """Ответ «ключ не подходит» на старый ключ пришёл уже после повторного подключения."""
    ask = app.state.gateway.ask

    async def reconnect_meanwhile(path, data, keys=None):
        if path == "/v1/payments/list":
            await connected.get("/connect/return", params=gate.agree(await connected.press()))
        return await ask(path, data, keys)

    monkeypatch.setattr(app.state.gateway, "ask", reconnect_meanwhile)
    assert (await state(connected))["status"] == "on"


async def test_new_master_key_asks_for_the_button(connected, phone, gate, tmp_path):
    made = (await phone.pay()).json()
    body, headers = gate.event(made["receiptNo"], "COMMITTED")
    settings, old = get_settings(), get_settings().master_key
    settings.master_key = type(old)(Fernet.generate_key().decode())
    try:
        app = create_app(httpx.MockTransport(gate))
        async with app.router.lifespan_context(app), Person(app) as person:
            await person.sign_in()
            assert (await state(person))["status"] == "lost"
            assert await ready(person) == set()
            assert (await person.look())["status"] == "waiting"
            assert (await person.post("/api/eltolom/events/ovk", content=body, headers=headers)).status_code == 401
            await person.get("/connect/return", params=gate.agree(await person.press()))
            assert (await state(person))["status"] == "on"
            await quiet(person)
            assert (await person.look())["status"] == "paid"
    finally:
        settings.master_key = old


async def test_hanging_gateway_does_not_hold_the_cabinet(app, connected, gate, monkeypatch):
    async def hang(*_):
        await asyncio.sleep(60)

    monkeypatch.setattr(app.state.gateway, "ask", hang)
    monkeypatch.setattr(links, "ANSWER_IN", 0.05)
    assert (await state(connected))["status"] == "on"


async def test_silent_gateway_is_not_a_switch_off(connected, gate):
    gate.broken.add("/v1/payments/list")
    assert (await state(connected))["status"] == "on"


async def test_only_own_service(app, connected):
    async with Person(app) as other:
        assert (await other.get("/api/cabinet/eltolom?org=ovk")).status_code == 401
        assert (await other.post("/api/cabinet/eltolom/connect?org=ovk", headers=ORIGIN)).status_code == 401
        assert (await other.sign_in("a@oshelectro.kg")).json() == {"org": "ose", "admin": False}
        for path in ("eltolom", "payments"):
            assert (await other.get(f"/api/cabinet/{path}?org=ovk")).status_code == 403
        assert (await other.post("/api/cabinet/eltolom/connect?org=ovk", headers=ORIGIN)).status_code == 403


async def test_admin_connects_any_service(app, gate):
    async with Person(app) as admin:
        assert (await admin.sign_in("a.kadyrov@eltolom.example")).json() == {"org": None, "admin": True}
        back = await admin.get("/connect/return", params=gate.agree(await admin.press("ose")))
        assert back.headers["location"].endswith("/admin/#/adm/orgs/ose?eltolom=ok")
        assert (await admin.get("/api/cabinet/eltolom?org=org-1760430000")).status_code == 404  # завёл, а не открыли
    async with Person(app) as other:
        await other.sign_in()
        assert (await other.get("/api/cabinet/eltolom?org=org-1760430000")).status_code == 403


async def test_agreed_after_going_back(connected, gate):
    """«Назад» в браузере открывает страницу шлюза с тем же state: там можно передумать."""
    gate.programs.clear()
    link = gate.agree(url := await connected.press())
    for first in ("cancelled", "live", "error"):
        gate.live = first == "live"
        gate.refuse = {"/v1/connect": "5001"} if first == "error" else {}
        params = {"error": "cancelled", "state": link["state"]} if first == "cancelled" else gate.agree(url)
        back = await connected.get("/connect/return", params=params)
        assert back.headers["location"].endswith(f"eltolom={first}")
        assert (await state(connected))["status"] != "on"
    gate.live, gate.refuse = False, {}
    for _ in range(2):  # и ещё раз после «ok», когда программу отключили
        back = await connected.get("/connect/return", params=gate.agree(url))
        assert back.headers["location"].endswith("eltolom=ok")
        assert (await state(connected))["status"] == "on"
        gate.programs.clear()


async def test_admin_who_came_back_too_late_sees_the_right_service(app, connected, gate):
    async with Person(app) as admin:
        await admin.sign_in("a.kadyrov@eltolom.example")
        link = gate.agree(await admin.press("ose"))
        async with app.state.sessions.begin() as session:
            (await session.get_one(Asked, link["state"])).created_at -= timedelta(minutes=61)
        await connected.press()  # новое нажатие старые записи не стирает
        back = await admin.get("/connect/return", params=link)
        assert back.headers["location"].endswith("/admin/#/adm/orgs/ose?eltolom=error")
        back = await admin.get("/connect/return", params={"state": "нет такого", "code": "1"})
        assert back.headers["location"].endswith("/admin/#/adm/orgs?eltolom=error")


async def test_shop_without_a_bank(app, connected, phone, gate):
    """Шлюз подключает и магазин без банка, а платёж для него не создаёт."""
    assert (await state(connected))["bank"] is None  # ещё не пробовали
    gate.refuse["/v1/payments"] = "4006"
    assert (await phone.pay()).status_code == 409
    assert (await state(connected))["bank"] is False and await ready(phone) == set()
    async with app.state.sessions.begin() as session:
        (await session.scalar(select(Link))).bank_at -= timedelta(minutes=3)
    assert await ready(phone) == {"p-water"}  # банк могли подключить: даём попробовать
    gate.refuse = {}
    assert (await phone.pay("payments.pay-after-the-bank-came")).json()["status"] == "waiting"
    assert (await state(connected))["bank"] is True and await ready(phone) == {"p-water"}


async def test_connecting_again_forgets_the_old_refusal(connected, phone, gate):
    gate.refuse["/v1/payments"] = "4006"
    await phone.pay()
    await connected.get("/connect/return", params=gate.agree(await connected.press()))
    assert (await state(connected))["bank"] is None and await ready(phone) == {"p-water"}


async def test_database_of_the_previous_version(tmp_path):
    """Обновление ставят поверх готовой базы: новых столбцов в ней ещё нет."""
    engine, _ = await open_db(tmp_path)
    await engine.dispose()
    new = (
        ("links", "bank"), ("links", "bank_at"), ("asked", "code"), ("payments", "decided_at"), ("payments", "bill_id"),
    )
    with sqlite3.connect(tmp_path / "app.db") as base:
        base.execute("DROP INDEX ix_payments_bill_id")
        for table, column in new:
            base.execute(f"ALTER TABLE {table} DROP COLUMN {column}")
        base.execute(
            "INSERT INTO links (org, program_id, current, works, keys, shop, cabinet_url, test, connected_at)"
            " VALUES ('ovk', 'p-1', 1, 0, x'00', 'Водоканал', '', 1, '2026-12-25 15:00:00.000000')"
        )
    for _ in range(2):  # и второй запуск уже ничего не меняет
        engine, sessions = await open_db(tmp_path)
        async with sessions.begin() as session:
            link = await session.scalar(select(Link))
            assert (link.shop, link.bank_at) == ("Водоканал", None)
            link.bank = True
        await engine.dispose()
    with sqlite3.connect(tmp_path / "app.db") as base:
        base.execute("DROP INDEX ix_payments_bill_id")  # есть снова: без неё эта строка упадёт
        base.execute("ALTER TABLE links DROP COLUMN current")
    with pytest.raises(RuntimeError, match="links нет current"):
        await open_db(tmp_path)
    with sqlite3.connect(tmp_path / "app.db") as base:  # столбцы все, но у службы одно подключение на все программы
        base.execute("DROP TABLE links")
        base.execute(
            "CREATE TABLE links (org PRIMARY KEY, program_id, current, works, keys, shop, cabinet_url, test,"
            " connected_at, bank, bank_at)"
        )
    with pytest.raises(RuntimeError, match="links другой первичный ключ"):
        await open_db(tmp_path)


async def test_login(app, phone):
    assert (await phone.sign_in(code="0000")).json()["field"] == "code"
    assert (await phone.sign_in("who@gmail.com")).json()["field"] == "email"
    assert (await phone.sign_in("x@evil.kg@oshvodokanal.kg")).json()["field"] == "email"
    cookie = (await phone.sign_in()).headers["set-cookie"].lower()
    assert "httponly" in cookie and "secure" in cookie and "samesite=lax" in cookie
    await phone.post("/api/cabinet/logout", headers=ORIGIN)
    assert (await phone.get("/api/cabinet/eltolom?org=ovk")).status_code == 401
    for _ in range(40):
        answer = await phone.sign_in(code="0000")
    assert answer.status_code == 429


async def test_no_code_closes_the_cabinet_at_once(staff):
    get_settings().demo_code = ""
    assert (await staff.sign_in(code="")).status_code == 400
    assert (await staff.get("/api/cabinet/eltolom?org=ovk")).status_code == 401


async def test_foreign_site_cannot_press_the_button(staff):
    for headers in ({}, {"Origin": "https://evil.test"}, {"Origin": "null"}):
        assert (await staff.post("/api/cabinet/eltolom/connect?org=ovk", headers=headers)).status_code == 403
