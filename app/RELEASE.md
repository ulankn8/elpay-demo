# Выпуск ElTolom в App Store и Google Play

Что уже сделано в коде и что остаётся сделать владельцу: ключи, аккаунты
магазинов, Firebase. Секреты в репозиторий не попадают никогда.

## 1. Android: ключ подписи

Google Play принимает только сборку, подписанную ключом владельца. Ключ создаётся
один раз; потеряете его — обновлять приложение в Play станет нельзя без
обращения в поддержку Google, поэтому файл и пароли храните в двух местах.

```bash
keytool -genkey -v -keystore ~/eltolom-upload.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias eltolom
```

Рядом с `android/` (то есть в `app/android/key.properties`) создайте файл:

```properties
storePassword=<пароль хранилища>
keyPassword=<пароль ключа>
keyAlias=eltolom
storeFile=/home/<вы>/eltolom-upload.jks
```

`key.properties` и `*.jks` уже в `.gitignore`. Без этого файла релиз подписывается
отладочным ключом — для проверки на телефоне хватит, для Play нет, и Gradle
печатает об этом предупреждение.

В Play Console включите **Play App Signing**: тогда этот ключ — только ключ
загрузки, и его утрату можно пережить.

## 2. Сборки

```bash
cd app
flutter build appbundle --release \
  --dart-define=API_BASE_URL="$API_BASE_URL" \
  --dart-define=USE_MOCK=false \
  --dart-define=PAYMENTS_ENABLED=true \
  --dart-define=REAL_AUTH_ENABLED=true
# → build/app/outputs/bundle/release/app-release.aab  (в Google Play)

flutter build apk --release          # APK для установки напрямую на телефон
flutter build ipa --release ...      # iOS, только на Mac с Xcode
```

`$API_BASE_URL` — переменная оболочки с адресом вашего боевого сервера, её задают
перед сборкой. Значения по умолчанию в коде нет намеренно: с `USE_MOCK=false` и без
адреса сборка останавливается с ошибкой, чтобы данные жителей не ушли на чужой
сервер. Демо (без флагов) адреса не требует.

Номер версии — строка `version:` в `pubspec.yaml` (`1.0.0+1`: число после `+`
растёт с каждой загрузкой в магазин).

## 3. iOS

Нужны Mac с Xcode, аккаунт Apple Developer ($99 в год) и Bundle ID
`kg.eltolom.app`. В Xcode (`ios/Runner.xcworkspace`) → Runner → Signing:
выбрать команду. Для push добавить capability **Push Notifications** и
**Background Modes → Remote notifications**.

Описания доступа уже в `Info.plist`: камера (QR с квитанции) и Face ID.
Без них Apple отклоняет сборку, а камера падает при первом открытии.

## 4. Push: подключить Firebase

В коде готов шов: `PushService` (`lib/core/push.dart`), регистрация телефона
на сервере после входа и снятие регистрации при выходе (`lib/state/push.dart`),
переход на экран по нажатию на уведомление. Сейчас работает `NoPushService`:
разрешение не спрашивается, ничего не отправляется.

Чтобы включить:

1. Создать проект в [Firebase Console](https://console.firebase.google.com),
   добавить приложения Android (`kg.eltolom.app`) и iOS (тот же Bundle ID).
2. Для iOS загрузить в Firebase ключ APNs (Apple Developer → Keys).
3. В `app/`: `dart pub global activate flutterfire_cli && flutterfire configure` —
   создаст `lib/firebase_options.dart` и файлы конфигурации платформ.
4. `flutter pub add firebase_core firebase_messaging`.
5. Написать `FirebasePushService implements PushService` (≈40 строк: `requestPermission`,
   `getToken`, `onMessageOpenedApp` → `PushMessage(link: data['link'])`) и подставить его
   одной строкой в `pushServiceProvider`. В `main()` — `Firebase.initializeApp(...)`.
6. На сервере — эндпоинты `POST /devices` и `DELETE /devices/{token}` (см. README)
   и отправка через Firebase Admin SDK с полем `data.link`, например `/notices`.

## 5. Что подготовить для карточки в магазинах

| Что | Где взять |
|---|---|
| Политика конфиденциальности (ссылка) | черновик: https://ulankn8.github.io/elpay-demo/privacy.html — заполнить поля в скобках, проверить юристом, разместить на своём домене |
| Иконка 512×512 (Play) и 1024×1024 (App Store) | `python3 tool/make_icons.py` уже кладёт 1024 в `ios/Runner/Assets.xcassets/AppIcon.appiconset/`; 512 — `web/icons/Icon-512.png` |
| Скриншоты | сделать на телефоне в демо-режиме: главная, оплата, история, QR |
| Анкета «Безопасность данных» (Play) и «Privacy Nutrition Label» (Apple) | таблица ниже |
| Тестовый аккаунт для проверяющих | в демо: любой номер, код 4815; в бою — выделенный номер с постоянным кодом |
| Возрастной рейтинг | финансовое приложение, без пользовательского контента |

### Безопасность данных — ответы для анкет

| Данные | Собираются | Передаются третьим лицам | Цель |
|---|---|---|---|
| Телефон, почта | да | SMS-сервису | вход |
| Имя, адрес | да | службам (только лицевой и адрес) | поиск счетов, отключения |
| История платежей | да | службам, платёжному партнёру | работа приложения |
| Данные карт | нет (вводятся у партнёра) | — | — |
| Идентификатор устройства (push-токен) | да | Google Firebase | уведомления |
| Биометрия | нет (проверяет телефон) | — | — |
| Местоположение, контакты, фото | нет | — | — |

Шифрование при передаче — да (HTTPS). Удаление аккаунта — в приложении.

## 6. Новая версия: как о ней узнают пользователи

Приложение при запуске (и при возврате, не чаще раза в полчаса) читает
файл версий — сейчас это `app-version.json` в корне репозитория, на сайте
https://ulankn8.github.io/elpay-demo/app-version.json. Адрес меняется флагом
`--dart-define=UPDATE_MANIFEST_URL=…`, когда появится свой сервер.

```json
{
  "latest": "1.1.0",
  "minSupported": "1.0.0",
  "stores": {"android": "https://play.google.com/store/apps/details?id=kg.eltolom.app",
             "ios": "https://apps.apple.com/kg/app/…"},
  "releases": [{"version": "1.1.0", "notes": {"ru": ["…"], "ky": ["…"]}}]
}
```

| Что в файле | Что видит человек |
|---|---|
| его версия ниже `latest` | плашка «Доступна версия 1.1.0» со списком изменений; «Позже» убирает её до следующей версии |
| его версия ниже `minSupported` | экран «Обновите ElTolom» — дальше приложение не пускает, даже без интернета (файл сохраняется) |
| он только что обновился | один раз карточка «Что нового в версии 1.1.0» |

Кнопка «Обновить» на Android ставит обновление прямо в приложении через
Google Play (если приложение установлено из Play), иначе открывает страницу
магазина из `stores`. Ссылку iOS впишите после первой публикации в App Store:
пока она пустая, на iPhone кнопке открывать нечего, и приложение просит
обновиться через App Store вручную.

Порядок выпуска:

1. Поднять `version:` в `app/pubspec.yaml` (`1.1.0+2`).
2. Собрать и загрузить в Google Play и App Store, дождаться публикации.
3. В `app-version.json` поменять `latest` и добавить описание в `releases`
   на двух языках, запушить. Раньше публикации в магазинах не надо: кнопка
   «Обновить» вела бы туда, где новой версии ещё нет.
4. `minSupported` поднимать, только когда старая версия действительно
   ломается (сервер изменил формат, нашли ошибку в платеже).

Кабинет служб обновляется сам: `tools/build_admin.sh` зашивает номер сборки
и кладёт `admin/build.json`; открытая вкладка раз в пять минут сверяет номер
и показывает «Вышла новая версия кабинета — Обновить страницу».

## 7. Проверка перед отправкой

- [ ] сборка на настоящем Android и iPhone: вход, оплата, QR камерой, Face ID / отпечаток, замок через минуту в фоне;
- [ ] кыргызский перевод проверен носителем языка (`docs/ky_review.xlsx`, см. ниже);
- [ ] заполнены и проверены юристом поля политики конфиденциальности;
- [ ] боевые `--dart-define` (не демо) в команде сборки.

### Перевод на проверку

```bash
python3 tool/l10n_review.py export docs/ky_review.xlsx   # отдать носителю языка
python3 tool/l10n_review.py apply  docs/ky_review.xlsx   # забрать исправления в код
```

Носитель заполняет колонку «Исправление» только там, где перевод неверен.
Строки с подстановками (`$n`, `${sum}`) скрипт не примет, если подстановка
потерялась, — он перечислит их, чтобы поправить руками.
