"""Вход жителей и сотрудников: одноразовые коды, сессии, доступ в кабинет.

Задан APP_DEMO_CODE – вход демонстрационный: код один на всех, и никуда не уходит. Демонстрационные и настоящие входы
не смешиваются: сменили режим – прежние сессии закрыты, а гость, назвавший чужой номер, его данных не увидит.
"""

from __future__ import annotations

import asyncio
import hashlib
import hmac
import re
import secrets
from datetime import timedelta

from sqlalchemy import delete, select, update
from sqlalchemy.exc import IntegrityError

from app import courier
from app.config import get_settings
from app.db import Code, Login, Member, Person, Sessions, now
from app.security import Staff
from app.services import ADMIN_DOMAIN, BY_DOMAIN

CODE_LENGTH = 6
CODE_LIVES = timedelta(minutes=10)
PAUSE = timedelta(seconds=55)  # раньше второй код не пошлём; кнопка в приложении ждёт 59
TRIES = 5  # неверных попыток на один код
SENDS = 5  # кодов в час на один номер или почту
STAFF_HOURS = 12
PERSON_DAYS = 180  # столько житель может не открывать приложение
METHODS = ("phone", "email", "telegram")
_EMAIL = re.compile(r"[^\s@<>,;\"]+@[^\s@<>,;\"]+\.[^\s@<>,;\"]+")
_sending = asyncio.Lock()


class BadAddress(Exception):
    """Не номер Кыргызстана или не почта."""


class TooSoon(Exception):
    def __init__(self, seconds: int) -> None:
        self.seconds = seconds


class WrongCode(Exception):
    pass


class OldCode(Exception):
    """Код не просили, он устарел, уже использован или его пробовали слишком много раз."""


class Taken(Exception):
    """Этот номер или почта – у другого человека."""


def demo() -> bool:
    return bool(get_settings().demo_code)


def methods() -> list[str]:
    return list(METHODS) if demo() else courier.methods()


def code_length() -> int:
    return len(get_settings().demo_code) or CODE_LENGTH


def address(method: str, raw: str) -> str:
    """Одна запись на один номер и почту, как бы их ни набрали."""
    if method == "phone":
        digits = re.sub(r"[\s()+\-]", "", raw)
        if re.fullmatch(r"996[0-9]{9}", digits):
            return f"+{digits}"
    elif method == "email":
        if _EMAIL.fullmatch(raw) and len(raw) <= 200:
            return raw.lower()
    elif method == "telegram" and demo() and raw:
        return raw
    raise BadAddress


# ── коды ──────────────────────────────────────────────────────────────

def _digest(target: str, code: str) -> str:
    """Шесть цифр по простому хешу подбираются мгновенно, поэтому с ключом сервера."""
    key = get_settings().master_key.get_secret_value().encode()
    return hmac.new(key, f"{target}:{code}".encode(), hashlib.sha256).hexdigest()


async def send_code(sessions: Sessions, area: str, method: str, to: str) -> None:
    """`area` – куда входят: код жителя не подойдёт к кабинету, даже если почта та же."""
    if demo():
        return
    target, moment, code = f"{area}:{method}:{to}", now(), f"{secrets.randbelow(10**CODE_LENGTH):0{CODE_LENGTH}}"
    if method not in courier.methods():
        raise courier.NotSent
    async with _sending, sessions.begin() as session:
        await session.execute(delete(Code).where(Code.hour_from < moment - timedelta(days=1)))
        row = await session.get(Code, target)
        if row and row.sent_at > moment - PAUSE:
            raise TooSoon(int((row.sent_at + PAUSE - moment).total_seconds()) + 1)
        if not row or row.hour_from < moment - timedelta(hours=1):
            row = await session.merge(Code(
                target=target, digest="", tries=0, sends=0, sent_at=moment, hour_from=moment
            ))
        if row.sends >= SENDS:
            raise TooSoon(int((row.hour_from + timedelta(hours=1) - moment).total_seconds()) + 1)
        row.digest, row.tries, row.sends, row.sent_at = _digest(target, code), 0, row.sends + 1, moment
    await courier.deliver(method, to, code)


async def check_code(sessions: Sessions, area: str, method: str, to: str, code: str) -> None:
    if demo():
        if not hmac.compare_digest(code.encode(), get_settings().demo_code.encode()):
            raise WrongCode
        return
    target = f"{area}:{method}:{to}"
    alive = (Code.target == target, Code.tries < TRIES, Code.sent_at > now() - CODE_LIVES)
    async with sessions.begin() as session:
        # Попытку списываем до сверки и одним запросом: сотня запросов разом не даст сотни попыток.
        digest = await session.scalar(update(Code).where(*alive).values(tries=Code.tries + 1).returning(Code.digest))
    if digest is None:
        raise OldCode
    if not hmac.compare_digest(digest, _digest(target, code)):
        raise WrongCode
    async with sessions.begin() as session:
        used = update(Code).where(Code.target == target, Code.digest == digest).values(digest="", tries=TRIES)
        if not (await session.execute(used)).rowcount:  # тем же кодом только что вошли
            raise OldCode


# ── сессии ────────────────────────────────────────────────────────────

def _hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


async def _open(sessions: Sessions, *, person_id: int | None = None, email: str | None = None) -> str:
    token = secrets.token_urlsafe(32)
    async with sessions.begin() as session:
        session.add(Login(
            token=_hash(token), person_id=person_id, email=email, demo=demo(), created_at=now(), seen_at=now()
        ))
    return token


async def close(sessions: Sessions, token: str | None) -> None:
    if token:
        async with sessions.begin() as session:
            await session.execute(delete(Login).where(Login.token == _hash(token)))


async def tidy(sessions: Sessions) -> None:
    """При запуске: просроченные сессии и гости прежнего или давнего демонстрационного входа."""
    old = now() - timedelta(days=PERSON_DAYS)
    guests = Person.demo & (Person.created_at < old) if demo() else Person.demo
    async with sessions.begin() as session:
        await session.execute(delete(Login).where((Login.seen_at < old) | (Login.demo != demo())))
        await session.execute(delete(Person).where(guests))


# ── жители ────────────────────────────────────────────────────────────

async def enter(sessions: Sessions, method: str, to: str) -> tuple[str, Person]:
    """Код уже проверен. Гость демо каждый раз новый: номер там называют любой."""
    column = getattr(Person, method)
    async with _sending, sessions.begin() as session:
        person = None if demo() else await session.scalar(select(Person).where(column == to, Person.demo.is_(False)))
        if not person:
            person = Person(demo=demo(), created_at=now(), **{method: to})
            session.add(person)
    return await _open(sessions, person_id=person.id), person


async def person(sessions: Sessions, token: str | None) -> Person | None:
    if not token:
        return None
    moment = now()
    async with sessions.begin() as session:
        login = await session.get(Login, _hash(token))
        if not login or login.demo != demo() or login.seen_at < moment - timedelta(days=PERSON_DAYS):
            return None
        if login.seen_at < moment - timedelta(days=1):
            login.seen_at = moment
        return await session.get(Person, login.person_id) if login.person_id else None


async def change_contact(sessions: Sessions, person_id: int, method: str, to: str) -> Person:
    """Новый номер или почта; код на них уже проверен."""
    try:
        async with sessions.begin() as session:
            row = await session.get_one(Person, person_id)
            setattr(row, method, to)
        return row
    except IntegrityError:
        raise Taken from None


async def close_all(sessions: Sessions, person_id: int, but: str) -> None:
    """Выйти на остальных устройствах; `but` – токен этого."""
    async with sessions.begin() as session:
        await session.execute(delete(Login).where(Login.person_id == person_id, Login.token != _hash(but)))


async def forget(sessions: Sessions, person_id: int) -> None:
    async with sessions.begin() as session:
        await session.execute(delete(Login).where(Login.person_id == person_id))
        await session.execute(delete(Person).where(Person.id == person_id))


# ── сотрудники ────────────────────────────────────────────────────────

async def member(sessions: Sessions, email: str) -> Staff | None:
    """У кого есть доступ в кабинет. В демо – у любой почты служб пилота."""
    if demo():
        domain = email.rpartition("@")[2]
        if email.count("@") != 1 or (domain != ADMIN_DOMAIN and domain not in BY_DOMAIN):
            return None
        return Staff(email, None if domain == ADMIN_DOMAIN else BY_DOMAIN[domain].org)
    if email in get_settings().admin_emails:
        return Staff(email, None, "Админ ElTolom")
    async with sessions() as session:
        row = await session.get(Member, email)
    return Staff(email, row.org, row.name) if row else None


async def enter_cabinet(sessions: Sessions, who: Staff) -> str:
    async with sessions.begin() as session:
        await session.execute(update(Member).where(Member.email == who.email).values(last_login_at=now()))
    return await _open(sessions, email=who.email)


async def staff(sessions: Sessions, token: str | None) -> Staff | None:
    """Кто в кабинете. Доступ сверяем каждый раз: закрыли его – следующий запрос уже не пройдёт."""
    if not token:
        return None
    async with sessions() as session:
        login = await session.get(Login, _hash(token))
    if not login or not login.email or login.demo != demo() or login.created_at < now() - timedelta(hours=STAFF_HOURS):
        return None
    return await member(sessions, login.email)


async def members(sessions: Sessions, org: str | None) -> list[Member]:
    query = select(Member).order_by(Member.invited_at)
    async with sessions() as session:
        return list(await session.scalars(query if org is None else query.where(Member.org == org)))


async def invite(sessions: Sessions, org: str, email: str, name: str) -> Member:
    row = Member(email=email, org=org, name=name, invited_at=now(), last_login_at=None)
    if email in get_settings().admin_emails:
        raise Taken
    try:
        async with sessions.begin() as session:
            session.add(row)
    except IntegrityError:
        # Кто ещё не входил, тому приглашение можно послать снова.
        waiting = select(Member).where(Member.email == email, Member.org == org, Member.last_login_at.is_(None))
        async with sessions() as session:
            if (old := await session.scalar(waiting)) is None:
                raise Taken from None
        return old
    return row


async def remove(sessions: Sessions, org: str, email: str) -> bool:
    async with sessions.begin() as session:
        gone = await session.execute(delete(Member).where(Member.email == email, Member.org == org))
        if gone.rowcount:
            await session.execute(delete(Login).where(Login.email == email))
    return bool(gone.rowcount)
