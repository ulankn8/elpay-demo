"""Адреса сервера: описаны в README.md."""

from __future__ import annotations

import json
import logging
import re
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from datetime import datetime
from decimal import Decimal
from pathlib import Path
from typing import Annotated, Any
from urllib.parse import urlsplit

import httpx
from fastapi import APIRouter, Depends, FastAPI, Header, Query, Request
from fastapi.exception_handlers import http_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, RedirectResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, BeforeValidator, Field
from sqlalchemy import select, text
from starlette.exceptions import HTTPException

from app import auth, bills, courier, links
from app.config import get_settings
from app.db import Link, Member, Payment, Person, open_db
from app.gateway import Gateway
from app.payments import AnotherAmount, KeyTaken, NothingToPay, NotReady, OldAmount, Payments, shown
from app.security import Limiter, Staff
from app.services import BY_ORG, BY_PROVIDER, SERVICES, Service

log = logging.getLogger("app.web")
COOKIE = "eltolom_cabinet"
_KEY = re.compile(r"[A-Za-z0-9._\-]{20,100}")


class Refused(Exception):
    def __init__(self, status: int, field: str, message: str, **more: Any) -> None:
        self.status, self.answer = status, {"field": field, "message": message, **more}


def _clean(value: Any) -> Any:
    if not isinstance(value, str):
        return value
    value = " ".join(value.split())
    if not value.isprintable():
        raise ValueError("лишние знаки")
    return value


Text = Annotated[str, BeforeValidator(_clean)]  # длину проверяем уже без лишних пробелов


class NewPayment(BaseModel):
    provider_id: Text = Field(alias="providerId", max_length=40)
    account: Text = Field(min_length=1, max_length=40)
    amount: Decimal = Field(gt=0, le=Decimal("999999.99"), decimal_places=2)
    title: Text = Field(default="", max_length=100)
    period: Text = Field(default="", max_length=40)


# ── приложение ────────────────────────────────────────────────────────

pay = APIRouter(prefix="/api")


def _payment(p: Payment, key: str) -> dict[str, Any]:
    service = BY_ORG[p.org]
    return {
        "id": key, "status": shown(p), "providerId": service.provider_id, "account": p.account,
        "title": service.title, "period": p.period, "amount": p.tyiyn / 100, "receiptNo": p.receipt_no, "test": p.test,
        "checkoutUrl": p.checkout_url, "qrData": p.qr_data, "banks": p.banks,
        "createdAt": _time(p.created_at), "expiresAt": _time(p.expires_at), "paidAt": _time(p.paid_at),
    }


def _time(value: datetime | None) -> str | None:
    return value.strftime("%Y-%m-%dT%H:%M:%SZ") if value else None


@pay.get("/pay/services")
async def services(request: Request) -> dict[str, Any]:
    ready = await links.ready_orgs(request.app.state.sessions)
    return {"items": [{"providerId": s.provider_id, "title": s.title, "ready": s.org in ready} for s in SERVICES]}


@pay.post("/payments")
async def create_payment(
    request: Request, new: NewPayment, idempotency_key: Annotated[str, Header()] = ""
) -> dict[str, Any]:
    if not _KEY.fullmatch(idempotency_key):
        raise Refused(400, "Idempotency-Key", "Нужен случайный ключ от 20 до 100 знаков")
    service = BY_PROVIDER.get(new.provider_id)
    if not service:
        raise Refused(404, "providerId", "Такой службы нет")
    known = await request.app.state.payments.find(idempotency_key)  # повтор – не новая попытка
    if not known and not request.app.state.pay_limit.allows(_who(request)):
        raise Refused(429, "", "Слишком много попыток подряд. Подождите несколько минут")
    try:
        payment = await request.app.state.payments.create(
            idempotency_key, service, new.account, new.amount, new.title, new.period
        )
    except NotReady:
        raise Refused(409, "providerId", f"{service.title}: приём оплаты ещё не подключён") from None
    except NothingToPay:
        raise Refused(409, "account", f"{service.title}: начислений по этому счёту нет") from None
    except AnotherAmount as error:
        due = error.tyiyn / 100
        raise Refused(409, "amount", f"К оплате {due:.2f} сом", value=due) from None
    except OldAmount:
        raise Refused(409, "started", f"{service.title}: этот счёт уже оплачивают по прежней сумме") from None
    except KeyTaken:
        raise Refused(400, "Idempotency-Key", "С этим ключом уже создан другой платёж") from None
    return _payment(payment, idempotency_key)


@pay.get("/payments/{key}")
async def get_payment(request: Request, key: str) -> dict[str, Any]:
    payment = await request.app.state.payments.fresh(key)
    if not payment:
        raise Refused(404, "id", "Такого платежа нет")
    return _payment(payment, key)


# ── вход жителя ───────────────────────────────────────────────────────

door = APIRouter(prefix="/api/auth")


class Where(BaseModel):
    method: Text = Field(max_length=20)
    to: Text = Field(max_length=200)


class WithCode(Where):
    code: Text = Field(max_length=20)


class Everywhere(BaseModel):
    others: bool = False


def _address(method: str, raw: str) -> str:
    if method not in auth.methods():
        raise Refused(409, "method", "Так войти пока нельзя")
    try:
        return auth.address(method, raw)
    except auth.BadAddress:
        raise Refused(400, "to", "Проверьте номер" if method == "phone" else "Проверьте почту") from None


async def _send(request: Request, area: str, method: str, to: str) -> dict[str, Any]:
    """Послать код. В демо ничего не уходит: код назван в `GET /api/auth`."""
    state = request.app.state
    if not state.code_limit.allows(_who(request)):
        raise Refused(429, "wait", "Слишком много попыток. Подождите несколько минут", value=600)
    try:
        await auth.send_code(state.sessions, area, method, to)
    except auth.TooSoon as error:
        raise Refused(
            429, "wait", f"Новый код можно запросить через {error.seconds} с", value=error.seconds
        ) from None
    except courier.NotSent:
        raise Refused(409, "send", "Код отправить не удалось. Попробуйте через минуту") from None
    return {}


async def _check(request: Request, area: str, method: str, to: str, code: str) -> None:
    try:
        await auth.check_code(request.app.state.sessions, area, method, to, code)
    except auth.WrongCode:
        raise Refused(400, "code", "Код не подошёл") from None
    except auth.OldCode:
        raise Refused(400, "old", "Код устарел. Запросите новый") from None


def _token(authorization: Annotated[str, Header()] = "") -> str:
    kind, _, token = authorization.partition(" ")
    return token if kind.lower() == "bearer" else ""


Token = Annotated[str, Depends(_token)]


async def _person(request: Request, token: Token) -> Person:
    person = await auth.person(request.app.state.sessions, token)
    if not person:
        raise Refused(401, "", "Войдите ещё раз")
    return person


Me = Annotated[Person, Depends(_person)]


def _about(person: Person) -> dict[str, Any]:
    return {"id": str(person.id), "phone": person.phone, "email": person.email, "telegram": person.telegram}


@door.get("")
async def how_to_enter() -> dict[str, Any]:
    return {"demoCode": get_settings().demo_code or None, "methods": auth.methods(), "codeLength": auth.code_length()}


@door.post("/code")
async def person_code(request: Request, where: Where) -> dict[str, Any]:
    return await _send(request, "app", where.method, _address(where.method, where.to))


@door.post("/login")
async def person_login(request: Request, who: WithCode) -> dict[str, Any]:
    if not request.app.state.enter_limit.allows(_who(request)):
        raise Refused(429, "wait", "Слишком много попыток. Подождите несколько минут", value=600)
    to = _address(who.method, who.to)
    await _check(request, "app", who.method, to, who.code)
    token, person = await auth.enter(request.app.state.sessions, who.method, to)
    return {"token": token, "person": _about(person), "demo": person.demo}


@door.get("/me")
async def me(person: Me) -> dict[str, Any]:
    return _about(person)


@door.post("/contact")
async def change_contact(request: Request, person: Me, new: WithCode) -> dict[str, Any]:
    """Сменить номер или почту: код приходит на новые."""
    if not request.app.state.enter_limit.allows(_who(request)):
        raise Refused(429, "wait", "Слишком много попыток. Подождите несколько минут", value=600)
    to = _address(new.method, new.to)
    await _check(request, "app", new.method, to, new.code)
    try:
        return _about(await auth.change_contact(request.app.state.sessions, person.id, new.method, to))
    except auth.Taken:
        raise Refused(409, "taken", "Этот номер или почта уже у другого профиля") from None


@door.post("/logout")
async def person_logout(request: Request, token: Token, which: Everywhere) -> dict[str, Any]:
    sessions = request.app.state.sessions
    if not which.others:
        await auth.close(sessions, token)
    elif person := await auth.person(sessions, token):
        await auth.close_all(sessions, person.id, but=token)
    return {}


@door.delete("/me")
async def forget_me(request: Request, person: Me) -> dict[str, Any]:
    await auth.forget(request.app.state.sessions, person.id)
    return {}


# ── кабинет служб ─────────────────────────────────────────────────────

def _own_page(request: Request) -> None:
    """Кнопки кабинета нажимают только с наших страниц: чужой сайт мог бы сделать это за сотрудника."""
    if request.method != "GET" and request.headers.get("origin") != _origin():
        raise Refused(403, "", "Запрос пришёл не со страницы кабинета")


def _origin() -> str:
    parts = urlsplit(get_settings().public_url)
    return f"{parts.scheme}://{parts.netloc}"


cabinet = APIRouter(prefix="/api/cabinet", dependencies=[Depends(_own_page)])


class StaffEmail(BaseModel):
    email: Text = Field(max_length=200)


class StaffLogin(StaffEmail):
    code: Text = Field(max_length=20)


class NewMember(StaffEmail):
    name: Text = Field(min_length=1, max_length=100)


async def _staff(request: Request) -> Staff:
    staff = await auth.staff(request.app.state.sessions, request.cookies.get(COOKIE))
    if not staff:
        raise Refused(401, "", "Войдите в кабинет ещё раз")
    return staff


InCabinet = Annotated[Staff, Depends(_staff)]


def _service(staff: InCabinet, org: Annotated[str, Query()]) -> Service:
    if not (staff.admin or staff.org == org):
        raise Refused(403, "org", "Это не ваша служба")
    if org not in BY_ORG:  # админ завёл службу в кабинете, а оплату ей ещё не открыли
        raise Refused(404, "org", "Для этой службы оплата пока не открыта")
    return BY_ORG[org]


InService = Annotated[Service, Depends(_service)]


async def _member(email: str, request: Request) -> Staff:
    if not request.app.state.login_limit.allows(_who(request)):
        raise Refused(429, "code", "Слишком много попыток. Подождите несколько минут")
    staff = await auth.member(request.app.state.sessions, email.lower())
    if not staff:
        raise Refused(400, "email", "У этой почты нет доступа к кабинету. Проверьте адрес или попросите доступ")
    return staff


def _card(staff: Staff) -> dict[str, Any]:
    return {"email": staff.email, "name": staff.name, "org": staff.org, "admin": staff.admin}


@cabinet.post("/code")
async def staff_code(request: Request, who: StaffEmail) -> dict[str, Any]:
    staff = await _member(who.email, request)
    return await _send(request, "cabinet", "email", staff.email)


@cabinet.post("/login")
async def login(request: Request, who: StaffLogin) -> Response:
    staff = await _member(who.email, request)
    await _check(request, "cabinet", "email", staff.email, who.code)
    token = await auth.enter_cabinet(request.app.state.sessions, staff)
    response = JSONResponse(_card(staff))
    response.set_cookie(
        COOKIE, token, max_age=auth.STAFF_HOURS * 3600, httponly=True, secure=get_settings().https, samesite="lax"
    )
    return response


@cabinet.post("/logout")
async def logout(request: Request) -> Response:
    await auth.close(request.app.state.sessions, request.cookies.get(COOKIE))
    response = JSONResponse({})
    response.delete_cookie(COOKIE, httponly=True, secure=get_settings().https, samesite="lax")
    return response


@cabinet.get("/me")
async def who_am_i(staff: InCabinet) -> dict[str, Any]:
    return _card(staff)


def _colleague(row: Member) -> dict[str, Any]:
    return {
        "email": row.email, "name": row.name, "org": row.org,
        "invitedAt": _time(row.invited_at), "lastLoginAt": _time(row.last_login_at),
    }


def _not_demo() -> None:
    if auth.demo():
        raise Refused(409, "demo", "В демонстрации доступ есть у любой почты служб")


@cabinet.get("/staff", dependencies=[Depends(_not_demo)])
async def colleagues(request: Request, staff: InCabinet) -> dict[str, Any]:
    """Своя служба, а админу – все."""
    return {"items": [_colleague(row) for row in await auth.members(request.app.state.sessions, staff.org)]}


@cabinet.post("/staff", dependencies=[Depends(_not_demo)])
async def invite(request: Request, service: InService, staff: InCabinet, new: NewMember) -> dict[str, Any]:
    try:
        email = auth.address("email", new.email)
    except auth.BadAddress:
        raise Refused(400, "email", "Проверьте адрес почты") from None
    # Не у каждой службы своя почта, но чужую впускает только админ.
    if not staff.admin and email.rpartition("@")[2] != service.email_domain:
        raise Refused(
            400, "email", f"Сами вы можете пригласить только почту @{service.email_domain}. Другую добавит ElTolom"
        )
    try:
        row = await auth.invite(request.app.state.sessions, service.org, email, new.name)
    except auth.Taken:
        raise Refused(409, "email", "У этой почты уже есть доступ") from None
    return {**_colleague(row), "mailed": await courier.invite(email, service.title)}


@cabinet.post("/staff/remove", dependencies=[Depends(_not_demo)])
async def close_access(request: Request, service: InService, staff: InCabinet, who: StaffEmail) -> dict[str, Any]:
    email = who.email.lower()
    if email == staff.email:
        raise Refused(400, "email", "Себя удалить нельзя – попросите коллегу")
    if not await auth.remove(request.app.state.sessions, service.org, email):
        raise Refused(404, "email", "Такого сотрудника нет")
    return {}


def _link(org: str, link: Link | None) -> dict[str, Any]:
    if not link:
        return {
            "org": org, "status": "off", "bank": None, "shop": None, "test": None, "cabinetUrl": None,
            "connectedAt": None,
        }
    return {
        "org": org, "status": "on" if link.works else "lost", "bank": link.bank, "shop": link.shop, "test": link.test,
        "cabinetUrl": link.cabinet_url, "connectedAt": _time(link.connected_at),
    }


@cabinet.get("/eltolom")
async def link_state(request: Request, service: InService) -> dict[str, Any]:
    return _link(service.org, await links.check(request.app.state.sessions, request.app.state.gateway, service.org))


@cabinet.post("/eltolom/connect")
async def connect(request: Request, service: InService, staff: InCabinet) -> dict[str, str]:
    return {"url": await links.start(request.app.state.sessions, staff, service.org)}


@cabinet.get("/payments")
async def last_payments(request: Request, service: InService) -> dict[str, Any]:
    return {"items": [
        {
            "receiptNo": p.receipt_no, "account": p.account, "amount": p.tyiyn / 100, "status": shown(p),
            "reason": p.reason if p.status in ("paid", "check") else None,
            "test": p.test, "createdAt": _time(p.created_at), "paidAt": _time(p.paid_at),
        }
        for p in await request.app.state.payments.last(service.org)
    ]}


# ── шлюз ──────────────────────────────────────────────────────────────

gate = APIRouter()


@gate.get("/connect/return")
async def connected(request: Request, state: str = "", code: str | None = None) -> Response:
    staff = await auth.staff(request.app.state.sessions, request.cookies.get(COOKIE))
    org, result = await links.finish(request.app.state.sessions, request.app.state.gateway, staff, state, code)
    if result == "ok":
        request.app.state.payments.recheck(org)
    page = "/svc/pay" if not staff or not staff.admin else f"/adm/orgs/{org}" if org else "/adm/orgs"
    return RedirectResponse(f"{get_settings().public_url}/admin/#{page}?eltolom={result}", 303)


async def _raw(request: Request) -> bytes:
    return await request.body()


@gate.post("/api/eltolom/events/{org}")
async def on_event(
    request: Request, org: str, body: Annotated[bytes, Depends(_raw)],
    eltolom_nonce: Annotated[str, Header()] = "", eltolom_signature: Annotated[str, Header()] = "",
) -> Response:
    link = await links.sender(request.app.state.sessions, org, eltolom_nonce, body, eltolom_signature)
    if not link:
        return Response(status_code=401)
    event = json.loads(body)
    data = event["data"]
    async with request.app.state.sessions() as session:
        payment = await session.scalar(select(Payment).where(
            Payment.org == org, Payment.program_id == link.program_id, Payment.receipt_no == data["order_id"]
        ))
    if payment:
        attention = (event.get("attention") or {}).get("reason")
        if not await request.app.state.payments.heard(payment, event["event"], data, attention):
            return Response(status_code=503)  # шлюз пришлёт ещё раз
    else:
        log.warning("%s: уведомление о незнакомом платеже %s", org, data["order_id"])
    return Response(status_code=200)


@gate.get("/health")
async def health(request: Request) -> dict[str, str]:
    async with request.app.state.sessions() as session:
        await session.execute(text("select 1"))
    return {"status": "ok"}


# ── сборка ────────────────────────────────────────────────────────────

def _who(request: Request) -> str:
    return request.client.host if request.client else ""


class Pages(StaticFiles):
    """Собранные страницы. Браузер каждый раз сверяет, не вышла ли новая сборка."""

    async def get_response(self, path: str, scope: Any) -> Response:
        response = await super().get_response(path, scope)
        response.headers["Cache-Control"] = "no-cache"
        return response


def create_app(gateway_transport: httpx.AsyncBaseTransport | None = None) -> FastAPI:
    settings = get_settings()

    @asynccontextmanager
    async def life(app: FastAPI) -> AsyncIterator[None]:
        engine, app.state.sessions = await open_db(settings.data)
        app.state.gateway = Gateway(settings.gateway_url, gateway_transport)
        app.state.payments = Payments(app.state.sessions, app.state.gateway)
        # Мобильный оператор выпускает много людей с одного адреса, поэтому платежей можно больше.
        app.state.pay_limit, app.state.login_limit = Limiter(200, 600), Limiter(30, 600)
        app.state.code_limit, app.state.enter_limit = Limiter(60, 600), Limiter(200, 600)
        courier.sms_limit = Limiter(settings.sms_per_day, 24 * 3600)
        await auth.tidy(app.state.sessions)
        if auth.demo():
            log.warning("вход демонстрационный: код один на всех")
        else:
            log.info("вход настоящий, жителям открыт: %s", ", ".join(courier.methods()) or "никак")
        await links.forget_unreadable(app.state.sessions)
        await bills.seed_demo(app.state.sessions, on=bool(settings.demo_code))
        app.state.payments.recheck()
        yield
        await app.state.payments.close()
        await app.state.gateway.close()
        await engine.dispose()

    app = FastAPI(title="Приложение ElTolom", lifespan=life, docs_url=None, redoc_url=None, openapi_url=None)

    @app.exception_handler(Refused)
    async def refused(_: Request, error: Refused) -> Response:
        return JSONResponse(error.answer, error.status)

    @app.exception_handler(RequestValidationError)
    async def wrong(_: Request, error: RequestValidationError) -> Response:
        place = error.errors()[0]["loc"]
        if len(place) < 2 or not isinstance(place[-1], str):
            return JSONResponse({"field": "", "message": "Запрос не разобрать, нужен JSON"}, 400)
        return JSONResponse({"field": place[-1], "message": f"Проверьте поле {place[-1]}"}, 400)

    @app.exception_handler(HTTPException)
    async def nothing(request: Request, error: HTTPException) -> Response:
        if not request.url.path.startswith("/api/"):
            return await http_exception_handler(request, error)
        return JSONResponse({"field": "", "message": "Такого адреса нет"}, error.status_code, error.headers)

    @app.middleware("http")
    async def headers(request: Request, call_next: Any) -> Response:
        response = await call_next(request)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "same-origin"
        if request.url.path.startswith("/api/"):
            response.headers["Cache-Control"] = "no-store"
        return response

    for router in (pay, door, cabinet, gate):
        app.include_router(router)
    if settings.site:
        @app.get("/admin", include_in_schema=False)
        async def cabinet_page() -> Response:
            return RedirectResponse("/admin/")

        for path, folder in (("/admin", Path("admin")), ("/", Path("app"))):
            app.mount(path, Pages(directory=settings.site / folder, html=True))
    return app
