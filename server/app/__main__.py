from __future__ import annotations

import argparse
import logging
import os

import uvicorn
from cryptography.fernet import Fernet


def main() -> None:
    parser = argparse.ArgumentParser(prog="python -m app")
    parser.add_argument("what", nargs="?", choices=["run", "key"], default="run")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=18100)
    args = parser.parse_args()
    if args.what == "key":
        print(f"APP_MASTER_KEY={Fernet.generate_key().decode()}")
        return
    os.umask(0o077)
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)
    # Один процесс: счётчики попыток и начатые платежи живут в памяти.
    # Адреса запросов в журнал не пишем: в них ключи платежей.
    uvicorn.run(
        "app.web:create_app", factory=True, host=args.host, port=args.port,
        forwarded_allow_ips="*", access_log=False,
    )


main()
