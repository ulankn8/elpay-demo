#!/bin/sh
# Поставить или обновить сервер приложения: deploy/install.sh <ssh-сервер> <адрес, например app.eltolom.kg>
# Сначала соберите страницы: deploy/site.sh. Ставит в /opt/eltolom-app, другие программы сервера не трогает.
# Блок из deploy/Caddyfile добавьте в Caddy сервера один раз, вручную.
set -eu
server=$1; site=${2:-}
cd "$(dirname "$0")/.."
[ -s site/app/main.dart.js ] && [ -s site/admin/main.dart.js ] || { echo "сначала deploy/site.sh"; exit 1; }
ssh "$server" 'mkdir -p /opt/eltolom-app && chmod 755 /opt/eltolom-app'
rsync -az --delete --exclude '/deploy/.env' --exclude '__pycache__' --include '/pyproject.toml' --include '/uv.lock' \
  --include '/app/***' --include '/deploy/***' --include '/site/***' --exclude '*' ./ "$server:/opt/eltolom-app/"
ssh "$server" "SITE='$site' sh -s" <<'REMOTE'
set -eu
cd /opt/eltolom-app/deploy
chmod -R a+rX ../site
docker compose build -q
if [ ! -f .env ]; then
  [ -n "$SITE" ] || { echo "для первой установки нужен адрес сайта"; exit 1; }
  (umask 077; key=$(docker run --rm eltolom-app python -m app key)
  printf '%s\nAPP_PUBLIC_URL=https://%s\nAPP_DEMO_CODE=4815\n' "$key" "$SITE" >.env)
fi
docker compose up -d --remove-orphans --wait
cat >/etc/cron.d/eltolom-app-backup <<'CRON'
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
50 20 * * * root /opt/eltolom-app/deploy/backup.sh 2>&1 | logger -t eltolom-app-backup
CRON
chmod 644 /etc/cron.d/eltolom-app-backup
docker compose ps --format '{{.Service}}: {{.Status}}'
REMOTE
