"""Одно начисление – один платёж, сумма – из начисления, а возврат видят и житель, и служба."""

from __future__ import annotations

import asyncio
from datetime import timedelta

import httpx
import pytest
from sqlalchemy import select, update

from app import bills
from app.config import get_settings
from app.db import Bill, Link, Payment
from app.payments import DEMO_PAID_FOR
from app.web import create_app
from tests.conftest import quiet
from tests.test_payments import EVENTS, KEY, move

WIFE = "payments.pay-fedcba9876543210"


async def tell(phone, gate, number: str, status: str, name: str = "payment.committed", **change) -> httpx.Response:
    body, headers = gate.event(number, status, name, **change)
    return await phone.post(EVENTS, content=body, headers=headers)


def created(gate) -> int:
    return sum(path == "/v1/payments" for path, _ in gate.asked)


# ── одно начисление нельзя оплатить дважды ────────────────────────────


async def test_two_phones_share_one_payment(connected, phone, gate):
    husband, wife = await asyncio.gather(phone.pay(), phone.pay(WIFE))
    assert (husband.json()["id"], wife.json()["id"]) == (KEY, WIFE)  # чужого ключа телефон не узнаёт
    assert husband.json() | {"id": ""} == wife.json() | {"id": ""}
    assert created(gate) == 1
    await tell(phone, gate, husband.json()["receiptNo"], "COMMITTED")
    assert [(await phone.look(key))["status"] for key in (KEY, WIFE)] == ["paid", "paid"]
    assert len((await connected.get("/api/cabinet/payments?org=ovk")).json()["items"]) == 1


@pytest.mark.parametrize(("status", "change", "seen"), [
    ("COMMITTED", {}, "paid"), ("ATTENTION", {"reason": "amount_mismatch"}, "check"),
])
async def test_money_is_already_here(connected, phone, gate, status, change, seen):
    """Оплаченное и спорное второй раз не оплачиваем: телефон сразу видит, чем кончилось."""
    made = (await phone.pay()).json()
    await tell(phone, gate, made["receiptNo"], status, **change)
    for _ in range(2):  # повтор с тем же ключом – тот же ответ
        again = (await phone.pay(WIFE)).json()
        assert (again["status"], again["receiptNo"]) == (seen, made["receiptNo"])
    assert created(gate) == 1


async def test_same_account_typed_another_way(connected, phone, gate):
    made = (await phone.pay()).json()
    typed = (await phone.pay(WIFE, account=" 31 00562 ", period="")).json()
    assert (typed["receiptNo"], typed["account"]) == (made["receiptNo"], "31-00562")
    assert (await phone.pay(WIFE, account="3100562")).json()["receiptNo"] == made["receiptNo"]


async def test_closed_attempt_lets_the_other_phone_pay(connected, phone, gate):
    first = (await phone.pay()).json()
    await tell(phone, gate, first["receiptNo"], "EXPIRED", "payment.expired")
    second = (await phone.pay(WIFE)).json()
    assert second["status"] == "waiting" and second["receiptNo"] != first["receiptNo"]


async def test_late_money_is_found_before_a_new_attempt(app, connected, phone, gate):
    """Срок вышел, деньги пришли с опозданием, а уведомление потерялось."""
    first = (await phone.pay()).json()
    await tell(phone, gate, first["receiptNo"], "EXPIRED", "payment.expired")
    gate.payments[first["receiptNo"]] |= {"status": "ATTENTION", "reason": "paid_after_expiry"}
    await move(app, checked_at=61)
    assert (await phone.pay(WIFE)).json()["status"] == "check"
    assert created(gate) == 1


@pytest.mark.parametrize("how", ["late money", "mark removed"])
async def test_money_by_the_old_qr_hides_the_new_one(connected, phone, gate, how):
    """Жена уже смотрит на новый QR, а деньги мужа всё-таки пришли: её QR больше не показываем."""
    old = (await phone.pay()).json()["receiptNo"]
    if how == "late money":
        first, second, seen = ("EXPIRED", "payment.expired", {}), ("ATTENTION", "payment.attention", {
            "reason": "paid_after_expiry"}), "check"
    else:
        await tell(phone, gate, old, "COMMITTED")
        first, second, seen = ("COMMITTED", "payment.resolved", {"resolution": "refunded"}), (
            "COMMITTED", "payment.resolved", {"resolution": None}), "paid"
    await tell(phone, gate, old, first[0], first[1], **first[2])
    new = (await phone.pay(WIFE)).json()
    assert new["status"] == "waiting" and new["receiptNo"] != old
    await tell(phone, gate, old, second[0], second[1], **second[2])
    for answer in (await phone.look(WIFE), (await phone.pay(WIFE)).json(), await phone.look(WIFE)):
        assert (answer["status"], answer["receiptNo"], answer["id"]) == (seen, old, WIFE)
    await tell(phone, gate, new["receiptNo"], "COMMITTED")  # успела заплатить и по своему: деньги не теряются
    assert (await phone.look(WIFE))["receiptNo"] == new["receiptNo"]


async def test_qr_of_a_disconnected_shop_is_not_shared(app, connected, phone, gate):
    old = (await phone.pay()).json()["receiptNo"]
    async with app.state.sessions.begin() as session:
        await session.execute(update(Link).values(works=False))
    gate.shop = "p-2"
    await connected.get("/connect/return", params=gate.agree(await connected.press("ovk")))
    assert (await phone.pay(WIFE)).json()["receiptNo"] != old


async def test_test_money_does_not_close_a_real_debt(app, connected, phone, gate):
    made = (await phone.pay()).json()
    await tell(phone, gate, made["receiptNo"], "COMMITTED")
    async with app.state.sessions.begin() as session:
        (await session.get_one(Payment, 1)).test = False  # платёж другого режима
    assert (await phone.pay(WIFE)).json()["status"] == "waiting"


async def test_demo_bills_open_again_for_the_next_guest(app, connected, phone, gate):
    made = (await phone.pay()).json()
    await tell(phone, gate, made["receiptNo"], "COMMITTED")
    assert (await phone.pay(WIFE)).json()["status"] == "paid"
    await move(app, paid_at=DEMO_PAID_FOR.total_seconds() + 1)
    assert (await phone.pay(WIFE + "2")).json()["status"] == "waiting"
    assert (await phone.look())["status"] == "paid"


# ── сумму называет сервер ─────────────────────────────────────────────


async def test_amount_comes_from_the_accrual(connected, phone, gate):
    for wrong in ("1.00", "204.99", "300.00"):
        answer = await phone.pay(amount=wrong)
        assert answer.status_code == 409
        assert answer.json() == {"field": "amount", "message": "К оплате 205.00 сом", "value": 205.0}
    assert gate.payments == {}
    assert (await phone.pay()).json()["amount"] == 205.0  # отказ ключ не занимает


@pytest.mark.parametrize("change", [{"account": "31-99999"}, {"providerId": "p-power"}])
async def test_no_accrual_no_payment(app, connected, phone, gate, change):
    gate.shop = "p-2"
    await connected.sign_in("a@eltolom.example")
    await connected.get("/connect/return", params=gate.agree(await connected.press("ose")))
    answer = await phone.pay(**change)
    assert (answer.status_code, answer.json()["field"]) == (409, "account")
    assert gate.payments == {}


async def test_accrual_changed_after_the_payment(app, connected, phone, gate):
    """Служба пересчитала начисление: доплатить нужно только разницу."""
    put = app.state.sessions
    await bills.put(put, "ovk", "31-00001", 100_00, "ноябрь 2026")
    pay = {"account": "31-00001", "period": "ноябрь 2026"}
    made = (await phone.pay(amount="100", **pay)).json()
    await tell(phone, gate, made["receiptNo"], "COMMITTED")
    await bills.put(put, "ovk", "31-00001", 130_00, "ноябрь 2026")
    assert (await phone.pay(WIFE, amount="130", **pay)).json()["value"] == 30.0
    rest = (await phone.pay(WIFE, amount="30", **pay)).json()
    assert (rest["status"], rest["amount"]) == ("waiting", 30.0)
    await tell(phone, gate, rest["receiptNo"], "COMMITTED")
    await bills.put(put, "ovk", "31-00001", 90_00, "ноябрь 2026")
    assert (await phone.pay(WIFE + "3", amount="90", **pay)).json()["status"] == "paid"


async def test_old_qr_is_not_given_for_a_new_amount(app, connected, phone, gate):
    """Муж открыл QR, служба поменяла начисление, жена платит новую сумму: чужой QR на прежнюю ей не дают."""
    put, pay = app.state.sessions, {"account": "31-00001", "period": "ноябрь 2026"}
    await bills.put(put, "ovk", "31-00001", 25000_00, "ноябрь 2026")
    old = (await phone.pay(amount="25000", **pay)).json()
    await bills.put(put, "ovk", "31-00001", 205_00, "ноябрь 2026")
    refused = await phone.pay(WIFE, **pay)
    assert (refused.status_code, refused.json()["field"]) == (409, "started")
    assert len(gate.payments) == 1 and (await phone.look())["status"] == "waiting"
    gate.payments[old["receiptNo"]]["status"] = "EXPIRED"
    await move(app, checked_at=60)
    assert (await phone.pay(WIFE, **pay)).json()["amount"] == 205.0


async def test_monthly_and_common_accruals_do_not_mix(app, connected, phone):
    put = app.state.sessions
    await bills.put(put, "ovk", "31-00562", 230_00, "ноябрь 2026")  # настоящее вместо демонстрационного
    await bills.seed_demo(put, on=True)
    assert [b.period for b in await bills.find(put, "ovk", "31-00562", "")] == ["ноябрь 2026"]
    with pytest.raises(ValueError, match="дважды"):
        await bills.put(put, "ovk", "31-00562", 230_00)
    typed = (await phone.pay(amount="230", period="")).json()
    assert (typed["status"], typed["period"]) == ("waiting", "ноябрь 2026")


async def test_every_month_is_its_own_accrual(app, connected, phone, gate):
    for month, tyiyn in (("октябрь 2026", 100_00), ("ноябрь 2026", 120_00)):
        await bills.put(app.state.sessions, "ovk", "31-00001", tyiyn, month)
    november = (await phone.pay(account="31-00001", period="ноябрь 2026", amount="120")).json()
    assert november["status"] == "waiting"
    assert "ноябрь 2026" in gate.asked[-1][1]["description"]
    assert (await phone.pay(WIFE, account="31-00001", period="март 2026", amount="120")).json()["field"] == "account"
    # Номер набрали руками, месяц неизвестен: сначала платят за старый.
    typed = (await phone.pay(WIFE, account="31-00001", period="", amount="100")).json()
    assert typed["receiptNo"] != november["receiptNo"] and "октябрь 2026" in gate.asked[-1][1]["description"]


async def test_demo_accruals_leave_with_the_demo_login(gate, tmp_path, monkeypatch):
    settings = get_settings()
    settings.data = tmp_path

    async def known() -> list[str]:
        app = create_app(httpx.MockTransport(gate))
        async with app.router.lifespan_context(app), app.state.sessions() as session:
            return list(await session.scalars(select(Bill.account).order_by(Bill.id)))

    assert len(await known()) == len(bills.DEMO)
    monkeypatch.setattr(settings, "demo_code", "")
    assert await known() == []
    app = create_app(httpx.MockTransport(gate))
    async with app.router.lifespan_context(app):
        await bills.put(app.state.sessions, "ovk", "31-00001", 100_00)
        [bill] = await bills.find(app.state.sessions, "ovk", "31-00001", "")
    assert bill.id > len(bills.DEMO)  # номер не повторяется: прежние тестовые оплаты сюда не попадут


# ── возврат ───────────────────────────────────────────────────────────


async def paid(phone, gate) -> str:
    number = (await phone.pay()).json()["receiptNo"]
    await tell(phone, gate, number, "COMMITTED")
    return number


async def test_refund_is_seen_by_everyone_and_the_bill_is_open_again(connected, phone, gate):
    number = await paid(phone, gate)
    assert (await phone.pay(WIFE)).json()["status"] == "paid"
    assert (await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution="refunded")).status_code == 200
    assert [(await phone.look(key))["status"] for key in (KEY, WIFE)] == ["refunded", "refunded"]
    row = (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]
    assert (row["receiptNo"], row["status"], row["reason"]) == (number, "refunded", None)
    again = (await phone.pay(KEY + "2")).json()
    assert again["status"] == "waiting" and again["receiptNo"] != number


async def test_refund_mark_removed(connected, phone, gate):
    number = await paid(phone, gate)
    for mark, seen in (("refunded", "refunded"), (None, "paid"), ("refunded", "refunded")):
        await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution=mark)
        assert (await phone.look())["status"] == seen


async def test_old_mark_that_came_late_changes_nothing(connected, phone, gate):
    """Отметку поставили и сняли, а первое уведомление дошло последним. И повтор об оплате – после возврата."""
    number = await paid(phone, gate)
    committed = gate.signed({"event": "payment.committed", "event_id": "1", "data": dict(gate.payments[number])})
    refunded = gate.event(number, "COMMITTED", "payment.resolved", resolution="refunded")
    await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution=None)
    await phone.post(EVENTS, content=refunded[0], headers=refunded[1])
    assert (await phone.look())["status"] == "paid"
    await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution="refunded")
    await phone.post(EVENTS, content=committed[0], headers=committed[1])
    assert (await phone.look())["status"] == "refunded"


async def test_mark_that_came_while_the_payment_was_being_written(app, connected, phone, gate):
    """Повтор уведомления об оплате прочитал платёж до отметки, а записывает после неё."""
    number = (await phone.pay()).json()["receiptNo"]
    payments = app.state.payments
    before = await payments.find(KEY)
    gate.payments[number] |= {"status": "COMMITTED", "committed_at": "2026-12-25T15:02:11Z"}
    committed = dict(gate.payments[number])
    await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution="refunded")
    assert await payments.heard(before, "payment.committed", committed, None)
    assert (await phone.look())["status"] == "refunded"


async def test_paid_again_after_a_refund(connected, phone, gate):
    number = await paid(phone, gate)
    await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution="refunded")
    again = {"reason": "paid_after_refund"}
    await tell(phone, gate, number, "ATTENTION", "payment.attention", resolution=None, **again)
    assert (await phone.look())["status"] == "check"
    for mark, seen in (("accepted", "paid"), ("refunded", "refunded")):
        await tell(phone, gate, number, "ATTENTION", "payment.resolved", resolution=mark, **again)
        assert (await phone.look())["status"] == seen


async def test_extra_money_returned_keeps_the_bill_paid(connected, phone, gate):
    number = await paid(phone, gate)
    await tell(phone, gate, number, "COMMITTED", "payment.attention", reason="double_payment")
    await tell(phone, gate, number, "COMMITTED", "payment.resolved", resolution="refunded")
    row = (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]
    assert (row["status"], row["reason"]) == ("paid", None)


async def test_silent_gateway_sends_the_mark_again(connected, phone, gate):
    number = await paid(phone, gate)
    gate.refuse["/v1/payments/query"] = "5001"
    mark = {"name": "payment.resolved", "resolution": "refunded"}
    assert (await tell(phone, gate, number, "COMMITTED", **mark)).status_code == 503
    gate.refuse.clear()
    assert (await tell(phone, gate, number, "COMMITTED", **mark)).status_code == 200
    assert (await phone.look())["status"] == "refunded"


@pytest.mark.parametrize("asks", ["phone", "cabinet", "restart"])
async def test_lost_refund_is_found_in_a_day(app, connected, phone, gate, asks):
    number = await paid(phone, gate)
    gate.payments[number]["resolution"] = "refunded"  # уведомление не дошло
    asked = len(gate.asked)
    assert (await phone.look())["status"] == "paid" and len(gate.asked) == asked
    await move(app, checked_at=timedelta(days=1).total_seconds() + 1)
    if asks == "phone":
        await phone.look()
    elif asks == "cabinet":
        await connected.get("/api/cabinet/payments?org=ovk")
    else:
        app.state.payments.recheck()
        await quiet(phone)
    row = (await connected.get("/api/cabinet/payments?org=ovk")).json()["items"][0]
    assert row["status"] == "refunded" == (await phone.look())["status"]
