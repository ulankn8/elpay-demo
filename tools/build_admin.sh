#!/usr/bin/env bash
# Собирает кабинет служб и кладёт его в /admin рядом с витриной.
# Движок CanvasKit лежит рядом, без CDN: кабинет открывается и там,
# где gstatic.com недоступен. Варианты движка для --wasm не нужны — их убираем.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLUTTER="${FLUTTER:-flutter}"
# Номер сборки: по нему открытая вкладка кабинета узнаёт, что вышла новая
# версия (build.json рядом), и им же сбивается кэш браузера на main.dart.js.
BUILD_ID="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo local)-$(date -u +%Y%m%d%H%M%S)"
cd "$ROOT/app"
"$FLUTTER" build web --release -t lib/admin/main_admin.dart \
  --base-href /elpay-demo/admin/ --no-web-resources-cdn --no-wasm-dry-run \
  --dart-define=BUILD_ID="$BUILD_ID" \
  -o build/web_admin_pub
rm -rf "$ROOT/admin"
cp -r build/web_admin_pub "$ROOT/admin"
cd "$ROOT/admin"
rm -rf .last_build_id canvaskit/webparagraph canvaskit/wimp.* canvaskit/skwasm* canvaskit/*.symbols canvaskit/chromium/*.symbols
BUILD_ID="$BUILD_ID" python3 - <<'PY'
import json, os
build = os.environ['BUILD_ID']
# Новый адрес кода у каждой сборки: после «Обновить страницу» браузер не
# возьмёт старый main.dart.js из кэша (GitHub Pages держит файлы до 10 минут).
b = open('flutter_bootstrap.js', encoding='utf-8').read()
assert '"mainJsPath":"main.dart.js"' in b, 'формат flutter_bootstrap.js изменился'
b = b.replace('"mainJsPath":"main.dart.js"', '"mainJsPath":"main.dart.js?v=%s"' % build)
open('flutter_bootstrap.js', 'w', encoding='utf-8').write(b)
json.dump({'build': build}, open('build.json', 'w'))
s = open('index.html', encoding='utf-8').read()
s = s.replace('<title>ElTolom</title>', '<title>Кабинет служб ElTolom</title>')
s = s.replace('src="flutter_bootstrap.js"', 'src="flutter_bootstrap.js?v=%s"' % build)
s = s.replace('content="ElTolom — коммунальные платежи, садик и школа, билеты"',
              'content="Кабинет служб ElTolom: абоненты из 1С, начисления, оплаты и реестр"')
s = s.replace('<meta name="apple-mobile-web-app-title" content="ElTolom">',
              '<meta name="apple-mobile-web-app-title" content="Кабинет ElTolom">')
open('index.html', 'w', encoding='utf-8').write(s)
m = json.load(open('manifest.json', encoding='utf-8'))
m.update(name='Кабинет служб ElTolom', short_name='Кабинет ElTolom', orientation='any',
         description='Кабинет служб ElTolom: абоненты из 1С, начисления, оплаты и реестр')
json.dump(m, open('manifest.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=4)
PY
du -sh "$ROOT/admin"
echo "сборка $BUILD_ID"
