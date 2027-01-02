"""База: подключения служб, начисления, платежи и вход. Один файл SQLite, один процесс сервера."""

from __future__ import annotations

from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from sqlalchemy import (
    JSON,
    Connection,
    DateTime,
    Index,
    LargeBinary,
    String,
    TypeDecorator,
    UniqueConstraint,
    event,
    inspect,
    text,
)
from sqlalchemy.ext.asyncio import AsyncEngine, AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

Sessions = async_sessionmaker[AsyncSession]


def now() -> datetime:
    return datetime.now(UTC)


class Utc(TypeDecorator[datetime]):
    """SQLite пояс не хранит: пишем в UTC и возвращаем с поясом."""

    impl = DateTime
    cache_ok = True

    def process_bind_param(self, value: datetime | None, dialect: Any) -> datetime | None:
        return value.astimezone(UTC).replace(tzinfo=None) if value else None

    def process_result_value(self, value: datetime | None, dialect: Any) -> datetime | None:
        return value.replace(tzinfo=UTC) if value else None


class Base(DeclarativeBase):
    type_annotation_map = {datetime: Utc}


class Link(Base):
    """Подключение службы к шлюзу. Служба могла подключиться другим магазином: прежние ключи тоже нужны,
    по ним придёт оплата уже показанных QR."""

    __tablename__ = "links"

    org: Mapped[str] = mapped_column(String(20), primary_key=True)
    program_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    current: Mapped[bool]  # через это подключение создаём новые платежи, оно у службы одно
    works: Mapped[bool]  # False – программу отключили в кабинете ElTolom
    keys: Mapped[bytes] = mapped_column(LargeBinary)  # зашифровано: api_key, secret, events_secret
    shop: Mapped[str] = mapped_column(String(200))
    cabinet_url: Mapped[str] = mapped_column(String(500))
    test: Mapped[bool]
    connected_at: Mapped[datetime]
    bank: Mapped[bool | None]  # создался ли последний платёж: шлюз отказывает, если с банком что-то не так
    bank_at: Mapped[datetime | None]  # когда узнали


class Asked(Base):
    """Сотрудник нажал «Подключить» и ещё не вернулся с сайта шлюза."""

    __tablename__ = "asked"

    state: Mapped[str] = mapped_column(String(64), primary_key=True)
    org: Mapped[str] = mapped_column(String(20))
    email: Mapped[str] = mapped_column(String(200))
    verifier: Mapped[str] = mapped_column(String(128))
    # Чем кончился обмен этого кода: браузер может открыть возврат дважды. Код – только хеш.
    result: Mapped[str | None] = mapped_column(String(10))
    code: Mapped[str | None] = mapped_column(String(64))
    created_at: Mapped[datetime]


class Bill(Base):
    """Начисление. Строки пишет только app/bills.py."""

    __tablename__ = "bills"
    # Номер удалённой строки не повторяем: по нему платежи знают своё начисление.
    __table_args__ = (UniqueConstraint("org", "account_key", "period"), {"sqlite_autoincrement": True})

    id: Mapped[int] = mapped_column(primary_key=True)
    org: Mapped[str] = mapped_column(String(20))
    account_key: Mapped[str] = mapped_column(String(40))  # номер без дефисов и пробелов: по нему ищем
    account: Mapped[str] = mapped_column(String(40))  # номер, как его пишет служба
    period: Mapped[str] = mapped_column(String(40))
    tyiyn: Mapped[int]  # начислено всего, без вычета оплат
    demo: Mapped[bool]


class Share(Base):
    """Второй телефон платит за то же начисление: по своему ключу он видит уже начатый платёж."""

    __tablename__ = "shares"

    key: Mapped[str] = mapped_column(String(100), primary_key=True)
    payment_id: Mapped[int]


class Payment(Base):
    __tablename__ = "payments"

    id: Mapped[int] = mapped_column(primary_key=True)
    key: Mapped[str] = mapped_column(String(100), unique=True)  # Idempotency-Key приложения
    receipt_no: Mapped[str] = mapped_column(String(20), unique=True)  # он же order_id в шлюзе
    org: Mapped[str] = mapped_column(String(20), index=True)
    program_id: Mapped[str] = mapped_column(String(64))  # через какое подключение создан
    account: Mapped[str] = mapped_column(String(40))
    title: Mapped[str] = mapped_column(String(100))
    period: Mapped[str] = mapped_column(String(40))
    tyiyn: Mapped[int]
    status: Mapped[str] = mapped_column(String(10))  # creating, waiting, paid, check, expired, failed, refunded
    reason: Mapped[str | None] = mapped_column(String(40))
    test: Mapped[bool]
    checkout_url: Mapped[str | None] = mapped_column(String(500))
    qr_data: Mapped[str | None] = mapped_column(String(1000))
    banks: Mapped[list[dict[str, str]]] = mapped_column(JSON, default=list)
    created_at: Mapped[datetime]
    expires_at: Mapped[datetime]
    checked_at: Mapped[datetime]
    paid_at: Mapped[datetime | None]
    decided_at: Mapped[datetime | None]  # когда узнали, что решила служба; сняла отметку – снова пусто
    bill_id: Mapped[int | None] = mapped_column(index=True)  # какое начисление оплачивают


class Person(Base):
    """Житель. Номер и почта подтверждены кодом. У гостей демонстрационного входа – нет, поэтому могут повторяться."""

    __tablename__ = "people"
    __table_args__ = (
        Index("people_phone", "phone", unique=True, sqlite_where=text("not demo")),
        Index("people_email", "email", unique=True, sqlite_where=text("not demo")),
        {"sqlite_autoincrement": True},
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    phone: Mapped[str | None] = mapped_column(String(20))
    email: Mapped[str | None] = mapped_column(String(200))
    telegram: Mapped[str | None] = mapped_column(String(100))
    demo: Mapped[bool]
    created_at: Mapped[datetime]


class Member(Base):
    """Сотрудник службы, которому открыт кабинет. Админы ElTolom – в APP_ADMINS."""

    __tablename__ = "members"

    email: Mapped[str] = mapped_column(String(200), primary_key=True)
    org: Mapped[str] = mapped_column(String(20), index=True)
    name: Mapped[str] = mapped_column(String(100))
    invited_at: Mapped[datetime]
    last_login_at: Mapped[datetime | None]


class Login(Base):
    """Открытый вход: жителя (person_id) или сотрудника (email). Сам токен не храним, только хеш."""

    __tablename__ = "logins"

    token: Mapped[str] = mapped_column(String(64), primary_key=True)
    person_id: Mapped[int | None] = mapped_column(index=True)
    email: Mapped[str | None] = mapped_column(String(200))
    demo: Mapped[bool]
    created_at: Mapped[datetime]
    seen_at: Mapped[datetime]


class Code(Base):
    """Последний код, посланный на номер или почту, и сколько их уже послано за час."""

    __tablename__ = "codes"

    target: Mapped[str] = mapped_column(String(250), primary_key=True)
    digest: Mapped[str] = mapped_column(String(64))
    tries: Mapped[int]
    sends: Mapped[int]
    sent_at: Mapped[datetime]
    hour_from: Mapped[datetime]


def _pragmas(connection: Any, _: Any) -> None:
    for pragma in ("journal_mode=WAL", "busy_timeout=5000", "synchronous=NORMAL"):
        connection.execute(f"PRAGMA {pragma}")


def _create(connection: Connection) -> None:
    """Таблицы, а в базе прежней версии – ещё и новые столбцы: сам create_all готовые таблицы не меняет.

    Обязательный столбец так не добавить: чем его заполнить, код не знает. И другой первичный ключ не поправить.
    Тогда лучше не запуститься, чем работать наполовину."""
    Base.metadata.create_all(connection)
    for table in Base.metadata.sorted_tables:
        found = inspect(connection)
        if set(found.get_pk_constraint(table.name)["constrained_columns"]) != {c.name for c in table.primary_key}:
            raise RuntimeError(f"база от слишком старой версии: в {table.name} другой первичный ключ")
        known = {column["name"] for column in found.get_columns(table.name)}
        for column in table.columns:
            if column.name not in known:
                if not column.nullable:
                    raise RuntimeError(f"база от слишком старой версии: в {table.name} нет {column.name}")
                kind = column.type.compile(connection.dialect)
                connection.execute(text(f"ALTER TABLE {table.name} ADD COLUMN {column.name} {kind}"))
        for index in table.indexes:
            index.create(connection, checkfirst=True)


async def open_db(folder: Path) -> tuple[AsyncEngine, Sessions]:
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)  # noqa: ASYNC240 – один раз при запуске
    # Без значений в тексте ошибок: среди них ключи платежей.
    engine = create_async_engine(f"sqlite+aiosqlite:///{folder / 'app.db'}", hide_parameters=True)
    event.listen(engine.sync_engine, "connect", _pragmas)
    async with engine.begin() as connection:
        await connection.run_sync(_create)
    return engine, async_sessionmaker(engine, expire_on_commit=False)
