# Архитектура

## Слои

```
┌──────────────────────────────────────────────────────────────┐
│  App/MeasureKitApp          SwiftUI: экраны, навигация, состояние │
└───────┬───────────────────────────────┬──────────────────────┘
        │ AppModel (ObservableObject)   │ TestoBLECentral
┌───────▼──────────────────────┐        │
│  MeasureKitProbes            │        │
│  ProbeManager/ProbeConnection│        │
│  несколько зондов сразу      │        │
└───────┬──────────────────────┘        │
        │ TestoTransport               │
┌───────▼──────────────────────┐ ┌──────▼───────────────────────┐
│  MeasureKitCore              │ │  MeasureKitBLE               │
│  протокол, сессия, данные    │ │  CoreBluetooth: скан, GATT   │
└──────────────────────────────┘ └──────────────────────────────┘
```

`MeasureKitProbes` знает и про `TestoSession` из ядра, и про найденный прибор
(`TestoBLEDevice`) из BLE-слоя: он держит по одному `ProbeConnection` на зонд, а
`AppModel` читает из него активный зонд.

Граница между `MeasureKitBLE` и `MeasureKitCore` — это `TestoTransport`:

```swift
public protocol TestoTransport: AnyObject {
    var identifier: UUID { get }
    var onStateChange: ((TestoConnectionState) -> Void)? { get set }
    var onData: (([UInt8]) -> Void)? { get set }
    func connect(to identifier: UUID)
    func disconnect()
    func send(_ bytes: [UInt8])
}
```

По `identifier` менеджер находит `ProbeConnection`, которому принадлежит
подключённый транспорт, поэтому колбэки одного зонда не попадают в другой.

Благодаря этому ядро протокола тестируется без радиомодуля и без прибора: в тестах
используется `MockTransport`, который имитирует приём и фиксирует отправленные байты.

## Поток данных

```
BLE-нотификация (FFF2)
  → TestoBLETransport.onData
  → TestoSession.handle(bytes)
  → TestoFrameParser.consume  ──► кадр целиком? да ──► TestoFrame
       │                                        │
       │ битый CRC                              │ cmd == 0x10
       ▼                                        ▼
   onProtocolError                  TestoMeasurementDecoder.decodeValues
                                                │
                                                ▼
                                     onMeasurement(set, Date)
                                                │
                        ┌───────────────────────┴───────────────────────┐
                        ▼                                               ▼
             живые значения в UI               RecordingStore.append(readings, probeID:)
                                                                    │
                                                                    ▼
                                              ChannelKey(probeID, channelId)
                                                                    │
                                                                    ▼
                                   TJFExporter.exportFiles / CSVExporter / PDFReport
```

С этапа B один кадр всегда принадлежит одному зонду: `MeasurementSample` хранит
`probeID`, а канал адресуется ключом `ChannelKey(probeID:channelId:)`. Поэтому
одинаковые `Temperature` у 915i и 605i — это два разных канала, а TJF пишется
отдельным документом на каждый зонд (в схеме один `device` на документ).

Кадры от `TestoBLETransport` попадают в `TestoSession` своего зонда:
`ProbeManager` создаёт сессию на каждый транспорт и направляет её колбэки в
соответствующий `ProbeConnection`, поэтому измерение одного зонда не меняет
каналы и историю другого.

## Ключевые типы

| Тип | Модуль | Ответственность |
|---|---|---|
| `CRC16` | Core | Контрольная сумма CRC-16/MODBUS |
| `TestoFrame` | Core | Кадр протокола, сборка и разбор |
| `TestoFrameParser` | Core | Буферизация, пересборка разорванных пакетов |
| `TestoCommand` / `TestoHandshake` | Core | Коды команд и последовательности |
| `TestoMeasurementDecoder` | Core | Декодирование `Measurement.Values` |
| `TestoSession` | Core | Сессионный автомат, handshake, подписка |
| `ProbeConnection` | Probes | Ссылка, сессия, каналы, история и настройки одного зонда |
| `ProbeManager` | Probes | Несколько зондов сразу, активный зонд, подключение и отключение |
| `TestoChannelRegistry` | Core | Имена и единицы каналов по моделям |
| `ProbeIdentity` / `ChannelKey` | Core | Зонд в записи и стабильный ключ канала `probeID + channelId` |
| `MeasurementRecording` / `RecordingStore` | Core | Записи измерений (несколько зондов) и их хранение |
| `RecordingSession` | Core | Одна запись на несколько зондов, отключение участника |
| `RecordingStatistics` | Core | Статистика по ключу канала, без смешивания зондов |
| `TJFExporter` / `CSVExporter` | Core | Форматы выгрузки; TJF — документ на зонд |
| `TestoBLECentral` | BLE | `CBCentralManager`, скан, подключение |
| `TestoBLETransport` | BLE | Сервис `FFF0`, характеристики `FFF1`/`FFF2` |
| `AppModel` | App | Сведение состояния BLE, сессии и хранилища |

## Точки расширения

* **Новые приборы.** Добавляются в `device-profiles.json` (см. [DEVICE_PROFILES.md](DEVICE_PROFILES.md));
  код не меняется.
* **Новые свойства.** `TestoSession.readProperty(_:)` уже есть; нужен только декодер
  значения конкретного типа.
* **Облачные функции.** Smart Connect API Testo покрывает только стационарные логгеры
  (https://developers.testo.dev/smart-connect-api/faq/). Для портативных приборов и Smart Probes
  облачного API нет — интеграция проектируется как отдельный слой над `MeasureKitCore`,
  не как часть протокола.
* **DaaS.** Официальный SDK Testo (`developers.testo.dev/daas`, версия 1.2.0+303) выдаётся
  по запросу на `info@testo.solutions`; он работает и на iOS, и на Android и может
  использоваться параллельно с BLE-частью.

## Хранение данных

* Записи измерений — JSON в `Application Support`, файл создаётся приложением.
* Таблица каналов — `device-profiles.json` в бандле, только на чтение.
* Никаких сетевых обращений и аналитики: приложение не собирает и никуда не отправляет
  пользовательские данные.

## Совместимость

* iOS 17+, SwiftUI, `CoreBluetooth`.
* Swift Package Manager: `MeasureKitCore` (iOS 17 / macOS 14), `MeasureKitBLE`,
  `MeasureKitProbes`; тестовые таргеты `MeasureKitCoreTests` и
  `MeasureKitProbesTests` (два зонда через `MockTransport`).
* Внешних зависимостей нет — это осознанное решение: цепочка поставки приложения,
  которое обращается к оборудованию, должна быть минимальной.
