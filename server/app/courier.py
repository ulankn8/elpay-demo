"""Чем доставляем код входа: письмом или SMS."""

from __future__ import annotations

import asyncio
import logging
import smtplib
import ssl
from collections.abc import Awaitable, Callable
from email.message import EmailMessage

from app.config import get_settings
from app.security import Limiter

log = logging.getLogger("app.courier")

# Поставщика SMS ещё нет. Появится – присвойте сюда функцию (номер вида +996555123456, текст):
# вход по телефону откроется сам, больше ничего менять не нужно.
send_sms: Callable[[str, str], Awaitable[None]] | None = None
sms_limit = Limiter(500, 24 * 3600)  # настоящее число – APP_SMS_PER_DAY, ставит web.py


class NotSent(Exception):
    """Письмо или SMS не ушли."""


def methods() -> list[str]:
    """Как житель может войти прямо сейчас."""
    return [*(["phone"] if send_sms else []), *(["email"] if get_settings().smtp_host else [])]


async def deliver(method: str, to: str, code: str) -> None:
    if method not in methods():
        raise NotSent
    if method == "phone" and not sms_limit.allows("all"):
        log.error("исчерпан дневной потолок SMS: APP_SMS_PER_DAY")
        raise NotSent
    try:
        if method == "phone" and send_sms:
            await send_sms(to, f"ElTolom: код {code}. Никому его не сообщайте.")
        else:
            await asyncio.to_thread(
                _mail, to, f"{code} – код входа ElTolom",
                f"Ваш код входа в ElTolom: {code}\n\nОн действует 10 минут. Никому его не сообщайте.\n"
                "Если вы не входили, просто удалите это письмо.",
            )
    except Exception as error:
        # Без адреса и текста: в журнале не место ни кодам, ни личным данным.
        log.error("код не ушёл (%s): %s", method, type(error).__name__)
        raise NotSent from None


async def invite(to: str, service: str) -> bool:
    """Письмо новому сотруднику. Доступ уже открыт, поэтому сбой почты его не отменяет."""
    try:
        await asyncio.to_thread(
            _mail, to, f"Вам открыт кабинет ElTolom: {service}",
            f"Вам открыли кабинет службы «{service}» в ElTolom.\n\nВойдите по этой почте, код придёт письмом:\n"
            f"{get_settings().public_url}/admin/",
        )
    except Exception as error:
        log.error("приглашение не ушло: %s", type(error).__name__)
        return False
    return True


def _mail(to: str, subject: str, text: str) -> None:
    settings = get_settings()
    letter = EmailMessage()
    letter["Subject"] = subject
    letter["From"], letter["To"] = settings.mail_from or settings.smtp_user, to
    letter.set_content(text)
    where = settings.smtp_host, settings.smtp_port
    # Сам smtplib чужой сертификат принял бы молча и отдал бы ему пароль ящика.
    trusted = ssl.create_default_context()
    with (
        smtplib.SMTP_SSL(*where, timeout=15, context=trusted)
        if settings.smtp_port == 465
        else smtplib.SMTP(*where, timeout=15)
    ) as smtp:
        # Без шифрования – только на своём компьютере, при разработке.
        if settings.smtp_port != 465 and settings.smtp_host not in ("127.0.0.1", "localhost"):
            smtp.starttls(context=trusted)
        if settings.smtp_user:
            smtp.login(settings.smtp_user, settings.smtp_password.get_secret_value())
        smtp.send_message(letter)
