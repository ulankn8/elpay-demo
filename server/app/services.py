"""Службы пилота. Как добавить новую: README.md, раздел «Службы»."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Service:
    org: str  # код в кабинете служб: lib/admin/data/fixtures.dart
    provider_id: str  # код в каталоге приложения: lib/data/demo_data.dart
    title: str
    email_domain: str


SERVICES = (
    Service("ovk", "p-water", "Ошводоканал", "oshvodokanal.kg"),
    Service("ose", "p-power", "Ошэлектро", "oshelectro.kg"),
    Service("tzl", "p-trash", "Ош-Тазалык", "osh-tazalyk.kg"),
    Service("gas", "p-gas", "Газпром Кыргызстан, Ош", "gazprom.kg"),
    Service("saima", "p-saima", "Сайма Телеком", "saima.kg"),
    Service("kid14", "p-kid", "Детский сад №14 «Балапан»", "balapan14.kg"),
    # Своего кода в каталоге у неё ещё нет: «p-school» там школа №29, и платить за неё пятой нельзя.
    Service("sch5", "p-school-5", "Школа-гимназия №5", "gimnaziya5.kg"),
)
ADMIN_DOMAIN = "eltolom.example"

BY_ORG = {s.org: s for s in SERVICES}
BY_PROVIDER = {s.provider_id: s for s in SERVICES}
BY_DOMAIN = {s.email_domain: s for s in SERVICES}
