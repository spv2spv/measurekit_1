# Handoff-бриф: этап B — привязка каналов к зонду

Документ для старта новой сессии. Раздел «Бриф» вставляется в первое сообщение
сессии целиком; остальное — подсказки для постановки этапа.

## Бриф

```text
Продолжаем MeasureKit (iOS/Swift, репозиторий C:\Users\spv.TESTO-RUS\Documents\MiniMaxCode\measurekit).
Этап: B — привязка каналов к зонду и запись с нескольких зондов.
Цель: запись, отчёт и экспорт больше не смешивают одинаковые каналы разных зондов.

Сделано раньше (этап A, коммиты 815a3c4, 7ed132a, e8699e6, fafd43a; CI run 47911103842 — success):
- таргет MeasureKitProbes: ProbeConnection/ProbeManager, несколько зондов одновременно;
- AppModel.connectedProbes/activeProbeID, published-свойства — зеркало активного зонда;
- Home/Devices/Live работают с несколькими зондами, 10 тестов через MockTransport зелёные;
- MeasurementConfiguration и ChannelPoint перенесены в пакет, CI собирает IPA;
- на реальных зондах этап A ещё не проверялся (одновременно 915i + 605i).

Что нужно (по порядку):
1. Написать Docs/STAGE_B_CHANNEL_BINDING.md и согласовать до кода:
   одна запись на зонд или одна мульти-запись; где живёт probeID (в TestoChannelReading
   или в составном ключе канала); как это ложится на TJF, где device один на документ.
2. Ядро: стабильный ключ канала с учётом зонда (probeID + channelId), не ломая декодер
   Measurement.Values и уже сохранённые записи.
3. MeasurementRecording/RecordingStore: append с нескольких зондов, обратная совместимость
   JSON, снапшот активной записи в фоне.
4. Экспорт TJF/CSV/PDF: канал с моделью и серийником зонда; отчёт не должен терять второй прибор.
5. UI: Live/Records показывают, с какого зонда канал; запись — какие зонды пишутся;
   поведение при отключении зонда во время записи.
6. Тесты: два зонда с одинаковым Temperature не сталкиваются; сохранение и чтение записи;
   экспорт; отключение одного зонда во время записи.
7. Проверка на железе: 915i + 605i одновременно (незакрытый критерий этапа A), затем
   запись с двух зондов.
8. Обновить Docs и дать отчёт: коммиты, прогон CI, что дальше, токены.

Ограничения: T3xx, логгеры, тепловизор, принтер, облако не трогаем; бренд Testo не используем;
существующие записи и схему TJF не ломать.

Проверки: python tools/preflight_ios.py перед каждым push; protocol_verify.py и verify_tjf.py
после правок ядра/экспорта; decode_channelinfo.py --selftest после декодера; один push на
логический шаг; CI на macOS (swift test + симулятор + неподписанный IPA).

Ключевые файлы: Sources/MeasureKitCore/{TestoMeasurement,MeasurementRecording,TJFExporter,CSVExporter}.swift,
Sources/MeasureKitProbes/{ProbeConnection,ProbeManager}.swift, App/MeasureKitApp/{AppModel,LiveMeasurementView,
RecordDetailView,RecordsView}.swift, App/MeasureKitApp/Support/PDFReport.swift, Tests/MeasureKitCoreTests/*.

Застрявший прогон 47899894970 в Actions остался после аварии GitHub — можно отменить вручную.
В конце: отчёт (коммиты, прогон CI, что дальше, токены).
```

## Почему именно эта привязка

`TestoPropertyChannel.id(for:)` — хеш имени свойства. У 915i и 605i обе температуры
приходят как `Temperature` и получают **один и тот же** `channelId`; `TestoChannelReading`
не знает зонда, а `MeasurementRecording` хранит один `instrument` на файл. Пока это не
исправлено, запись с двух зондов и TJF-экспорт смешают два прибора. Это и есть содержание
этапа B.

## Открытые вопросы для спеки

* Одна запись на зонд (проще для TJF: один `device` на документ) или одна мульти-запись
  с картой «канал → зонд» (удобнее для сводного отчёта)?
* Ключ канала: `probeID + channelId` в структуре чтения или отдельный `ChannelRef` в записи?
* Что делать со старыми `recordings.json`: читать как один зонд без probeID или мигрировать?
* Как показывать в отчёте два прибора: отдельные секции по зонду или общая таблица с колонкой?
