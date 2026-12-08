# Публикация: чек-лист

Текущее состояние: ядро и приложение собираются в CI на macOS (swift test зелёный,
неподписанный `MeasureKit-unsigned-<версия>-<build>.ipa` выкладывается артефактом
прогона), приложение
**не запускалось на устройстве**, прибор **не проверялся**. Ниже — что нужно сделать
по порядку.

## 1. Организационные блокеры

| Вопрос | Состояние | Что нужно |
|---|---|---|
| Аккаунт разработчика Apple | Регистрация из РФ не работает: заказы на $99 не списываются, аккаунт остаётся в статусе Pending | Организация-резидент другой юрисдикции либо Apple Account другого региона с рабочей картой. Проверить в App Store Connect, доступна ли витрина РФ для такого аккаунта |
| Обработка платежей в РФ | С 1 апреля 2026 Apple прекратила обработку платежей для российских аккаунтов | Учесть при выборе юрисдикции аккаунта |
| Название и бренд | Рабочее имя `MeasureKit`, bundle id `com.example.measurekit` | Придумать собственное имя, проверить занятость в App Store, зарегистрировать bundle id, нарисовать иконку |
| DaaS SDK | Выдаётся по запросу | Написать на `info@testo.solutions`: совместимость, запрос GATT-профиля/activation key, запрос DaaS SDK |

## 2. Сборка на macOS

```bash
cd measurekit
swift test                                   # тесты ядра
brew install xcodegen
xcodegen generate
open MeasureKit.xcodeproj
```

Цели: iPhone с iOS 17+, iPad (универсальная приложка).

Ожидаемые точки сбоя при первой сборке — их нужно пройти и починить:

1. Конфигурацию перед push проверяет `python3 tools/preflight_ios.py`: он ловит
   недопустимый `SWIFT_VERSION` (Xcode принимает только 4.0/4.2/5.0/6.0),
   расхождение `PRODUCT_NAME` с путём артефакта в workflow, отсутствующие
   каталоги исходников и обязательные ключи `Info.plist`. Тот же шаг включён
   в оба джоба CI.
2. `Info.plist` — ключи `NSBluetoothAlwaysUsageDescription` и
   `UIRequiredDeviceCapabilities` обязательны, иначе приложение не увидит приборы.
3. `TestoBLETransport` пишет в `FFF1`; на части приборов характеристика не имеет
   `write`, а только `writeWithoutResponse` — код уже выбирает тип записи по свойствам
   характеристики, но это нужно проверить на железе.
4. CoreBluetooth требует, чтобы `CBCentralManager` жил дольше подписки; в приложении он
   принадлежит `AppModel`.

## 3. Проверка на реальном приборе

Подробный план — в [TESTING.md](TESTING.md). Кратко:

1. Включить прибор, подтвердить, что он виден как BLE-периферия (`0000FFF0`).
2. Проверить, что handshake (`56`, `20`, `11`) принимается и прибор начинает слать
   `Measurement.Values`.
3. Сверить значения с показаниями на дисплее прибора.
4. Заполнить `device-profiles.json` (см. [DEVICE_PROFILES.md](DEVICE_PROFILES.md)), чтобы
   каналы получили названия и единицы измерения.
5. Проверить запись, экспорт TJF и CSV, открытие TJF в стороннем инструменте.

## 4. Сборка `.ipa`

Только на macOS с сертификатом:

```bash
xcodebuild -project MeasureKit.xcodeproj -scheme MeasureKitApp \
  -configuration Release -archive -archivePath build/MeasureKit.xcarchive \
  DEVELOPMENT_TEAM=<TeamID> CODE_SIGN_STYLE=Automatic

xcodebuild -exportArchive -archivePath build/MeasureKit.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath build/ipa
```

`ExportOptions.plist` (нужны Team ID и ID приложения):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>TEAMID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
</dict></plist>
```

## 5. App Store Connect

1. Создать запись приложения: название, подзаголовок, категория «Инструменты».
2. Описание — без упоминаний «testo Smart»; указать, что приложение независимое.
3. Keywords: `bluetooth, thermo, hygrometer, manometer, pressure, temperature, testo`.
4. Скриншоты iPhone и iPad (6,7" и 12,9"), иконка 1024×1024 (генерируется
   `tools/make_icon.py`).
5. Privacy Nutrition Labels: приложение не собирает данные → «No data collected».
6. Экспорт Compliance: используется Bluetooth, но приложение не зашифровано
   (HTTPS не используется) → ответ «No» на оба пункта об encryption.
7. Возрастная категория: 4+.
8. Review notes: указать, что для проверки нужен физический прибор Testo, и приложить
   короткую инструкцию (это ускоряет одобрение, а не замедляет).

## 6. Доставка пользователям с разными Apple ID

Оригинальное приложение отсутствует в российской витрине, поэтому «просто установить
из App Store» для части пользователей не сработает. Варианты:

| Способ | Когда подходит |
|---|---|
| Публикация в российском App Store | Основной сценарий; требует, чтобы витрина РФ была доступна для аккаунта разработчика |
| TestFlight | Рассылка по email; лимит 10 000, сборка доступна 90 дней. Удобно для первых 10–20 пользователей парка |
| Персональная установка (Apple Configurator 2, `ipatool`) | Устройства спарены с конкретным Apple ID; пакет подписывается ad-hoc. Требует установки драйверов Apple Mobile Device на Windows |
| MDM / Apple Business Manager | Парк устройств у компании; массовая установка без витрины |

Учтите: установка вручную через `ipatool` требует, чтобы устройство было спарено с тем
Apple ID, на котором приложение доступно. Для российского аккаунта приложение в витрине
отсутствует — поэтому ручная установка решается либо публикацией в RU-витрине, либо
устройствами с нероссийским регионом.

## 7. Проверка на iPhone без платного аккаунта разработчика

Apple разрешает подписывать приложения для личного тестирования по обычному Apple ID —
бесплатной «Personal Team». Это не аккаунт разработчика: нет доступа к App Store Connect,
нет TestFlight, но приложение ставится на собственный iPhone.

| Ограничение | Значение |
|---|---|
| Срок действия сертификата | 7 дней для iOS. Приложение перестаёт запускаться — нужно переподписать и поставить заново |
| Количество приложений | до 3 одновременно подписанных приложений на iOS |
| Регистрация идентификаторов | до 10 новых App ID за 7 дней, до 100 устройств за 7 дней |
| Возможности | без push-уведомлений, App Groups, iCloud и Keychain-доступа между приложениями |
| Куда ставится | только через Xcode или через инструмент, который повторяет его логику (Sideloadly, AppSync) |

**Путь A — Mac с Xcode (самый простой)**

1. Xcode → Settings → Accounts → Add Apple ID → войти обычным Apple ID, в списке появится
   «Personal Team» с выданным Team ID.
2. В проекте: target `MeasureKitApp` → Signing & Capabilities → Team: Personal Team →
   Bundle Identifier: `com.example.measurekit` → «Automatically manage signing».
3. Подключить iPhone по USB, разблокировать, нажать «Trust this computer».
4. На iPhone включить Developer Mode: Settings → Privacy & Security → Developer Mode.
5. Выбрать iPhone как destination и нажать Run. Xcode соберёт, подпишет, поставит и запустит.

**Путь B — без своего Mac: сборка в CI + установка с Windows**

1. Залить репозиторий в GitHub и запустить workflow `iOS`. Он соберёт приложение для
   устройства (`iphoneos`, Release) без подписи и упакует его в
   `MeasureKit-unsigned-<версия>-<build>.ipa` — этот артефакт и есть готовая к
   установке заготовка.
2. На Windows поставить Sideloadly (https://sideloadly.io) или AppSync.
3. Подключить iPhone по USB, разблокировать, в Sideloadly перетащить
   `MeasureKit-unsigned-<версия>-<build>.ipa`,
   ввести Apple ID и нажать Start. Инструмент сам выпустит сертификат на 7 дней, соберёт
   профиль с UDID устройства и поставит приложение.
4. Раз в 7 дней повторять шаг 3 — приложение без переподписи не запустится.

Свои приложения шифровать не нужно, поэтому FairPlay не мешает: артефакт CI не зашифрован
и подписывается на стороне Windows.

## 8. Что должно быть готово к отправке

- [ ] `swift test` зелёный на macOS
- [ ] Приложение собрано и установлено на iPhone
- [ ] Проверено чтение измерений с реального прибора
- [ ] `device-profiles.json` заполнен под реальные модели парка
- [ ] Имя, иконка, bundle id, скриншоты — свои
- [ ] Описание не содержит названий и графики Testo
- [ ] Privacy-ответы заполнены
- [ ] Указана ссылка на политику конфиденциальности (нужен сайт — можно простой
      статический с контактами)
- [ ] Тестовый прогон в TestFlight с реальным прибором
