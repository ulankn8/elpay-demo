"""Начисления: сколько должен лицевой счёт. Сумму платежа сервер берёт отсюда, а не из приложения."""

from __future__ import annotations

import re

from sqlalchemy import delete, select
from sqlalchemy.dialects.sqlite import insert

from app.db import Bill, Sessions

# Те же счета, что показывает приложение: lib/data/demo_data.dart и lib/data/registry_data.dart.
DEMO = (
    ("ovk", "31-00562", 205_00), ("ovk", "31-01187", 150_00),
    ("ose", "7710-3348", 564_44), ("ose", "7710-5521", 320_00), ("ose", "7710-7788", 410_00),
    ("tzl", "04-118725", 180_00), ("tzl", "04-990218", 90_00),
    ("gas", "55-20841", 420_00), ("saima", "OSH-44120", 1000_00), ("kid14", "Д-2291", 3500_00),
)


def account_key(account: str) -> str:
    """Один и тот же номер, как бы его ни напечатали. То же правило в приложении: AccountMask.keyOf."""
    return re.sub(r"[\s\-–—.,№\"«»/]", "", account).lower().replace("ё", "е")


async def put(sessions: Sessions, org: str, account: str, tyiyn: int, period: str = "", *, demo: bool = False) -> None:
    """Записать начисление или поменять его сумму. Сколько из неё уже оплачено, сервер посчитает сам.

    `period` – как в приложении: «сентябрь 2026». Пусто – один общий счёт на все месяцы: сумма в нём только растёт."""
    values = {"account": account, "tyiyn": tyiyn, "demo": demo}
    row = insert(Bill).values(org=org, account_key=account_key(account), period=period, **values)
    same = (Bill.org == org) & (Bill.account_key == account_key(account))
    async with sessions.begin() as session:
        if not demo:
            await session.execute(delete(Bill).where(same, Bill.demo))
        periods = set(await session.scalars(select(Bill.period).where(same, ~Bill.demo)))
        if demo and periods:
            return  # настоящее начисление важнее
        if any(bool(known) != bool(period) for known in periods):
            raise ValueError(f"{account}: начисления либо по месяцам, либо одно общее, иначе долг посчитается дважды")
        await session.execute(row.on_conflict_do_update(index_elements=["org", "account_key", "period"], set_=values))


async def find(sessions: Sessions, org: str, account: str, period: str) -> list[Bill]:
    """Начисления по счёту, старые сначала. Без периода – все: человек набрал номер счёта сам."""
    query = select(Bill).where(Bill.org == org, Bill.account_key == account_key(account)).order_by(Bill.id)
    if period:
        query = query.where(Bill.period.in_((period, "")))
    async with sessions() as session:
        return list(await session.scalars(query))


async def seed_demo(sessions: Sessions, *, on: bool) -> None:
    """Демонстрационные начисления живут, пока вход в кабинет демонстрационный."""
    if on:
        for org, account, tyiyn in DEMO:
            await put(sessions, org, account, tyiyn, demo=True)
        return
    async with sessions.begin() as session:
        await session.execute(delete(Bill).where(Bill.demo))
