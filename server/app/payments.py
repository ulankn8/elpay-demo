"""Платежи из приложения. Один платёж – одно начисление: на всех телефонах он общий."""

from __future__ import annotations

import asyncio
import logging
import secrets
from collections import Counter
from collections.abc import Coroutine
from datetime import datetime, timedelta
from decimal import Decimal
from typing import Any
from weakref import WeakValueDictionary

from sqlalchemy import ColumnElement, func, select, true, update
from sqlalchemy.exc import IntegrityError

from app import bills, links
from app.db import Bill, Link, Payment, Sessions, Share, now
from app.gateway import Gateway, GatewayError, NoAnswer
from app.services import BY_ORG, Service

log = logging.getLogger("app.payments")

LIFETIME = timedelta(minutes=30)
ANSWER_IN = 12.0  # сколько приложение ждёт QR в самом запросе, дальше спрашивает само
LOOK_IN = 4.0  # сколько ждём шлюз, когда приложение спрашивает о состоянии: оно ждёт ответа до 20 секунд
NAMES_IN = 3.0  # названия банков не стоят того, чтобы задерживать QR
ASK_EVERY = timedelta(seconds=3)
ASK_CLOSED_EVERY = timedelta(minutes=1)  # закрытый платёж меняет банк с опозданием или человек в кабинете ElTolom
CREATE_FOR = timedelta(minutes=10)  # за это время шлюз точно решит, создан платёж или нет
LATE_FOR = timedelta(hours=1)  # банк может сообщить об оплате с опозданием, шлюз ждёт до часа
RECHECK_FOR = timedelta(days=30)  # сколько дней спрашиваем о закрытых платежах
DECIDED_FOR = timedelta(days=3)  # отметку, поставленную по ошибке, служба за это время успеет исправить
ASK_PAID_EVERY = timedelta(days=1)  # о возврате шлюз сообщает сам, спрашиваем на случай потерянного уведомления
CLOSED_FOR = timedelta(days=1)  # сколько ждём поздних денег по закрытой попытке, прежде чем начать новую без вопроса
DEMO_PAID_FOR = timedelta(minutes=15)  # демо-счета общие для всех гостей: после тестовой оплаты открываем их снова

# Из какого состояния в какое можно: уведомления приходят повторно и не по порядку.
FROM = {
    "waiting": ("creating",),
    "expired": ("creating", "waiting"),
    "failed": ("creating", "waiting"),
    "check": ("creating", "waiting", "expired", "failed", "refunded"),
    "refunded": ("creating", "waiting", "expired", "failed", "check", "paid"),
    "paid": ("creating", "waiting", "expired", "failed", "check", "refunded"),
}
# Отметка службы в кабинете ElTolom: спорные деньги приняла или деньги вернула.
BY_SERVICE = {"accepted": "paid", "refunded": "refunded"}
BY_GATEWAY = {"CREATED": "waiting", "COMMITTED": "paid", "EXPIRED": "expired", "FAILED": "failed", "ATTENTION": "check"}

CREATE = "/v1/payments"
QUERY = "/v1/payments/query"


def unsettled() -> ColumnElement[bool]:
    """О чём ещё спрашивать шлюз, хотя деньги уже пришли: служба могла поставить отметку или снять её."""
    twice = (Payment.status == "paid") & (Payment.reason == "double_payment")
    # Старый спор служба тоже может закрыть, но о нём хватит одного вопроса в сутки.
    often = (Payment.created_at > now() - RECHECK_FOR) | (Payment.checked_at < now() - timedelta(days=1))
    # Срок считаем до последнего вопроса: если три дня никто не спрашивал, спросим ещё раз.
    decided = func.julianday(Payment.checked_at) - func.julianday(Payment.decided_at) < DECIDED_FOR.days
    paid = (Payment.status == "paid") & (Payment.created_at > now() - RECHECK_FOR)
    return (((Payment.status == "check") | twice) & often) | decided | (
        paid & (Payment.checked_at < now() - ASK_PAID_EVERY)
    )


class NotReady(Exception):
    """Служба ещё не может принимать оплату."""


class KeyTaken(Exception):
    """Тот же ключ, а платёж другой."""


class NothingToPay(Exception):
    """Начислений по этому счёту нет."""


class AnotherAmount(Exception):
    """К оплате другая сумма: её человек должен увидеть до оплаты."""

    def __init__(self, tyiyn: int) -> None:
        super().__init__(tyiyn)
        self.tyiyn = tyiyn


class OldAmount(Exception):
    """По этому начислению уже показан QR на прежнюю сумму. Пока он жив, второй нельзя: могут оплатить оба."""


class Payments:
    def __init__(self, sessions: Sessions, gateway: Gateway) -> None:
        self._sessions, self._gateway = sessions, gateway
        self._placing: dict[int, asyncio.Task[None]] = {}
        self._asking: dict[int, asyncio.Task[bool]] = {}
        self._rechecks: set[asyncio.Task[Any]] = set()
        self._bank_names: dict[str, str] = {}
        self._heard: Counter[int] = Counter()  # сколько уведомлений пришло о платеже
        self._locks: WeakValueDictionary[int, asyncio.Lock] = WeakValueDictionary()  # по одному на начисление

    async def close(self) -> None:
        # Недосозданные платежи не теряются: о них шлюз спросят при следующем обращении.
        tasks = [*self._placing.values(), *self._asking.values(), *self._rechecks]
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)

    async def find(self, key: str) -> Payment | None:
        async with self._sessions() as session:
            own = await session.scalar(select(Payment).where(Payment.key == key))
            if own and own.status in ("paid", "check"):
                return own  # заплатили и по своему QR: об этих деньгах важнее сказать
            shared = select(Share.payment_id).where(Share.key == key)
            return await session.scalar(select(Payment).where(Payment.id.in_(shared))) or own

    async def last(self, org: str, limit: int = 50) -> list[Payment]:
        """Последние платежи службы. О спорных сначала спрашиваем: их могли разобрать в кабинете ElTolom."""
        query = select(Payment).where(Payment.org == org).order_by(Payment.id.desc()).limit(limit)
        late = Payment.checked_at < now() - ASK_CLOSED_EVERY
        async with self._sessions() as session:
            asked = list(await session.scalars(query.where(unsettled(), late)))
        if asked:
            await asyncio.wait([self._background(self._ask_all(asked, ASK_CLOSED_EVERY))], timeout=LOOK_IN)
        async with self._sessions() as session:
            return list(await session.scalars(query))

    async def create(
        self, key: str, service: Service, account: str, amount: Decimal, title: str, period: str
    ) -> Payment:
        tyiyn = int(amount * 100)
        payment = await self.find(key) or await self._take(key, service, account, tyiyn, title, period)
        same = payment.org == service.org and bills.account_key(payment.account) == bills.account_key(account)
        if not same or (payment.key == key and payment.tyiyn != tyiyn):
            raise KeyTaken
        if task := self._placing.get(payment.id):
            await asyncio.wait([task], timeout=ANSWER_IN)
        payment = await self._covered(key, await self._get(payment.id))
        if payment.status == "failed" and payment.reason == "not_ready":
            raise NotReady
        return payment

    async def _covered(self, key: str, payment: Payment) -> Payment:
        """Пока ждали оплату, деньги за это начисление пришли по другому платежу: этот QR больше не показываем."""
        if not payment.bill_id or shown(payment) not in ("creating", "waiting"):
            return payment
        others = select(Payment).where(
            Payment.bill_id == payment.bill_id, Payment.test == payment.test, Payment.id != payment.id
        ).order_by(Payment.id)
        async with self._sessions() as session:
            bill = await session.get(Bill, payment.bill_id)
            money = [p for p in await session.scalars(others) if bill and _money(p, bill)]
        if not money or sum(p.tyiyn for p in money) < bill.tyiyn:
            return payment
        return await self._share(key, money[-1])

    async def _take(self, key: str, service: Service, account: str, tyiyn: int, title: str, period: str) -> Payment:
        """Платёж за начисление. Его уже оплатили или оплачивают с другого телефона – тот же самый, иначе новый."""
        link = await links.find(self._sessions, service.org)
        if not link or not link.works:
            raise NotReady
        settled = None
        for bill in await bills.find(self._sessions, service.org, account, period):
            async with self._locks.setdefault(bill.id, asyncio.Lock()):
                if known := await self.find(key):  # тот же ключ пришёл двумя запросами сразу
                    return known
                payments = await self._attempts(bill, link)
                money = [p for p in payments if _money(p, bill)]
                left = bill.tyiyn - sum(p.tyiyn for p in money)
                if left <= 0:
                    settled = money[-1] if money else settled
                    continue
                if left != tyiyn:
                    raise AnotherAmount(left)
                # О платежах отключённого магазина шлюз больше не скажет: их QR другим телефонам не даём.
                async with self._sessions() as session:
                    works = set(await session.scalars(
                        select(Link.program_id).where(Link.org == service.org, Link.works)))
                going = [p for p in payments if shown(p) in ("creating", "waiting") and p.program_id in works]
                if any(p.tyiyn != left for p in going):
                    raise OldAmount
                if going:
                    return await self._share(key, going[-1])
                return await self._new(key, link, bill, title, period, left)
        if settled:
            return await self._share(key, settled)
        raise NothingToPay

    async def _attempts(self, bill: Bill, link: Link) -> list[Payment]:
        """Все попытки оплатить начисление. О тех, где деньги ещё могли прийти, сначала спрашиваем."""
        # Тестовая оплата настоящего долга не закрывает, и наоборот.
        query = select(Payment).where(Payment.bill_id == bill.id, Payment.test == link.test).order_by(Payment.id)
        unsure = Payment.status.in_(("creating", "waiting", "check")) | (
            Payment.status.in_(("expired", "failed")) & (Payment.created_at > now() - CLOSED_FOR)
        )
        async with self._sessions() as session:
            asked = list(await session.scalars(query.where(unsure)))
        await asyncio.gather(*(self._fresh(p) for p in asked))
        async with self._sessions() as session:
            return list(await session.scalars(query))

    async def _share(self, key: str, payment: Payment) -> Payment:
        async with self._sessions.begin() as session:
            await session.merge(Share(key=key, payment_id=payment.id))
        return payment

    async def _new(self, key: str, link: Link, bill: Bill, title: str, period: str, tyiyn: int) -> Payment:
        moment = now()
        payment = Payment(
            key=key, receipt_no=f"{moment:%y%m%d}-{secrets.token_hex(3).upper()}", org=bill.org,
            program_id=link.program_id, account=bill.account, title=title, period=bill.period or period, tyiyn=tyiyn,
            status="creating", test=link.test, bill_id=bill.id,
            created_at=moment, expires_at=moment + LIFETIME, checked_at=moment,
        )
        try:
            async with self._sessions.begin() as session:
                session.add(payment)
        except IntegrityError as error:  # с тем же ключом как раз начали платить другому счёту
            raise KeyTaken from error
        self._place(payment)
        return payment

    async def fresh(self, key: str) -> Payment | None:
        """Платёж со свежим состоянием. Уведомление могло потеряться, поэтому спрашиваем и сами."""
        payment = await self.find(key)
        return await self._covered(key, await self._fresh(payment)) if payment else None

    async def _fresh(self, payment: Payment) -> Payment:
        if payment.id in self._placing:
            return payment
        every = {"creating": ASK_EVERY, "waiting": ASK_EVERY, "paid": ASK_PAID_EVERY}.get(
            payment.status, ASK_CLOSED_EVERY)
        if payment.id not in self._asking and await self._my_turn(payment, every):
            task = asyncio.create_task(self._ask_about(payment))
            self._asking[payment.id] = task
            task.add_done_callback(lambda _: self._asking.pop(payment.id, None))
        if task := self._asking.get(payment.id):
            await asyncio.wait([task], timeout=LOOK_IN)  # шлюз молчит – отдаём, что знаем
        return await self._get(payment.id)

    async def _my_turn(self, payment: Payment, every: timedelta) -> bool:
        """Пора ли спросить шлюз. Из нескольких запросов сразу спросит один."""
        due = update(Payment).where(Payment.id == payment.id, Payment.checked_at < now() - every)
        async with self._sessions.begin() as session:
            return bool((await session.execute(due.values(checked_at=now()))).rowcount)

    def recheck(self, org: str | None = None) -> None:
        """Спросить шлюз обо всём, что не оплачено: пропущенные уведомления он досылает только за сутки."""
        self._background(self._recheck(org))

    async def heard(self, payment: Payment, event: str, data: dict[str, Any], attention: str | None) -> bool:
        """Пришло уведомление. False – разобраться не вышло, пусть шлюз пришлёт его ещё раз."""
        self._heard[payment.id] += 1
        if not payment.decided_at and event != "payment.resolved":
            await self.apply(payment, data, attention=attention, unmarked=True)
            if not (await self._get(payment.id)).decided_at:
                return True
        # Служба ставит отметку, снимает и меняет, а уведомления приходят не по порядку: это могло быть и старым,
        # и о новых деньгах. Поэтому верим только свежему ответу шлюза.
        task = self._background(self._ask_about(payment, attention))
        await asyncio.wait([task], timeout=LOOK_IN)
        return task.done() and task.result()

    def _background[T](self, work: Coroutine[Any, Any, T]) -> asyncio.Task[T]:
        task = asyncio.create_task(work)
        self._rechecks.add(task)
        task.add_done_callback(self._rechecks.discard)
        return task

    async def _recheck(self, org: str | None) -> None:
        unsure = Payment.status.in_(("creating", "waiting"))
        late = Payment.status.in_(("expired", "failed")) & (Payment.created_at > now() - RECHECK_FOR)
        query = select(Payment).where(unsure | late | unsettled()).order_by(Payment.id.desc())
        async with self._sessions() as session:
            payments = list(await session.scalars(query.where(Payment.org == org) if org else query))
        await self._ask_all(payments, timedelta(0))

    async def _ask_all(self, payments: list[Payment], every: timedelta) -> None:
        for payment in payments:
            if payment.id not in self._placing and await self._my_turn(payment, every):
                await self._ask_about(payment)

    async def apply(
        self, payment: Payment, data: dict[str, Any], *,
        banks: list[dict[str, str]] | None = None, attention: str | None = None, unmarked: bool = False,
    ) -> None:
        """Записать то, что шлюз сказал о платеже: в ответе на запрос или в уведомлении.

        `attention` – причина из уведомления: у платежа, который уже на проверке, `reason` остаётся прежним.
        `unmarked` – писать, только если службы отметки ещё нет: она могла прийти, пока мы разбирали это."""
        status = BY_GATEWAY.get(data["status"])
        if not status:
            raise ValueError(f"незнакомое состояние {data['status']}")
        values: dict[str, Any] = {"status": status, "reason": data.get("reason")}
        decided = data.get("resolution")
        # У оплаченного дважды (`reason`) вернули лишнее, сам счёт оплачен.
        if decided and (status == "check" or (decided == "refunded" and not data.get("reason"))):
            status = BY_SERVICE[decided]
            values = {"status": status, "reason": None}
        # Чужая сумма или другой режим – повод для человека, а не для квитанции.
        same = Decimal(data["amount"]) * 100 == payment.tyiyn and data["testing_mode"] is payment.test
        if status == "paid" and not same:
            values |= {"status": "check", "reason": "amount_mismatch"}
        if values["status"] in ("paid", "check") and data.get("committed_at"):
            values["paid_at"] = datetime.fromisoformat(data["committed_at"])
        if status == "waiting":
            values |= {
                "checkout_url": data["checkout_url"], "qr_data": data.get("qr_data"),
                "expires_at": datetime.fromisoformat(data["expires_at"]),
                "banks": banks or [],
            }
        may = Payment.status.in_(FROM[values["status"]])
        if values["status"] == "check":
            # «Оплачен» по отметке службы – не окончательно: отметку сняли.
            may |= (Payment.status == "paid") & Payment.decided_at.is_not(None)
        decided_at = func.coalesce(Payment.decided_at, now()) if decided else None
        this = (Payment.id == payment.id) & (Payment.decided_at.is_(None) if unmarked else true())
        async with self._sessions.begin() as session:
            query = update(Payment).where(this, may)
            changed = (await session.execute(query.values(**values, decided_at=decided_at))).rowcount
            # Платёж уже закрыт, а деньги пришли ещё раз. Служба разобралась – отметку снимаем.
            twice = "double_payment" in (data.get("reason"), attention)
            closed = update(Payment).where(this, Payment.status.in_(("paid", "check")))
            if twice and not decided:
                await session.execute(closed.values(reason="double_payment", decided_at=None))
            elif decided:
                await session.execute(closed.where(Payment.status == "paid").values(reason=None, decided_at=decided_at))
        if changed or data.get("reason"):
            log.info("%s: %s %s", payment.receipt_no, values["status"], values["reason"] or "")

    async def _get(self, number: int) -> Payment:
        async with self._sessions() as session:
            return await session.get_one(Payment, number)

    def _place(self, payment: Payment) -> None:
        """Создать платёж в шлюзе. Идёт отдельно от запроса: приложение могло уже отключиться."""
        task = asyncio.create_task(self._create_in_gateway(payment))
        self._placing[payment.id] = task
        task.add_done_callback(lambda _: self._placing.pop(payment.id, None))

    async def _create_in_gateway(self, payment: Payment) -> None:
        account = f"{BY_ORG[payment.org].title}, лицевой счёт {payment.account}"
        await self._talk(payment, CREATE, {
            "order_id": payment.receipt_no, "amount": f"{Decimal(payment.tyiyn) / 100:.2f}",
            "description": f"{account}, {payment.period}" if payment.period else account,
            "lifetime": int(LIFETIME.total_seconds()),
        })

    async def _ask_about(self, payment: Payment, attention: str | None = None) -> bool:
        return await self._talk(payment, QUERY, {"order_id": payment.receipt_no}, attention)

    async def _talk(self, payment: Payment, path: str, data: dict[str, Any], attention: str | None = None) -> bool:
        """Спросить шлюз и записать ответ. False – ответа нет или это отказ."""
        link = await links.find(self._sessions, payment.org, payment.program_id)
        while link and link.works and (keys := links.keys(link)):
            heard = self._heard[payment.id]
            try:
                answer = await self._gateway.ask(path, data, keys)
                banks = await self._banks(answer.get("app_links") or {}, keys)
                if path == QUERY and self._heard[payment.id] != heard:
                    continue  # пока ждали ответ, пришло уведомление: ответ мог устареть
                await self.apply(payment, answer, banks=banks, attention=attention)
                if path == CREATE and not link.bank:
                    await links.bank_seen(self._sessions, link, bank=True)
                return True
            except NoAnswer as error:
                log.warning("%s: %s", payment.receipt_no, error)  # спросим ещё раз
            except GatewayError as error:
                if error.code == "4001":
                    used, link = link, await links.find(self._sessions, payment.org, payment.program_id)
                    if link and link.connected_at != used.connected_at:
                        continue  # службу как раз подключили заново: ключ уже другой
                    link = used
                await self._refused(payment, link, error, asked=path == QUERY)
            except (KeyError, ValueError, TypeError, ArithmeticError):
                log.exception("%s: непонятный ответ шлюза", payment.receipt_no)
            return False
        return False

    async def _refused(self, payment: Payment, link: Link, error: GatewayError, *, asked: bool) -> None:
        log.warning("%s: %s", payment.receipt_no, error)
        if error.code == "4001":
            await links.lost(self._sessions, link)
        if error.code in ("4006", "5003") and not asked:
            await links.bank_seen(self._sessions, link, bank=False)
        if error.code in ("4005", "4008", "5001"):  # платёж уже есть или ещё создаётся
            return
        if asked:
            if error.code != "4041" or payment.status != "creating":
                return
            if payment.created_at > now() - CREATE_FOR:
                self._place(payment)  # до шлюза запрос не дошёл: повторяем с тем же номером
                return
            # Человек давно видит «не вышло»: новый QR ему уже не нужен.
        reason = "not_ready" if error.code in ("4001", "4006", "4007") else "bank"
        async with self._sessions.begin() as session:
            await session.execute(
                update(Payment).where(Payment.id == payment.id, Payment.status == "creating")
                .values(status="failed", reason=reason)
            )

    async def _banks(self, app_links: dict[str, str], keys: dict[str, str]) -> list[dict[str, str]]:
        """Кнопки банков. Ссылки есть только у платежа с настоящими деньгами."""
        if not app_links.keys() <= self._bank_names.keys():
            try:
                async with asyncio.timeout(NAMES_IN):
                    banks = await self._gateway.ask("/v1/payment-app", {"platform": "any"}, keys)
                self._bank_names = {bank["code"]: bank["name"] for bank in banks}
            except (GatewayError, NoAnswer, TimeoutError, KeyError, TypeError) as error:
                log.warning("названия банков не пришли: %r", error)
        return [{"id": code, "title": self._bank_names.get(code, code), "url": url} for code, url in app_links.items()]


def _money(payment: Payment, bill: Bill) -> bool:
    """Деньги за начисление пришли. Спорные тоже: пока служба не решила, второй раз платить нельзя."""
    if payment.status not in ("paid", "check"):
        return False
    return not bill.demo or (payment.paid_at or payment.created_at) > now() - DEMO_PAID_FOR


def shown(payment: Payment) -> str:
    """Состояние для человека. Если шлюз так и не ответил, вечного ожидания не показываем."""
    if payment.status == "creating" and payment.created_at < now() - CREATE_FOR:
        return "failed"
    if payment.status == "waiting" and payment.expires_at < now() - LATE_FOR:
        return "expired"
    return payment.status
