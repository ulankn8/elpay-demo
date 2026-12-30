from __future__ import annotations

import asyncio
import json
from datetime import timedelta

import httpx
import pytest

from app import bills, payments
from app.config import get_settings
from app.db import Payment
from app.security import Limiter
from app.web import create_app
from tests.conftest import Person, quiet

KEY = "payments.pay-0123456789abcdef"
EVENTS = "/api/eltolom/events/ovk"


async def move(app, number: int = 1, **ago):
    """Перевести часы: сделать платёж старше."""
    async with app.state.sessions.begin() as session:
        payment = await session.get_one(Payment, number)
        for name, seconds in ago.items():
            setattr(payment, name, getattr(payment, name) - timedelta(seconds=seconds))


async def test_payment_from_qr_to_receipt(connected, phone, gate):
    made = (await phone.pay()).json()
    assert (made["status"], made["amount"], made["test"], made["title"]) == ("waiting", 205.0, True, "Ошводоканал")
    assert made["checkoutUrl"] and made["qrData"] == "0002" and made["banks"] == [] and made["paidAt"] is None
    path, sent = next(a for a in gate.asked if a[0] == "/v1/payments")
    assert sent["amount"] == "205.00" and sent["order_id"] == made["receiptNo"]
    assert sent["description"] == "Ошводоканал, лицевой счёт 31-00562, сентябрь 2026"
    body, headers = gate.event(made["receiptNo"], "COMMITTED", committed_at="2026-12-25T15:02:11Z")
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    paid = await phone.look()
    assert (paid["status"], paid["paidAt"]) == ("paid", "2026-12-25T15:02:11Z")
    row = (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]
    assert (row["receiptNo"], row["status"], row["account"]) == (made["receiptNo"], "paid", "31-00562")


async def test_same_key_is_the_same_payment(connected, phone, gate):
    first, second = await asyncio.gather(phone.pay(), phone.pay())
    third = await phone.pay()
    assert first.json()["receiptNo"] == second.json()["receiptNo"] == third.json()["receiptNo"]
    assert len(gate.payments) == 1
    assert (await phone.pay(amount="300.00")).status_code == 400
    assert (await phone.pay(account="31-99999")).status_code == 400


async def test_service_without_the_button_takes_no_money(phone, gate):
    answer = await phone.pay()
    assert answer.status_code == 409 and "Ошводоканал" in answer.json()["message"]
    assert gate.asked == []
    assert (await phone.look())["message"] == "Такого платежа нет"


@pytest.mark.parametrize("code", ["4001", "4006", "5003"])
async def test_service_switched_off_or_without_a_bank(connected, phone, gate, code):
    gate.refuse["/v1/payments"] = code
    refused = await phone.pay()
    # Отказ банка – это платёж, который не вышел: можно попробовать ещё раз.
    assert refused.json()["status"] == "failed" if code == "5003" else refused.status_code == 409
    ready = (await phone.get("/api/pay/services")).json()["items"][0]["ready"]
    assert ready is False
    link = (await connected.get("/api/cabinet/eltolom?org=ovk")).json()
    assert (link["status"], link["bank"]) == (("lost", None) if code == "4001" else ("on", False))


@pytest.mark.parametrize("code", ["4005", "4008", "5001"])
async def test_unclear_refusal_is_asked_about_again(app, connected, phone, gate, code):
    """Платёж в шлюзе мог появиться, поэтому хоронить его рано."""
    made = (await phone.pay()).json()
    async with app.state.sessions.begin() as session:
        (await session.get_one(Payment, 1)).status = "creating"
    gate.refuse["/v1/payments"] = code
    app.state.payments._place(await app.state.payments.find(KEY))
    await quiet(phone)
    await move(app, checked_at=10)
    assert (await phone.look())["status"] == "waiting"
    assert list(gate.payments) == [made["receiptNo"]]


async def test_bank_refused_then_a_new_attempt_works(connected, phone, gate):
    gate.refuse["/v1/payments"] = "5002"
    assert (await phone.pay()).json()["status"] == "failed"
    gate.refuse.clear()
    assert (await phone.pay()).json()["status"] == "failed"  # тот же ключ – та же попытка
    assert (await phone.pay(KEY + "2")).json()["status"] == "waiting"


async def test_lost_answer_does_not_make_a_second_payment(app, connected, phone, gate):
    gate.broken.add("/v1/payments")
    assert (await phone.pay()).json()["status"] == "creating"
    gate.broken.clear()
    await move(app, checked_at=10)
    assert (await phone.look())["status"] == "waiting"
    assert len(gate.payments) == 1


async def test_request_that_never_arrived_is_repeated_with_the_same_number(app, connected, phone, gate):
    gate.broken.add("/v1/payments")
    made = (await phone.pay()).json()
    gate.broken.clear()
    gate.payments.clear()
    await move(app, checked_at=10)
    await phone.look()
    await quiet(phone)
    assert (await phone.look())["status"] == "waiting"
    assert list(gate.payments) == [made["receiptNo"]]


async def test_lost_event_is_found_by_asking(app, connected, phone, gate):
    made = (await phone.pay()).json()
    gate.event(made["receiptNo"], "COMMITTED")  # уведомление не дошло
    assert (await phone.look())["status"] == "waiting"  # спрашиваем не чаще раза в 3 секунды
    await move(app, checked_at=10)
    assert (await phone.look())["status"] == "paid"


async def test_many_phones_ask_the_gateway_once(app, connected, phone, gate):
    await phone.pay()
    await move(app, checked_at=10)
    await asyncio.gather(*(phone.look() for _ in range(8)))
    assert sum(path.endswith("/query") for path, _ in gate.asked) == 1


async def test_forged_events_change_nothing(connected, phone, gate):
    made = (await phone.pay()).json()
    body, headers = gate.event(made["receiptNo"], "COMMITTED")
    for bad in ({}, headers | {"ElTolom-Signature": "0" * 128}, headers | {"ElTolom-Nonce": "x"}):
        assert (await phone.post(EVENTS, content=body, headers=bad)).status_code == 401
    assert (await phone.post(EVENTS, content=body.replace(b"205", b"999"), headers=headers)).status_code == 401
    assert (await phone.post("/api/eltolom/events/ose", content=body, headers=headers)).status_code == 401
    assert (await phone.look())["status"] == "waiting"


async def test_events_in_any_order_and_twice(connected, phone, gate):
    made = (await phone.pay()).json()
    paid, paid_headers = gate.event(made["receiptNo"], "COMMITTED")
    late = gate.signed({"event": "payment.expired", "data": gate.payments[made["receiptNo"]] | {"status": "EXPIRED"}})
    for body, headers in ((paid, paid_headers), (paid, paid_headers), late):
        assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    assert (await phone.look())["status"] == "paid"


@pytest.mark.parametrize(("status", "change", "shown"), [
    ("ATTENTION", {"reason": "amount_mismatch"}, "check"),
    ("COMMITTED", {"amount": "1.00"}, "check"),
    ("COMMITTED", {"testing_mode": False}, "check"),
    ("EXPIRED", {}, "expired"),
])
async def test_only_exact_payment_gives_a_receipt(connected, phone, gate, status, change, shown):
    made = (await phone.pay()).json()
    body, headers = gate.event(made["receiptNo"], status, **change)
    await phone.post(EVENTS, content=body, headers=headers)
    assert (await phone.look())["status"] == shown


async def test_paid_after_expiry_is_not_lost(connected, phone, gate):
    made = (await phone.pay()).json()
    for status in ("EXPIRED", "ATTENTION"):
        body, headers = gate.event(made["receiptNo"], status)
        await phone.post(EVENTS, content=body, headers=headers)
    assert (await phone.look())["status"] == "check"


async def test_one_service_cannot_mark_payments_of_another(app, connected, phone, gate):
    made = (await phone.pay()).json()
    async with Person(app) as other:
        await other.sign_in("a@oshelectro.kg")
        await other.get("/connect/return", params=gate.agree(await other.press("ose")))
    paid = gate.payments[made["receiptNo"]] | {"status": "COMMITTED"}
    body, headers = gate.signed({"event": "payment.committed", "data": paid}, "ose")
    assert (await phone.post("/api/eltolom/events/ose", content=body, headers=headers)).status_code == 200
    assert (await phone.look())["status"] == "waiting"


async def test_unknown_payment_event_is_accepted(connected, phone, gate):
    made = (await phone.pay()).json()
    body, headers = gate.signed({"event": "payment.committed", "data": gate.payments[made["receiptNo"]] | {
        "order_id": "NOT-OURS", "status": "COMMITTED"}})
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200


async def test_nobody_waits_forever(app, connected, phone, gate):
    await phone.pay()
    gate.programs.clear()  # службу отключили, спросить не у кого
    async with app.state.sessions.begin() as session:
        payment = await session.get_one(Payment, 1)
        payment.expires_at = payment.created_at - timedelta(hours=2)
    assert (await phone.look())["status"] == "expired"
    async with app.state.sessions.begin() as session:
        payment = await session.get_one(Payment, 1)
        payment.status, payment.created_at = "creating", payment.created_at - timedelta(minutes=11)
    assert (await phone.look())["status"] == "failed"


async def test_no_new_qr_for_someone_who_left(app, connected, phone, gate):
    """Запрос не дошёл до шлюза, а человек давно видит «не вышло»."""
    await phone.pay()
    gate.payments.clear()
    async with app.state.sessions.begin() as session:
        payment = await session.get_one(Payment, 1)
        payment.status = "creating"
        payment.created_at = payment.checked_at = payment.created_at - timedelta(minutes=11)
    for _ in range(2):
        assert (await phone.look())["status"] == "failed"
        await quiet(phone)
    assert gate.payments == {}


async def test_bank_buttons_of_a_real_payment(app, connected, phone, gate, monkeypatch):
    answer = gate._answer

    def with_links(path, data, request, body):
        got = answer(path, data, request, body)
        return got | {"app_links": {"mbank": "https://mbank.test/0002"}} if path == "/v1/payments" else got

    monkeypatch.setattr(gate, "_answer", with_links)
    assert (await phone.pay()).json()["banks"] == [{"id": "mbank", "title": "MBank", "url": "https://mbank.test/0002"}]


async def test_slow_bank_does_not_hold_the_phone(connected, phone, gate, monkeypatch):
    monkeypatch.setattr(payments, "ANSWER_IN", 0.05)
    release = asyncio.Event()
    ask = connected._transport.app.state.gateway.ask

    async def slow(path, data, keys=None):
        if path == "/v1/payments":
            await release.wait()
        return await ask(path, data, keys)

    monkeypatch.setattr(connected._transport.app.state.gateway, "ask", slow)
    assert (await phone.pay()).json()["status"] == "creating"
    assert (await phone.look())["status"] == "creating"
    release.set()
    await quiet(phone)
    assert (await phone.look())["status"] == "waiting"


@pytest.mark.parametrize("change", [
    {"amount": "0"}, {"amount": "-5"}, {"amount": "1.234"}, {"amount": "1000000"}, {"amount": "NaN"}, {"amount": "x"},
    {"account": ""}, {"account": "   "}, {"account": 7}, {"account": "1" * 41}, {"account": "31\u202e00562"},
    {"providerId": "нет"},
])
async def test_wrong_fields(connected, phone, gate, change):
    answer = await phone.pay(**change)
    assert answer.status_code in (400, 404) and answer.json()["message"]
    assert gate.payments == {}


async def test_key_must_be_hard_to_guess(connected, phone):
    for key in ("", "short", "x" * 101, "payments.pay-0123456789 abcdef"):
        assert (await phone.pay(key)).status_code == 400


async def test_too_many_attempts(app, connected, phone):
    app.state.pay_limit = Limiter(3, 600)
    codes = [(await phone.pay(f"{KEY}{n}")).status_code for n in (1, 1, 1, 2, 3, 4)]
    assert codes == [200, 200, 200, 200, 200, 429]  # повтор той же попытки не считается
    assert (await phone.pay(f"{KEY}1")).status_code == 200


async def connect(person, gate, shop):
    gate.shop = shop
    back = await person.get("/connect/return", params=gate.agree(await person.press()))
    assert back.headers["location"].endswith("=ok")


async def test_old_qr_is_counted_after_connecting_another_shop(app, connected, phone, gate):
    by_event = (await phone.pay()).json()
    by_asking = (await phone.pay(KEY + "2", account="31-01187", amount="150.00")).json()
    await connect(connected, gate, "p-2")
    body, headers = gate.event(by_event["receiptNo"], "COMMITTED")
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    assert (await phone.look())["status"] == "paid"
    gate.event(by_asking["receiptNo"], "COMMITTED")
    async with app.state.sessions.begin() as session:
        (await session.get_one(Payment, 2)).checked_at -= timedelta(seconds=10)
    assert (await phone.look(KEY + "2"))["status"] == "paid"
    await bills.put(app.state.sessions, "ovk", "31-00001", 100_00)
    new = (await phone.pay(KEY + "3", account="31-00001", amount="100.00")).json()
    assert gate.owner[new["receiptNo"]] == "p-2"
    assert (await connected.get("/api/cabinet/eltolom?org=ovk")).json()["status"] == "on"


@pytest.mark.parametrize("status", ["waiting", "expired", "failed"])
async def test_paid_long_ago_while_switched_off(app, connected, phone, gate, status):
    made = (await phone.pay()).json()
    gate.event(made["receiptNo"], "COMMITTED")
    async with app.state.sessions.begin() as session:
        payment = await session.get_one(Payment, 1)
        payment.status, payment.created_at, payment.expires_at = (
            status, payment.created_at - timedelta(days=3), payment.expires_at - timedelta(days=3))
    await connect(connected, gate, "p-1")
    await quiet(phone)
    assert (await phone.look())["status"] == "paid"


async def test_paid_twice_is_visible_to_the_service(connected, phone, gate):
    made = (await phone.pay()).json()
    for reason in (None, "double_payment", None):
        body, headers = gate.event(made["receiptNo"], "COMMITTED", reason=reason)
        await phone.post(EVENTS, content=body, headers=headers)
    row = (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]
    assert (row["status"], row["reason"]) == ("paid", "double_payment")


async def cabinet_row(app, connected) -> tuple[str, str | None]:
    await move(app, checked_at=61)
    row = (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]
    return row["status"], row["reason"]


@pytest.mark.parametrize(("decided", "status"), [("accepted", "paid"), ("refunded", "refunded")])
@pytest.mark.parametrize("asks", ["phone", "cabinet", "restart"])
async def test_service_settled_the_payment_in_eltolom(app, connected, phone, gate, decided, status, asks):
    """Уведомление о решении службы потерялось: узнаём, спросив."""
    number = (await phone.pay()).json()["receiptNo"]
    body, headers = gate.event(number, "ATTENTION", "payment.attention", reason="paid_after_expiry")
    await phone.post(EVENTS, content=body, headers=headers)
    assert await cabinet_row(app, connected) == ("check", "paid_after_expiry")
    gate.payments[number]["resolution"] = decided
    assert (await phone.look())["status"] == "check"  # только что спрашивали
    await move(app, checked_at=61)
    if asks == "phone":
        assert (await phone.look())["status"] == status
    elif asks == "cabinet":
        assert (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]["status"] == status
    else:
        app.state.payments.recheck()
        await quiet(phone)
    assert (await phone.look())["status"] == status
    assert await cabinet_row(app, connected) == (status, None)


async def test_second_payment_of_a_disputed_qr(app, connected, phone, gate):
    """У платежа на проверке шлюз причину не меняет: о второй оплате сказано только в `attention`."""
    number = (await phone.pay()).json()["receiptNo"]
    first = gate.event(number, "ATTENTION", "payment.attention", reason="amount_mismatch")
    twice = gate.signed({
        "event": "payment.attention", "event_id": "2", "data": gate.payments[number],
        "attention": {"reason": "double_payment", "amount": "205.00", "bank_ref": "x"},
    })
    for body, headers in (first, twice, first):
        assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    assert await cabinet_row(app, connected) == ("check", "double_payment")
    gate.payments[number]["resolution"] = "refunded"
    assert await cabinet_row(app, connected) == ("refunded", None)
    gate.payments[number]["resolution"] = None  # отметили по ошибке и сняли
    assert await cabinet_row(app, connected) == ("check", "amount_mismatch")
    gate.payments[number]["resolution"] = "refunded"
    assert await cabinet_row(app, connected) == ("refunded", None)
    # Деньги пришли ещё раз уже после возврата: шлюз снял отметку службы.
    gate.payments[number]["resolution"] = None
    body, headers = twice
    await phone.post(EVENTS, content=body, headers=headers)
    assert await cabinet_row(app, connected) == ("check", "double_payment")


async def test_settled_double_payment_is_not_shown_forever(app, connected, phone, gate):
    number = (await phone.pay()).json()["receiptNo"]
    body, headers = gate.event(number, "COMMITTED", reason="double_payment")
    await phone.post(EVENTS, content=body, headers=headers)
    assert await cabinet_row(app, connected) == ("paid", "double_payment")
    gate.payments[number]["resolution"] = "refunded"  # вернули лишнее, сам счёт оплачен
    assert await cabinet_row(app, connected) == ("paid", None)


async def test_late_money_is_found_even_without_the_event(app, connected, phone, gate):
    number = (await phone.pay()).json()["receiptNo"]
    body, headers = gate.event(number, "EXPIRED", "payment.expired")
    await phone.post(EVENTS, content=body, headers=headers)
    gate.payments[number] |= {"status": "ATTENTION", "reason": "paid_after_expiry"}
    asked = len(gate.asked)
    assert (await phone.look())["status"] == "expired" and len(gate.asked) == asked  # не чаще раза в минуту
    await move(app, checked_at=61)
    assert (await phone.look())["status"] == "check"


async def test_payment_at_the_moment_of_reconnecting(app, connected, phone, gate, monkeypatch):
    """Шлюз уже сменил ключ, а платёж ушёл со старым."""
    ask = app.state.gateway.ask
    done = False

    async def reconnect_meanwhile(path, data, keys=None):
        nonlocal done
        if path == "/v1/payments" and not done:
            done = True
            await connect(connected, gate, "p-1")
        return await ask(path, data, keys)

    monkeypatch.setattr(app.state.gateway, "ask", reconnect_meanwhile)
    assert (await phone.pay()).json()["status"] == "waiting"


async def test_silent_gateway_does_not_hold_the_phone(app, connected, phone, gate, monkeypatch):
    await phone.pay()
    await move(app, checked_at=10)
    ask, answer = app.state.gateway.ask, asyncio.Event()

    async def slow(path, data, keys=None):
        await answer.wait()
        return await ask(path, data, keys)

    monkeypatch.setattr(app.state.gateway, "ask", slow)
    monkeypatch.setattr(payments, "LOOK_IN", 0.05)
    async with asyncio.timeout(3):
        assert (await phone.look())["status"] == "waiting"
    gate.event(next(iter(gate.payments)), "COMMITTED")
    answer.set()
    await quiet(phone)
    assert (await phone.look())["status"] == "paid"


async def test_bank_names_do_not_hold_the_qr(app, connected, phone, gate, monkeypatch):
    ask = app.state.gateway.ask

    async def no_names(path, data, keys=None):
        if path == "/v1/payment-app":
            await asyncio.sleep(60)
        got = await ask(path, data, keys)
        return got | {"app_links": {"mbank": "https://mbank.test/1"}} if path == "/v1/payments" else got

    monkeypatch.setattr(app.state.gateway, "ask", no_names)
    monkeypatch.setattr(payments, "NAMES_IN", 0.05)
    made = (await phone.pay()).json()
    assert (made["status"], made["banks"][0]["title"]) == ("waiting", "mbank")


async def test_payments_of_other_services_are_not_shown(app, connected, phone):
    await phone.pay()
    async with Person(app) as other:
        await other.sign_in("a@oshelectro.kg")
        assert (await other.get("/api/cabinet/payments?org=ose")).json() == {"items": []}


async def test_every_api_error_looks_the_same(phone):
    answers = [
        await phone.get("/api/nothing"), await phone.get("/api/payments"),
        await phone.post("/api/payments", content=b"{", headers={"Idempotency-Key": KEY}),
        await phone.post("/api/payments", json=[1], headers={"Idempotency-Key": KEY}),
    ]
    assert [a.status_code for a in answers] == [404, 405, 400, 400]
    assert all(a.json().keys() == {"field", "message"} and a.json()["field"] == "" for a in answers)


async def test_pages_and_health(app, phone):
    assert (await phone.get("/health")).json() == {"status": "ok"}
    answer = await phone.get("/api/pay/services")
    assert answer.headers["cache-control"] == "no-store" and answer.headers["x-frame-options"] == "DENY"
    assert json.loads(answer.text)["items"][0]["ready"] is False


async def test_both_sites_open_with_and_without_the_slash(gate, tmp_path):
    for name in ("app", "admin"):
        (tmp_path / "site" / name).mkdir(parents=True)
        (tmp_path / "site" / name / "index.html").write_text(name)
    settings = get_settings()
    settings.site, settings.data = tmp_path / "site", tmp_path
    try:
        async with Person(create_app(httpx.MockTransport(gate))) as person:
            assert (await person.get("/")).text == "app"
            assert (await person.get("/admin")).headers["location"] == "/admin/"
            answer = await person.get("/admin/")
            assert (answer.text, answer.headers["cache-control"]) == ("admin", "no-cache")
    finally:
        settings.site = None


async def disputed(phone, gate, key: str = "payments.pay-0123456789abcdef", **change) -> str:
    number = (await phone.pay(key, **change)).json()["receiptNo"]
    body, headers = gate.event(number, "ATTENTION", "payment.attention", reason="amount_mismatch")
    await phone.post(EVENTS, content=body, headers=headers)
    return number


async def test_wrong_mark_can_be_corrected(app, connected, phone, gate):
    """Служба отметила «принял» по ошибке, сняла отметку и вернула деньги."""
    number = await disputed(phone, gate)
    for mark, seen in (
        ("accepted", ("paid", None)), (None, ("check", "amount_mismatch")), ("refunded", ("refunded", None)),
        ("accepted", ("paid", None)), ("refunded", ("refunded", None)),
    ):
        gate.payments[number]["resolution"] = mark
        assert await cabinet_row(app, connected) == seen, mark


async def test_wrong_mark_on_a_double_payment(app, connected, phone, gate):
    number = (await phone.pay()).json()["receiptNo"]
    body, headers = gate.event(number, "COMMITTED", reason="double_payment")
    await phone.post(EVENTS, content=body, headers=headers)
    for mark, reason in (("refunded", None), (None, "double_payment"), ("refunded", None)):
        gate.payments[number]["resolution"] = mark
        assert await cabinet_row(app, connected) == ("paid", reason)


@pytest.mark.parametrize("mark", ["accepted", "refunded"])
async def test_repeated_event_does_not_undo_the_decision(app, connected, phone, gate, mark):
    number = (await phone.pay()).json()["receiptNo"]
    old = gate.event(number, "ATTENTION", "payment.attention", reason="paid_after_expiry")
    gate.payments[number]["resolution"] = mark
    app.state.payments.recheck()
    await quiet(phone)
    seen = (await phone.look())["status"]
    assert seen == {"accepted": "paid", "refunded": "refunded"}[mark]
    body, headers = old
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    assert (await phone.look())["status"] == seen


async def test_new_money_after_the_decision_waits_for_the_gateway(app, connected, phone, gate):
    """Шлюз молчит: не знаем, старое уведомление или новое. Отвечаем отказом, и он пришлёт ещё раз."""
    number = await disputed(phone, gate)
    gate.payments[number]["resolution"] = "accepted"
    assert await cabinet_row(app, connected) == ("paid", None)
    gate.payments[number]["resolution"] = None
    body, headers = gate.signed({
        "event": "payment.attention", "event_id": "2", "data": gate.payments[number],
        "attention": {"reason": "double_payment", "amount": "205.00", "bank_ref": "x"},
    })
    gate.refuse["/v1/payments/query"] = "5001"
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 503
    gate.refuse.clear()
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    assert await cabinet_row(app, connected) == ("check", "double_payment")


async def test_late_answer_does_not_hide_the_second_payment(app, connected, phone, gate, monkeypatch):
    number = await disputed(phone, gate)
    gate.payments[number]["resolution"] = "accepted"
    ask, slow, asked = app.state.gateway.ask, asyncio.Event(), asyncio.Event()

    async def late(path, data, keys=None):
        answer = await ask(path, data, keys)
        if path == "/v1/payments/query" and not asked.is_set():
            answer = dict(answer)
            asked.set()
            await slow.wait()
        return answer

    monkeypatch.setattr(app.state.gateway, "ask", late)
    app.state.payments.recheck()
    await asked.wait()
    gate.payments[number]["resolution"] = None  # тем временем тот же QR оплатили ещё раз
    body, headers = gate.signed({
        "event": "payment.attention", "event_id": "2", "data": gate.payments[number],
        "attention": {"reason": "double_payment", "amount": "205.00", "bank_ref": "x"},
    })
    assert (await phone.post(EVENTS, content=body, headers=headers)).status_code == 200
    slow.set()
    await quiet(phone)
    assert await cabinet_row(app, connected) == ("check", "double_payment")


async def test_open_cabinets_ask_once_a_minute(app, connected, phone, gate):
    for i in range(5):
        await bills.put(app.state.sessions, "ovk", f"31-0000{i}", 205_00)
        await disputed(phone, gate, f"payments.pay-0123456789abcde{i}", account=f"31-0000{i}")
        await move(app, i + 1, checked_at=61)
    asked = len(gate.asked)
    await asyncio.gather(*(connected.get("/api/cabinet/payments?org=ovk") for _ in range(8)))
    await quiet(phone)
    assert len(gate.asked) == asked + 5


@pytest.mark.parametrize(("mark", "ago"), [("refunded", {"decided_at": 4 * 86400}), (None, {"created_at": 31 * 86400})])
async def test_old_disputes_are_left_alone(app, connected, phone, gate, mark, ago):
    number = await disputed(phone, gate)
    gate.payments[number]["resolution"] = mark
    seen = await cabinet_row(app, connected)
    await move(app, **ago)
    asked = len(gate.asked)
    assert await cabinet_row(app, connected) == seen and len(gate.asked) == asked


@pytest.mark.parametrize(("mark", "status"), [("accepted", "paid"), ("refunded", "refunded")])
async def test_old_dispute_can_still_be_settled(app, connected, phone, gate, mark, status):
    number = await disputed(phone, gate)
    await move(app, created_at=31 * 86400, checked_at=86400)
    gate.payments[number]["resolution"] = mark
    assert await cabinet_row(app, connected) == (status, None)


@pytest.mark.parametrize(("first", "then", "seen"), [
    ("accepted", "refunded", ("refunded", None)), ("accepted", None, ("check", "amount_mismatch")),
    ("refunded", "accepted", ("paid", None)), ("refunded", None, ("check", "amount_mismatch")),
])
async def test_mark_corrected_while_nobody_looked(app, connected, phone, gate, first, then, seen):
    """Службу поправили в тот же день, а наш кабинет открыли через четыре дня."""
    number = await disputed(phone, gate)
    gate.payments[number]["resolution"] = first
    await cabinet_row(app, connected)
    gate.payments[number]["resolution"] = then
    await move(app, created_at=4 * 86400, checked_at=4 * 86400, decided_at=4 * 86400)
    assert await cabinet_row(app, connected) == seen
