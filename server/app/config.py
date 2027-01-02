from __future__ import annotations

from functools import lru_cache
from pathlib import Path

from pydantic import SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="APP_", env_file=".env", extra="ignore")

    public_url: str = "http://127.0.0.1:18100"
    gateway_url: str = "https://eltolom.kg"
    master_key: SecretStr
    data: Path = Path("data")
    site: Path | None = None
    demo_code: str = ""
    admins: str = ""  # почты админов ElTolom через запятую
    smtp_host: str = ""
    smtp_port: int = 465
    smtp_user: str = ""
    smtp_password: SecretStr = SecretStr("")
    mail_from: str = ""
    sms_per_day: int = 500  # потолок на случай, если SMS начнут заказывать роботы

    @field_validator("public_url", "gateway_url")
    @classmethod
    def _no_slash(cls, value: str) -> str:
        return value.rstrip("/")

    @property
    def admin_emails(self) -> set[str]:
        return {email.strip().lower() for email in self.admins.split(",") if email.strip()}

    @property
    def https(self) -> bool:
        return self.public_url.startswith("https://")


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]
