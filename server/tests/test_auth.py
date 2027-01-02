"""Настоящий вход: APP_DEMO_CODE пуст, вместо почты и SMS – список отправленного."""

from __future__ import annotations

import asyncio
import re
import smtplib
import ssl
from datetime import timedelta

import pytest
from sqlalchemy import select, update

from app import auth, courier
from app.config import get_settings
from app.db import Code, Login, Person, now
from tests.conftest import ORIGIN
from tests.conftest import Person as Browser

PHONE = "+996 555 12-34-56"
BOSS = "boss@eltolom.kg"


@pytest.fixture
def sent(monkeypatch):
    box: list[tuple[str, str]] = []

    async def sms(to: str, text: str) -> None:
        box.append((to, text))

    monkeypatch.setattr(courier, "send_sms", sms)
    monkeypatch.setattr(courier, "_mail", lambda to, subject, text: box.append((to, subject)))
    return box


@pytest.fixture
async def real(app, sent):
    """Сервер в настоящем режиме."""
    settings = get_settings()
    settings.demo_code, settings.smtp_host, settings.admins = "", "smtp.test", f" {BOSS.upper()}, "
    return app


@pytest.fixture
async def phone(real):
    async with Browser(real) as browser:
        yield browser


def code_in(sent) -> str:
    return re.search(r"\d{6}", sent[-1][1])[0]


def other(code: str) -> str:
    return f"{(int(code) + 1) % 10**6:06}"


async def ask(browser, to=PHONE, method="phone"):
    return await browser.post("/api/auth/code", json={"method": method, "to": to})


async def enter(browser, code, to=PHONE, method="phone"):
    return await browser.post("/api/auth/login", json={"method": method, "to": to, "code": code})


async def sign_in(browser, sent, to=PHONE, method="phone") -> dict:
    assert (await ask(browser, to, method)).status_code == 200
    answer = await enter(browser, code_in(sent), to, method)
    assert answer.status_code == 200, answer.text
    return answer.json()


def bearer(answer: dict) -> dict:
    return {"Authorization": f"Bearer {answer['token']}"}


async def me(browser, answer: dict) -> int:
    return (await browser.get("/api/auth/me", headers=bearer(answer))).status_code


async def later(app, **change) -> None:
    """Сдвинуть часы последнего кода назад."""
    async with app.state.sessions.begin() as session:
        for row in await session.scalars(select(Code)):
            row.sent_at -= timedelta(**change)


async def cabinet(browser, sent, email: str):
    asked = await browser.post("/api/cabinet/code", json={"email": email}, headers=ORIGIN)
    if asked.status_code != 200:
        return asked
    body = {"email": email, "code": code_in(sent)}
    return await browser.post("/api/cabinet/login", json=body, headers=ORIGIN)


# ── жители ────────────────────────────────────────────────────────────

async def test_person_enters_with_the_sent_code(phone, sent):
    assert (await phone.get("/api/auth")).json() == {"demoCode": None, "methods": ["phone", "email"], "codeLength": 6}
    asked = await ask(phone)
    assert asked.json() == {}  # настоящий код в ответе не называем
    assert sent[0][0] == "+996555123456"
    answer = (await enter(phone, code_in(sent), "996555123456")).json()  # тот же номер, набран иначе
    assert answer["person"]["phone"] == "+996555123456"
    assert await me(phone, answer) == 200


async def test_known_demo_code_does_not_open_the_real_login(phone, sent):
    await ask(phone)
    assert (await enter(phone, "4815")).json()["field"] == "code"
    assert (await phone.post(
        "/api/cabinet/login", json={"email": "jypar@oshvodokanal.kg", "code": "4815"}, headers=ORIGIN
    )).json()["field"] == "email"


async def test_same_person_on_the_second_phone(phone, sent, real):
    first = await sign_in(phone, sent)
    await later(real, minutes=2)
    second = await sign_in(phone, sent)
    assert first["person"] == second["person"] and first["token"] != second["token"]


async def test_code_works_once_and_ten_minutes(phone, sent, real):
    await ask(phone)
    assert (await enter(phone, code_in(sent))).status_code == 200
    assert (await enter(phone, code_in(sent))).json()["field"] == "old"
    await later(real, minutes=2)
    await ask(phone)
    await later(real, minutes=11)
    assert (await enter(phone, code_in(sent))).json()["field"] == "old"


async def test_guessing_stops_after_five_tries_even_at_once(phone, sent):
    await ask(phone)
    right = code_in(sent)
    answers = await asyncio.gather(*(enter(phone, other(right)) for _ in range(20)))
    assert sorted(a.json()["field"] for a in answers) == ["code"] * 5 + ["old"] * 15
    assert (await enter(phone, right)).json()["field"] == "old"


async def test_codes_are_not_sent_too_often(phone, sent, real):
    assert (await ask(phone)).status_code == 200
    soon = await ask(phone)
    assert soon.status_code == 429 and 0 < soon.json()["value"] <= 60
    for _ in range(4):
        await later(real, minutes=2)
        assert (await ask(phone)).status_code == 200
    await later(real, minutes=2)
    many = await ask(phone)
    assert many.status_code == 429 and many.json()["value"] > 60 and len(sent) == 5


async def test_sms_have_a_daily_limit(phone, sent):
    courier.sms_limit._times = 1
    assert (await ask(phone)).status_code == 200
    assert (await ask(phone)).json()["field"] == "wait"  # отказ потолок не расходует
    assert (await ask(phone, "+996 700 00 00 01")).json()["field"] == "send"
    assert (await ask(phone, "a@b.kg", "email")).status_code == 200


@pytest.mark.parametrize(("method", "to"), [
    ("phone", "+7 999 123 45 67"), ("phone", "555123456"), ("phone", "+99655512345"),
    ("email", "нет"), ("email", "a@b.kg,c@d.kg"), ("email", "a@b"),
])
async def test_bad_address(phone, sent, method, to):
    answer = await ask(phone, to, method)
    assert (answer.status_code, answer.json()["field"]) == (400, "to")
    assert not sent


async def test_no_sms_provider_closes_only_the_phone_login(phone, sent, monkeypatch):
    monkeypatch.setattr(courier, "send_sms", None)
    assert (await phone.get("/api/auth")).json()["methods"] == ["email"]
    assert (await ask(phone)).json()["field"] == "method"
    assert (await ask(phone, "@aigerim", "telegram")).json()["field"] == "method"
    await sign_in(phone, sent, "Aigerim@Mail.kg", "email")


async def test_undelivered_code_is_said_aloud(phone, sent, monkeypatch, caplog):
    async def broken(to: str, text: str) -> None:
        raise OSError(f"нет связи {to} {text}")

    monkeypatch.setattr(courier, "send_sms", broken)
    answer = await ask(phone)
    assert (answer.status_code, answer.json()["field"]) == (409, "send")
    assert "555123456" not in caplog.text


async def test_logout_closes_the_token_and_all_the_others(phone, sent, real):
    tokens = []
    for _ in range(3):
        tokens.append(await sign_in(phone, sent))
        await later(real, minutes=2)
    await phone.post("/api/auth/logout", json={}, headers=bearer(tokens[0]))
    assert [await me(phone, t) for t in tokens] == [401, 200, 200]
    await phone.post("/api/auth/logout", json={"others": True}, headers=bearer(tokens[1]))
    assert [await me(phone, t) for t in tokens] == [401, 200, 401]


async def test_no_token_no_person(phone):
    assert (await phone.get("/api/auth/me")).status_code == 401
    assert (await phone.get("/api/auth/me", headers={"Authorization": "Bearer чужой".encode()})).status_code == 401
    assert (await phone.delete("/api/auth/me")).status_code == 401


async def test_unused_login_ends(phone, sent, real):
    answer = await sign_in(phone, sent)
    async with real.state.sessions.begin() as session:
        await session.execute(update(Login).values(seen_at=now() - timedelta(days=181)))
    assert await me(phone, answer) == 401


async def test_new_number_needs_a_code_and_must_be_free(phone, sent):
    answer = await sign_in(phone, sent)
    new = "+996 700 11 22 33"
    body = {"method": "phone", "to": new, "code": "000000"}
    assert (await phone.post("/api/auth/contact", json=body)).status_code == 401
    assert (await phone.post("/api/auth/contact", json=body, headers=bearer(answer))).json()["field"] == "old"
    await ask(phone, new)
    changed = await phone.post("/api/auth/contact", json=body | {"code": code_in(sent)}, headers=bearer(answer))
    assert changed.json()["phone"] == "+996700112233"

    busy = "+996 777 00 00 00"
    await sign_in(phone, sent, busy)
    async with phone._transport.app.state.sessions.begin() as session:
        await session.execute(update(Code).values(sent_at=now() - timedelta(minutes=2)))
    await ask(phone, busy)
    body = {"method": "phone", "to": busy, "code": code_in(sent)}
    taken = await phone.post("/api/auth/contact", json=body, headers=bearer(answer))
    assert (taken.status_code, taken.json()["field"]) == (409, "taken")


async def test_deleted_account_leaves_nothing(phone, sent, real):
    answer = await sign_in(phone, sent)
    assert (await phone.delete("/api/auth/me", headers=bearer(answer))).status_code == 200
    assert await me(phone, answer) == 401
    async with real.state.sessions() as session:
        assert not (await session.scalars(select(Person))).all()
        assert not (await session.scalars(select(Login))).all()


async def test_neither_codes_nor_tokens_are_in_the_database(phone, sent, tmp_path):
    answer = await sign_in(phone, sent)
    await ask(phone, "+996 700 00 00 02")
    data = b"".join(f.read_bytes() for f in tmp_path.iterdir())
    assert answer["token"].encode() not in data and code_in(sent).encode() not in data


# ── демо и настоящий вход не смешиваются ──────────────────────────────

async def test_demo_guest_is_not_the_owner_of_the_number(phone, sent):
    owner = await sign_in(phone, sent)
    get_settings().demo_code = "4815"
    assert (await phone.get("/api/auth")).json() == {
        "demoCode": "4815", "methods": ["phone", "email", "telegram"], "codeLength": 4,
    }
    assert await me(phone, owner) == 401
    assert (await ask(phone)).status_code == 200 and len(sent) == 1
    assert (await enter(phone, "0000")).json()["field"] == "code"
    guests = [(await enter(phone, "4815")).json() for _ in range(2)]
    assert len({g["person"]["id"] for g in (owner, *guests)}) == 3
    get_settings().demo_code = ""
    assert [await me(phone, g) for g in guests] == [401, 401]
    await auth.tidy(phone._transport.app.state.sessions)
    assert await me(phone, owner) == 200


# ── сотрудники ────────────────────────────────────────────────────────

async def test_admin_invites_staff_and_closes_access(real, sent):
    async with Browser(real) as boss, Browser(real) as staff:
        assert (await cabinet(staff, sent, "jypar@oshvodokanal.kg")).json()["field"] == "email"
        assert (await cabinet(boss, sent, BOSS)).json() == {
            "email": BOSS, "name": "Админ ElTolom", "org": None, "admin": True,
        }

        # Своей почты у службы может не быть: админ добавит любую.
        new = {"email": "Jypar@mail.ru", "name": " Жыпар  Турсунова "}
        added = (await boss.post("/api/cabinet/staff?org=ovk", json=new, headers=ORIGIN)).json()
        assert (added["email"], added["name"], added["lastLoginAt"]) == ("jypar@mail.ru", "Жыпар Турсунова", None)
        assert added["mailed"] and sent[-1] == ("jypar@mail.ru", "Вам открыт кабинет ElTolom: Ошводоканал")
        again = await boss.post("/api/cabinet/staff?org=tzl", json=new, headers=ORIGIN)
        assert (again.status_code, again.json()["field"]) == (409, "email")

        # Ещё не входил – письмо можно послать снова, вошёл – уже незачем.
        before = len(sent)
        reminded = await boss.post("/api/cabinet/staff?org=ovk", json=new, headers=ORIGIN)
        assert (reminded.status_code, reminded.json()["mailed"], len(sent)) == (200, True, before + 1)
        assert (await cabinet(staff, sent, "jypar@mail.ru")).json()["org"] == "ovk"
        again = await boss.post("/api/cabinet/staff?org=ovk", json=new, headers=ORIGIN)
        assert (again.status_code, again.json()["field"]) == (409, "email")
        assert len((await boss.get("/api/cabinet/staff")).json()["items"]) == 1
        assert (await staff.get("/api/cabinet/me")).json()["name"] == "Жыпар Турсунова"
        assert (await boss.get("/api/cabinet/staff")).json()["items"][0]["lastLoginAt"]

        gone = {"email": "jypar@mail.ru"}
        wrong = await boss.post("/api/cabinet/staff/remove?org=tzl", json=gone, headers=ORIGIN)
        assert wrong.status_code == 404
        assert (await boss.post("/api/cabinet/staff/remove?org=ovk", json=gone, headers=ORIGIN)).status_code == 200
        assert (await staff.get("/api/cabinet/me")).status_code == 401  # сразу, а не через 12 часов


async def test_staff_manages_only_own_service_and_domain(real, sent):
    async with Browser(real) as staff:
        for org, email in (("ovk", "jypar@oshvodokanal.kg"), ("tzl", "cholpon@osh-tazalyk.kg")):
            await auth.invite(real.state.sessions, org, email, "Сотрудник")
        await cabinet(staff, sent, "jypar@oshvodokanal.kg")
        assert [m["org"] for m in (await staff.get("/api/cabinet/staff")).json()["items"]] == ["ovk"]

        async def add(org: str, email: str) -> int:
            body = {"email": email, "name": "Новый"}
            return (await staff.post(f"/api/cabinet/staff?org={org}", json=body, headers=ORIGIN)).status_code

        assert await add("ovk", "bakyt@oshvodokanal.kg") == 200
        assert await add("ovk", "friend@mail.ru") == 400
        assert await add("tzl", "friend@osh-tazalyk.kg") == 403

        for org, email, status in (("ovk", "jypar@oshvodokanal.kg", 400), ("tzl", "cholpon@osh-tazalyk.kg", 403)):
            gone = await staff.post(f"/api/cabinet/staff/remove?org={org}", json={"email": email}, headers=ORIGIN)
            assert gone.status_code == status


async def test_invitation_survives_broken_mail(real, sent, monkeypatch):
    async with Browser(real) as boss:
        await cabinet(boss, sent, BOSS)

        def broken(*_) -> None:
            raise OSError

        monkeypatch.setattr(courier, "_mail", broken)
        new = {"email": "bakyt@oshvodokanal.kg", "name": "Бакыт"}
        assert (await boss.post("/api/cabinet/staff?org=ovk", json=new, headers=ORIGIN)).json()["mailed"] is False
        assert len((await boss.get("/api/cabinet/staff")).json()["items"]) == 1


async def test_persons_code_does_not_open_the_cabinet(phone, sent):
    await ask(phone, BOSS, "email")
    body = {"email": BOSS, "code": code_in(sent)}
    assert (await phone.post("/api/cabinet/login", json=body, headers=ORIGIN)).json()["field"] == "old"
    assert (await phone.get("/api/cabinet/me")).status_code == 401


async def test_cabinet_login_ends_after_twelve_hours_and_on_logout(real, sent):
    async with Browser(real) as boss:
        await cabinet(boss, sent, BOSS)
        cookie = boss.cookies["eltolom_cabinet"]
        await boss.post("/api/cabinet/logout", headers=ORIGIN)
        boss.cookies.set("eltolom_cabinet", cookie)
        assert (await boss.get("/api/cabinet/me")).status_code == 401  # украденная cookie после выхода мертва
        boss.cookies.clear()
        await later(real, minutes=2)
        await cabinet(boss, sent, BOSS)
        async with real.state.sessions.begin() as session:
            await session.execute(update(Login).values(created_at=now() - timedelta(hours=13)))
        assert (await boss.get("/api/cabinet/me")).status_code == 401


async def test_staff_list_is_closed_in_demo(staff):
    assert (await staff.get("/api/cabinet/staff")).json()["field"] == "demo"


# ── письмо ────────────────────────────────────────────────────────────

@pytest.mark.parametrize(("host", "port", "steps"), [
    ("smtp.test", 465, ["ssl", "login", "send"]),
    ("smtp.test", 587, ["plain", "starttls", "login", "send"]),
    ("127.0.0.1", 1025, ["plain", "login", "send"]),
])
async def test_password_travels_only_encrypted(app, monkeypatch, host, port, steps):
    done, letters = [], []

    def checked(context) -> None:
        assert context and context.verify_mode == ssl.CERT_REQUIRED and context.check_hostname

    def fake(kind):
        class Smtp:
            def __init__(self, *_, timeout, context=None):
                if kind == "ssl":
                    checked(context)
                done.append(kind)

            def __enter__(self): return self
            def __exit__(self, *_): return None
            def starttls(self, *, context): checked(context); done.append("starttls")  # noqa: E702
            def login(self, *_): done.append("login")
            def send_message(self, letter): done.append("send"); letters.append(letter)  # noqa: E702
        return Smtp

    monkeypatch.setattr(smtplib, "SMTP", fake("plain"))
    monkeypatch.setattr(smtplib, "SMTP_SSL", fake("ssl"))
    settings = get_settings()
    settings.smtp_host, settings.smtp_port, settings.smtp_user = host, port, "robot@eltolom.kg"
    await courier.deliver("email", "a@b.kg", "123456")
    assert done == steps
    assert letters[0]["From"] == "robot@eltolom.kg" and "123456" in letters[0].get_content()
