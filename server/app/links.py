"""Кнопка «Подключить ElTolom»: https://eltolom.kg/docs, раздел «Кнопка подключения»."""

from __future__ import annotations

import asyncio
import hashlib
import logging
import secrets
from collections import defaultdict
from datetime import timedelta
from typing import Any
from urllib.parse import urlencode

from cryptography.fernet import InvalidToken
from sqlalchemy import delete, select, update
from sqlalchemy.dialects.sqlite import insert

from app.config import get_settings
from app.db import Asked, Link, Sessions, now
from app.gateway import Gateway, GatewayError, NoAnswer, genuine
from app.security import Staff, seal, unseal
from app.services import BY_ORG

log = logging.getLogger("app.links")
ASKED_FOR = timedelta(hours=1)
NO_BANK_FOR = timedelta(minutes=2)  # столько не зовём платить, потом даём попробовать снова
ANSWER_IN = 5.0  # дольше кабинет проверку ключа не ждёт
_connecting: defaultdict[str, asyncio.Lock] = defaultdict(asyncio.Lock)


async def find(sessions: Sessions, org: str, program_id: str | None = None) -> Link | None:
    """Подключение службы: действующее или то, через которое создан платёж."""
    which = Link.program_id == program_id if program_id else Link.current
    async with sessions() as session:
        return await session.scalar(select(Link).where(Link.org == org, which))


async def ready_orgs(sessions: Sessions) -> set[str]:
    """Кому можно платить. Шлюз не сообщает, что банк подключили, поэтому время от времени пробуем снова."""
    bank = Link.bank.is_not(False) | (Link.bank_at < now() - NO_BANK_FOR)
    async with sessions() as session:
        return set(await session.scalars(select(Link.org).where(Link.current, Link.works, bank)))


async def sender(sessions: Sessions, org: str, nonce: str, body: bytes, signature: str) -> Link | None:
    """Чьим секретом подписано уведомление. Секретов бывает несколько: по одному на подключение."""
    async with sessions() as session:
        for link in await session.scalars(select(Link).where(Link.org == org)):
            given = keys(link)
            if given and genuine(given["events_secret"], nonce, body, signature):
                return link
    return None


async def forget_unreadable(sessions: Sessions) -> None:
    """Сменили APP_MASTER_KEY: прежние ключи шлюза не расшифровать, службам нужна кнопка."""
    async with sessions.begin() as session:
        for link in await session.scalars(select(Link).where(Link.works)):
            if not keys(link):
                link.works = False
                log.warning("%s: ключ шлюза не расшифровать, нужна кнопка", link.org)


async def start(sessions: Sessions, staff: Staff, org: str) -> str:
    """Адрес страницы шлюза, где служба подтвердит подключение."""
    settings = get_settings()
    state, verifier = secrets.token_hex(16), secrets.token_hex(32)
    async with sessions.begin() as session:
        await session.execute(delete(Asked).where(Asked.created_at < now() - timedelta(days=1)))
        session.add(Asked(state=state, org=org, email=staff.email, verifier=verifier, created_at=now()))
    query = {
        "name": f"Приложение ElTolom: {BY_ORG[org].title}"[:60],
        "return_url": f"{settings.public_url}/connect/return",
        "state": state,
        "challenge": hashlib.sha256(verifier.encode()).hexdigest(),
    }
    # У каждой службы свой адрес: по нему шлюз узнаёт её при повторном подключении.
    # Настоящий шлюз до компьютера разработчика не достучится и такой адрес не примет.
    if settings.https or not settings.gateway_url.startswith("https://"):
        query["events_url"] = f"{settings.public_url}/api/eltolom/events/{org}"
    return f"{settings.gateway_url}/connect?{urlencode(query)}"


async def finish(
    sessions: Sessions, gateway: Gateway, staff: Staff | None, state: str, code: str | None
) -> tuple[str | None, str]:
    """Человек вернулся с сайта шлюза. Отдаёт службу и чем кончилось: ok, cancelled, live, error."""
    async with sessions.begin() as session:
        asked = await session.get(Asked, state)
        # Ссылку на возврат мог подсунуть чужой человек: принимаем только у того, кто нажимал кнопку.
        if not asked or not staff or asked.email != staff.email:
            return None, "error"
    if asked.created_at < now() - ASKED_FOR:
        return asked.org, "error"
    if not code:
        return asked.org, "cancelled"  # не итог: «Назад» в браузере, и можно согласиться
    code_hash = hashlib.sha256(code.encode()).hexdigest()
    # По одному: каждый обмен отменяет прежний ключ, и последним должен записаться последний.
    async with _connecting[asked.org]:
        async with sessions() as session:
            done = select(Asked.result).where(Asked.state == state, Asked.code == code_hash)
            result = await session.scalar(done)
        if not result:
            result = await _exchange(sessions, gateway, asked, code)
            if result != "error":  # после обрыва связи тот же код ещё может подойти
                async with sessions.begin() as session:
                    done = update(Asked).where(Asked.state == state).values(result=result, code=code_hash)
                    await session.execute(done)
    return asked.org, result


async def _exchange(sessions: Sessions, gateway: Gateway, asked: Asked, code: str) -> str:
    try:
        got = await gateway.ask("/v1/connect", {"code": code, "verifier": asked.verifier})
        if got["testing_mode"] is not True:
            return "live"  # код входа знают все, поэтому настоящие ключи не берём
        await _save(sessions, asked.org, got)
    except (GatewayError, NoAnswer, KeyError) as error:
        log.warning("%s: подключение не вышло: %s", asked.org, error)
        return "error"
    log.info("%s: шлюз подключён", asked.org)
    return "ok"


async def _save(sessions: Sessions, org: str, got: dict[str, Any]) -> None:
    link = {
        "current": True, "works": True,
        "keys": seal({name: got[name] for name in ("api_key", "secret", "events_secret")}),
        "shop": got["shop"], "cabinet_url": got["cabinet_url"], "test": got["testing_mode"],
        "connected_at": now(), "bank": None, "bank_at": None,  # что было с банком раньше, уже не важно
    }
    async with sessions.begin() as session:
        await session.execute(update(Link).where(Link.org == org).values(current=False))
        query = insert(Link).values(org=org, program_id=got["program_id"], **link)
        await session.execute(query.on_conflict_do_update(index_elements=[Link.org, Link.program_id], set_=link))


async def lost(sessions: Sessions, link: Link) -> None:
    """Шлюз больше не принимает ключ. Если за это время подключились заново, новый ключ не трогаем."""
    async with sessions.begin() as session:
        await session.execute(
            update(Link).where(
                Link.org == link.org, Link.program_id == link.program_id, Link.connected_at == link.connected_at
            ).values(works=False)
        )
    log.warning("%s: ключ больше не работает, нужна кнопка", link.org)


async def bank_seen(sessions: Sessions, link: Link, bank: bool) -> None:
    """Шлюз создал платёж или отказал: банка у магазина нет или он не принял доступ."""
    async with sessions.begin() as session:
        await session.execute(
            update(Link).where(Link.org == link.org, Link.program_id == link.program_id)
            .values(bank=bank, bank_at=now())
        )
    if not bank:
        log.warning("%s: банк в ElTolom не подключён или не принял доступ", link.org)


async def check(sessions: Sessions, gateway: Gateway, org: str) -> Link | None:
    """Подключение вместе с проверкой ключа: об отключении шлюз сам не сообщает."""
    link = await find(sessions, org)
    if link and link.works:
        try:
            async with asyncio.timeout(ANSWER_IN):
                await gateway.ask("/v1/payments/list", {"limit": 1}, keys(link))
        except GatewayError as error:
            if error.code == "4001":
                await lost(sessions, link)
                return await find(sessions, org)
        except (NoAnswer, TimeoutError):
            pass  # шлюз молчит: это ещё не значит, что программу отключили
    return link


def keys(link: Link) -> dict[str, str] | None:
    try:
        return unseal(link.keys)
    except InvalidToken:
        return None
