# MeasureKit

Независимое iOS-приложение для управления измерительными приборами Testo по Bluetooth Low Energy.
Чистая реализация: собственный код, собственный бренд, собственный дизайн, публично
задокументированный протокол обмена.

> **Статус: прототип.** Код протокола верифицирован по байтовым векторам и собирается
> в CI на macOS (swift test + неподписанный IPA), но **на реальном приборе ещё не
> проверялся**. Раздел «Что осталось проверить» в [Docs/RELEASE.md](Docs/RELEASE.md)
> описывает проверку на железе.
>
> **Текущее состояние, последняя сессия и следующий шаг:** [Docs/HANDOFF.md](Docs/HANDOFF.md).

## Зачем

Официальное приложение `testo Smart` отсутствует в российском App Store (запрос
`itunes.apple.com/lookup?id=1482139629&country=ru` возвращает `resultCount: 0`), поэтому парк
приборов Testo в России невозможно полноценно использовать. Проект делает то же самое
самостоятельно: сканирование, подключение, живой экран измерений, запись, экспорт в TJF и CSV.

## Юридическая основа

Приложение **не является** перепаковкой и не содержит кода Testo. Оно реализует протокол,
который Testo SE & Co. KGaA опубликовал для интеграторов:

| Источник | Лицензия | Что используется |
|---|---|---|
| [developers.testo.dev/gatt-integration](https://developers.testo.dev/gatt-integration/) | Apache 2.0 | GATT-профиль: сервис `FFF0`, характеристики `FFF1`/`FFF2`, формат кадра, CRC-16/MODBUS |
| [github.com/damtro/manifold-558s-ble](https://github.com/damtro/manifold-558s-ble) | MIT | Независимые заметки по протоколу testo 558s, откуда взяты опубликованные байтовые векторы |
| [github.com/testo/tjf](https://github.com/testo/tjf) | Apache 2.0 | Схема формата экспорта TJF |

Ни один файл оригинального приложения не декомпилируется в этот код, не копируется и не
переименовывается. Название, иконка, интерфейс и код — собственные. Подробности и границы
допустимого — в [Docs/LEGAL.md](Docs/LEGAL.md).

## Структура репозитория

```
measurekit/
├── Package.swift                    Swift Package: MeasureKitCore, MeasureKitBLE, MeasureKitProbes, тесты
├── Sources/
│   ├── MeasureKitCore/              Ядро протокола, не зависит от CoreBluetooth
│   │   ├── CRC16.swift              CRC-16/MODBUS
│   │   ├── TestoFrame.swift         Кадр, парсер, пересборка разорванных пакетов
│   │   ├── TestoProtocol.swift      Команды и последовательность handshake
│   │   ├── TestoMeasurement.swift   Декодер Measurement.Values, чтение свойств
│   │   ├── TestoChannel.swift       Каналы, величины, реестр профилей приборов
│   │   ├── TestoInstrument.swift    Идентификация прибора
│   │   ├── TestoSession.swift       Сессионный автомат: handshake → подписка → измерения
│   │   ├── ByteReader.swift         Чтение little-endian значений
│   │   ├── MeasurementRecording.swift  Записи и их хранение
│   │   ├── TJFExporter.swift        Экспорт в Testo JSON Format
│   │   └── CSVExporter.swift        Экспорт в CSV
│   ├── MeasureKitBLE/               CoreBluetooth-обёртка
│   │   ├── TestoBLETypes.swift      GATT-константы, найденные приборы, разрешения
│   │   ├── TestoBLECentral.swift    Сканирование и подключение
│   │   └── TestoBLETransport.swift  Работа с сервисом FFF0 и характеристиками
│   ├── MeasureKitProbes/            Несколько зондов одновременно
│   │   ├── ProbeConnection.swift    Ссылка, каналы, история и настройки одного зонда
│   │   └── ProbeManager.swift       Подключение, активный зонд, отключение
├── Tests/MeasureKitCoreTests/       Тесты на верифицированных байтовых векторах
├── Tests/MeasureKitProbesTests/     Два зонда через MockTransport
├── tools/
│   ├── protocol_verify.py           Референсная реализация протокола на Python + проверки
│   ├── decode_channelinfo.py        Декодер Measurement.Channels (из реверса)
│   ├── re/                          Инструменты разбора ELF/ARM64, которыми сделан реверс
│   └── make_icon.py                 Генератор иконки приложения
├── App/MeasureKitApp/               SwiftUI-приложение
├── project.yml                      XcodeGen-спецификация проекта
├── .github/workflows/ios.yml        Сборка и тесты на macOS-раннере
└── Docs/                            Документация
```

## Документация

| Документ | О чём |
|---|---|
| [Docs/PROTOCOL.md](Docs/PROTOCOL.md) | Формат кадра, CRC, команды, handshake, байтовые векторы |
| [Docs/RE_PROTOCOL.md](Docs/RE_PROTOCOL.md) | Реверс нативного слоя testo Smart: полная таблица типов SACP, CRC, свойства (исправляет названия команд в PROTOCOL.md) |
| [Docs/RE_PROPERTIES.md](Docs/RE_PROPERTIES.md) | Словарь строковых свойств SACP по библиотекам: имя, формат, GET/PUT |
| [Docs/RE_CHANNELS.md](Docs/RE_CHANNELS.md) | Каналы 55x: почему `channelId` не восстанавливается статически и что для этого нужно |
| [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md) | Слои, поток данных, точки расширения |
| [Docs/STAGE_B_CHANNEL_BINDING.md](Docs/STAGE_B_CHANNEL_BINDING.md) | Привязка каналов к зонду, запись и экспорт с нескольких зондов |
| [Docs/TWO_MACHINES.md](Docs/TWO_MACHINES.md) | Работа с проектом на двух машинах: GitHub как источник истины, Nextcloud как копия |
| [Docs/HANDOFF.md](Docs/HANDOFF.md) | Текущее состояние проекта и точка продолжения |
| [Docs/SESSIONS/](Docs/SESSIONS/) | Отчёты сессий: ключевые моменты, коммиты, CI и следующие шаги |
| [Docs/DEVICE_PROFILES.md](Docs/DEVICE_PROFILES.md) | Как заполнить таблицу каналов приборов |
| [Docs/TESTING.md](Docs/TESTING.md) | План проверки на реальном приборе |
| [Docs/LEGAL.md](Docs/LEGAL.md) | Правовая чистота, торговые марки, риски App Review |
| [Docs/RELEASE.md](Docs/RELEASE.md) | Что осталось до публикации в российском App Store |

## Сборка

Требуется macOS с Xcode 15+ и [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd measurekit
swift test                       # тесты ядра протокола
xcodegen generate                # создаст MeasureKit.xcodeproj
open MeasureKit.xcodeproj
```

Для CI (без подписи):

```bash
xcodebuild -project MeasureKit.xcodeproj -scheme MeasureKitApp \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

Подписанный `.ipa` собирается только с сертификатом разработчика и загружается через
App Store Connect — см. [Docs/RELEASE.md](Docs/RELEASE.md).

Для проверки на своём iPhone платный аккаунт не нужен: workflow собирает неподписанный
`MeasureKit-unsigned-<версия>-<build>.ipa` (сейчас `MeasureKit-unsigned-1.0.0-4.ipa`)
для устройства, а Sideloadly на Windows подписывает его вашим
Apple ID и ставит на телефон (сертификат живёт 7 дней) — подробности в разделе 7
[Docs/RELEASE.md](Docs/RELEASE.md).

## Проверка протокола без Swift

Референсная реализация на Python позволяет проверить формат кадра и CRC на любой машине:

```bash
python tools/protocol_verify.py
# RESULT: PASS - all checks green
```

Она пересобирает все пять опубликованных байтовых векторов побайтово, проверяет
round-trip разбора, отрицательные сценарии (битый CRC заголовка, битый CRC payload,
усечение) и декодирование `Measurement.Values`.

Экспорт в TJF проверяется отдельно — зеркальным скриптом, который строит тот же документ
и сверяет его с ограничениями публичной схемы `measurement-slim-v2.0.0.json`:

```bash
python tools/verify_tjf.py
# RESULT: PASS - the export document is schema conform
```

## Лицензия

Собственный код проекта — MIT (см. `LICENSE`). Протокол реализован по открытым
документациям Testo SE & Co. KGaA (Apache License 2.0) и независимым заметкам
(MIT). Товарный знак `testo` принадлежит Testo SE & Co. KGaA; проект не связан с Testo
и не использует её графические материалы.
