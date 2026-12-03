# Архитектура

## Слои

```
┌──────────────────────────────────────────────────────────────┐
│  App/MeasureKitApp          SwiftUI: экраны, навигация, состояние │
└───────────────┬──────────────────────────────────────────────┘
                │ AppModel (ObservableObject)
┌───────────────▼──────────────────────────────────────────────┐
│  MeasureKitBLE             CoreBluetooth: скан, коннект, GATT   │
└───────────────┬──────────────────────────────────────────────┘
                │ TestoTransport (протокол, приведённый к двум методам)
┌───────────────▼──────────────────────────────────────────────┐
│  MeasureKitCore   протокол, сессия, модель данных, экспорт      │
│                  (чистый Swift, без CoreBluetooth)              │
└──────────────────────────────────────────────────────────────┘
```

Граница между `MeasureKitBLE` и `MeasureKitCore` — это `TestoTransport`:

```swift
public protocol TestoTransport: AnyObject {
    var onStateChange: ((TestoConnectionState) -> Void)? { get set }
    var onData: (([UInt8]) -> Void)? { get set }
    func connect(to identifier: UUID)
    func disconnect()
    func send(_ bytes: [UInt8])
}
```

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
             живые значения в UI                    RecordingStore.append(...)
                                                                    │
                                                                    ▼
                                                     TJFExporter / CSVExporter
```

## Ключевые типы

| Тип | Модуль | Ответственность |
|---|---|---|
| `CRC16` | Core | Контрольная сумма CRC-16/MODBUS |
| `TestoFrame` | Core | Кадр протокола, сборка и разбор |
| `TestoFrameParser` | Core | Буферизация, пересборка разорванных пакетов |
| `TestoCommand` / `TestoHandshake` | Core | Коды команд и последовательности |
| `TestoMeasurementDecoder` | Core | Декодирование `Measurement.Values` |
| `TestoSession` | Core | Сессионный автомат, handshake, подписка |
| `TestoChannelRegistry` | Core | Имена и единицы каналов по моделям |
| `MeasurementRecording` / `RecordingStore` | Core | Записи измерений и их хранение |
| `TJFExporter` / `CSVExporter` | Core | Форматы выгрузки |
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
  тестовый таргет `MeasureKitCoreTests`.
* Внешних зависимостей нет — это осознанное решение: цепочка поставки приложения,
  которое обращается к оборудованию, должна быть минимальной.
