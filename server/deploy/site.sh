#!/bin/sh
# Собрать страницы для сервера: приложение жителей и кабинет служб. FLUTTER=/путь/flutter deploy/site.sh
# Счета в приложении демонстрационные, оплата идёт через сервер.
set -eu
cd "$(dirname "$0")/../../app"
flutter=${FLUTTER:-flutter}; site=../server/site
build=$(git rev-parse --short HEAD)-$(date -u +%Y%m%d%H%M%S)
rm -rf "$site"; mkdir -p "$site"
"$flutter" build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href / \
  --dart-define=API_BASE_URL=/api --dart-define=PAYMENTS_ENABLED=true -o "$site/app"
"$flutter" build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href /admin/ -t lib/admin/main_admin.dart \
  --dart-define=API_BASE_URL=/api --dart-define=BUILD_ID="$build" -o "$site/admin"
printf '{"build": "%s"}' "$build" >"$site/admin/build.json"
# Те же правки, что в tools/build_admin.sh: своё имя на экране телефона, и таблицы можно повернуть.
python3 -I - "$site/admin" <<'PY'
import json, pathlib, sys
root, about = pathlib.Path(sys.argv[1]), "Кабинет служб ElTolom: абоненты из 1С, начисления, оплаты и реестр"
page = (root / "index.html").read_text(encoding="utf-8")
for old, new in (
    ("<title>ElTolom</title>", "<title>Кабинет служб ElTolom</title>"),
    ('content="ElTolom — коммунальные платежи, садик и школа, билеты"', f'content="{about}"'),
    ('<meta name="apple-mobile-web-app-title" content="ElTolom">', '<meta name="apple-mobile-web-app-title" content="Кабинет ElTolom">'),
):
    if page.count(old) != 1:
        sys.exit(f"index.html изменился, не нашлось: {old}")
    page = page.replace(old, new)
(root / "index.html").write_text(page, encoding="utf-8")
manifest = json.loads((root / "manifest.json").read_text(encoding="utf-8"))
manifest |= {"name": "Кабинет служб ElTolom", "short_name": "Кабинет ElTolom", "description": about, "orientation": "any"}
(root / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=4), encoding="utf-8")
PY
for page in app admin; do
  (cd "$site/$page" && rm -rf .last_build_id canvaskit/webparagraph canvaskit/wimp.* canvaskit/skwasm* \
    canvaskit/*.symbols canvaskit/chromium/*.symbols)
done
du -sh "$site"
