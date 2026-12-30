#!/bin/sh
# Копия базы за сегодня, хранится 14 дней. Ключи шлюза внутри зашифрованы: без APP_MASTER_KEY из .env они не откроются.
set -eu
umask 077
dir=/var/backups/eltolom-app; file=$dir/app-$(date +%F).db
mkdir -p "$dir"
cd /opt/eltolom-app/deploy
docker compose exec -T web python -c "
import sqlite3, sys
copy = sqlite3.connect(':memory:')
sqlite3.connect('/data/app.db').backup(copy)
sys.stdout.buffer.write(copy.serialize())" >"$file.part"
[ -s "$file.part" ]
mv "$file.part" "$file"
find "$dir" -name 'app-*.db' -mtime +14 -delete
