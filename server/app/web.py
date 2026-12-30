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

from app import bills, links
from app.config import get_settings
from app.db import Link, Payment, open_db
from app.gateway import Gateway
from app.payments import AnotherAmount, KeyTaken, NothingToPay, NotReady, OldAmount, Payments, shown
from app.security import SESSION_HOURS, Limiter, Staff
from app.services import ADMIN_DOMAIN, BY_DOMAIN, BY_ORG, BY_PROVIDER, SERVICES, Service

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


# ── кабинет служб ─────────────────────────────────────────────────────

def _own_page(request: Request) -> None:
    """Кнопки кабинета нажимают только с наших страниц: чужой сайт мог бы сделать это за сотрудника."""
    if request.method != "GET" and request.headers.get("origin") != _origin():
        raise Refused(403, "", "Запрос пришёл не со страницы кабинета")


def _origin() -> str:
    parts = urlsplit(get_settings().public_url)
    return f"{parts.scheme}://{parts.netloc}"


cabinet = APIRouter(prefix="/api/cabinet", dependencies=[Depends(_own_page)])


class Login(BaseModel):
    email: Text = Field(max_length=200)
    code: Text = Field(max_length=20)


def _staff(request: Request) -> Staff:
    staff = Staff.from_cookie(request.cookies.get(COOKIE))
    if not staff:
        raise Refused(401, "", "Войдите в кабинет ещё раз")
    return staff


def _service(staff: Annotated[Staff, Depends(_staff)], org: Annotated[str, Query()]) -> Service:
    if not (staff.admin or staff.org == org):
        raise Refused(403, "org", "Это не ваша служба")
    if org not in BY_ORG:  # админ завёл службу в кабинете, а оплату ей ещё не открыли
        raise Refused(404, "org", "Для этой службы оплата пока не открыта")
    return BY_ORG[org]


InService = Annotated[Service, Depends(_service)]


@cabinet.post("/login")
async def login(request: Request, who: Login) -> Response:
    demo_code = get_settings().demo_code
    if not demo_code:
        raise Refused(400, "code", "Вход пока закрыт")
    if not request.app.state.login_limit.allows(_who(request)):
        raise Refused(429, "code", "Слишком много попыток. Подождите несколько минут")
    email = who.email.lower()
    domain = email.rpartition("@")[2]
    if email.count("@") != 1 or (domain != ADMIN_DOMAIN and domain not in BY_DOMAIN):
        raise Refused(400, "email", "Такой службы нет. Проверьте почту")
    if who.code != demo_code:
        raise Refused(400, "code", "Код не подошёл")
    staff = Staff(email, None if domain == ADMIN_DOMAIN else BY_DOMAIN[domain].org)
    response = JSONResponse({"org": staff.org, "admin": staff.admin})
    response.set_cookie(
        COOKIE, staff.cookie(), max_age=SESSION_HOURS * 3600, httponly=True, secure=get_settings().https, samesite="lax"
    )
    return response


@cabinet.post("/logout")
async def logout() -> Response:
    response = JSONResponse({})
    response.delete_cookie(COOKIE, httponly=True, secure=get_settings().https, samesite="lax")
    return response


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
async def connect(request: Request, service: InService, staff: Annotated[Staff, Depends(_staff)]) -> dict[str, str]:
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
    staff = Staff.from_cookie(request.cookies.get(COOKIE))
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

    for router in (pay, cabinet, gate):
        app.include_router(router)
    if settings.site:
        @app.get("/admin", include_in_schema=False)
        async def cabinet_page() -> Response:
            return RedirectResponse("/admin/")

        for path, folder in (("/admin", Path("admin")), ("/", Path("app"))):
            app.mount(path, Pages(directory=settings.site / folder, html=True))
    return app
