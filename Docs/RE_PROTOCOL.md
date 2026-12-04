# Реверс протокола testo Smart: что вскрыто в бинарнике

Документ — результат статического разбора нативного слоя `testo Smart 32.1.8.108231`
(APK из `apk_analysis`, только arm64-v8a). Это не пересказ публичных заметок: все
утверждения ниже подтверждены символами, строками и дизассемблером конкретных
библиотек. Файл дополняет [PROTOCOL.md](PROTOCOL.md) и исправляет часть его
формулировок.

## 0. Что и как разбиралось

* Источник: `apk_analysis/xapk/config.arm64_v8a.apk`, 275 библиотек; извлечены 84
  (`libdevicecom_*`, `libclimate*`, `libcore_*`, `libembedded_*`, `libsmartprobesappgen2_bl`).
* iOS-`.ipa` рядом (`testo-Smart-32.1.8.ipa`) для этого не понадобился: его главный
  бинарник — App Store-сборка с FairPlay (`LC_ENCRYPTION_INFO_64`, `cryptid = 1`,
  зашифровано 145 МБ `__TEXT`), а вся логика протокола — тот же C++/Qt код, что и
  в Android-сборке.
* Инструменты: разбор `.dynsym`/`.rela.dyn`, резолв GOT-слотов, дизассемблер
  ARM64 (capstone). Скрипты лежат в [tools/re](../tools/re/README.md) — ими можно
  повторить каждую цифру ниже.

Ключевые библиотеки:

| Библиотека | Роль |
|---|---|
| `libcore_protocol_1_1.so` | SACP: заголовок, типы сообщений, клиент/сервер |
| `libcore_checksum_1_1.so` | `calcCrc16`, `checkCrc16` |
| `libcore_socket_bluetooth_1_1.so` | GATT-сервис `FFF0`, UUID-константы |
| `libdevicecom_core_1_1.so` | адаптеры `DeviceComAdapterSacp`, `Protocol`/`ProtocolSmartsensor` |
| `libdevicecom_t55x_1_1.so` | приборы 550s/557s/558s |
| `libembedded_measurement_1_1.so` | `SacpBoard_*` — доступ к измерениям зонда |
| `libclimatecommon_bl.so` | справочники величин, единиц (TJF `UNIT_*`), моделей |

## 1. Транспорт

Сервис `FFF0`, запись — `FFF1`, уведомления — `FFF2`. В
`libcore_socket_bluetooth_1_1.so` это закреплено константами класса
`testo::SocketServerBluetooth`:

```
UUID_SACP_SERVICE               (0x508c0, .bss)
UUID_SACP_WRITE_CHARACTERISTIC  (0x508d0)
UUID_SACP_NOTIFY_CHARACTERISTIC (0x508e0)
```

Протокол поверх этого сервиса называется **SACP** (`testo::exp::sacp`) — тот же
самый, что вскрыт на Saveris (см. `Saveris2_STATUS.md` в родительской папке).
Это объясняет, почему кадры 558s и сервисного зонда совпадают.

## 2. Кадр

Заголовок — ровно 8 байт. Это видно по `sacp::Header::Header(char const*, size_t)`
(`libcore_protocol_1_1.so`, `0x177e0`): конструктор требует `size == 8`, иначе
бросает исключение, и проверяет CRC по всем восьми байтам (`checkCrc16`).

`sacp::Header::decode(const char*)` (`0x179dc`) раскладывает:

```
offset 0  type    u8
offset 1  flags   u8
offset 2  length  u32 little-endian   (ldur w10,[x20,#2])
offset 6  crc16   u16 little-endian   (проверяется по 8 байтам)
```

Далее идёт payload длиной `length`, причём `length` включает в себя хвостовой
CRC payload (для пустого payload `length = 0`, и CRC нет). Это совпадает и с
захватом SACP, и с публичными заметками по 558s.

Контрольная сумма — **CRC-16/MODBUS**. `testo::exp::calcCrc16(const char*, uint)`
в `libcore_checksum_1_1.so` (`0x9d90`) — это буквально:

```asm
mov  w8, #0xffff          ; init
mov  w9, #0xa001          ; отражённый полином
... 8 сдвигов на байт, без финального XOR
mov  w0, w8
```

То есть `MeasureKitCore` считает CRC правильно. Отдельно замечу: в
`libdevicecom_core_1_1.so` есть *другая* функция `Protocol::getCrc` (полином
`0x1021`, финальный `rbit`) — это CRC другого протокола (smart sensor / T3xx /
DMR), к SACP она отношения не имеет. Не перепутать при дальнейшем разборе.

## 3. Типы сообщений SACP (полная таблица)

В `libcore_protocol_1_1.so` константы `testo::exp::sacp::MessageType` лежат
подряд в `.rodata`, начиная с `0xcebe`, по одному байту. Значения прочитаны
непосредственно из файла:

| Код | Имя | Смысл |
|---|---|---|
| `0x00` | `NONE` | пустой тип |
| `0x01` | `ACK` | подтверждение |
| `0x02` | `BUSY` | занято |
| `0x03` | `CRC_ERROR` | ошибка CRC |
| `0x04` | **`GET`** | чтение свойства |
| `0x05` | **`PUT`** | запись свойства |
| `0x06` | `CMD` | команда |
| `0x07` | **`SUCCESS`** | успешный ответ |
| `0x08` | `FAILED` | отказ |
| `0x09` | `EXCEPTION` | исключение |
| `0x10` | **`NOTIFICATION`** | push-кадр |
| `0x11` | **`SUBSCRIBE`** | подписка |
| `0x12` | `UNSUBSCRIBE` | отписка |
| `0x13` | `BROADCAST` | широковещательный |
| `0x20` | **`ENDIANNESS`** | согласование порядка байт |
| `0x21` | `FORWARD` | проброс |
| `0x22` | `FORWARD_NOTIFICATION` | проброс push |
| `0x23` | `FORWARD_CONNECT` | проброс подключения |
| `0x24` | `SERIAL_INTERFACE_TRANSFER` | обмен по serial |
| `0x25` | `SERIAL_INTERFACE_READ` | чтение serial |
| `0x26` | `SERIAL_INTERFACE_WRITE` | запись serial |
| `0x30` | `SERIAL` | serial-канал |
| `0x31` | `DEVICE_ID` | идентификатор устройства |
| `0x32` | `FEATURES` | возможности |
| `0x33` | `FIRMWARE_VERSION` | версия прошивки |
| `0x56` | **`CONNECT`** | подключение/старт сессии |
| `0x57` | `DISCONNECT` | отключение |
| `0x5A` | `PING` | пинг |
| `0x7C` | `NOT_CONNECTED` | «нет соединения» |
| `0x80` | `CUSTOM_START` | начало пользовательских типов |

Именно поэтому `56 00 03 00 00 00 0C 69 02 3E 81` — это не «session start с
неизвестным смыслом», а `CONNECT` с payload `02` (байт версии/опции протокола),
а `20 00 ...` — `ENDIANNESS` с `flags = 0`.

## 4. Что из этого следует для MeasureKit

Текущий `TestoProtocol.swift` угадал коды, но неверно их назвал:

| Код | В MeasureKit | На самом деле |
|---|---|---|
| `0x56` | `sessionStart` | `CONNECT` |
| `0x20` | `sessionStartAlt` | `ENDIANNESS` |
| `0x04` | `readProperty` | `GET` |
| `0x11` | `subscribe` | `SUBSCRIBE` |
| `0x07` | `propertyReply` | `SUCCESS` |
| `0x10` | `push` | `NOTIFICATION` |

Отсюда же трактовка «двух групп handshake». Публичные наблюдения по 558s и
T549i дают такую последовательность:

```
56 00 03 00 00 00 0C 69 02 3E 81    CONNECT, payload 02
20 00 00 00 00 00 07 7B             ENDIANNESS, flags 0
11 00 00 00 00 00 03 5A             SUBSCRIBE, flags 0
   … через паузу …
20 01 00 00 00 00 3A BB             ENDIANNESS, flags 1
11 04 00 00 00 00 F2 9A             SUBSCRIBE, flags 4
```

Это не «session start + resubscribe», а согласование порядка байт и подписка,
повторённые с другим флагом. Семантика `flags` у `ENDIANNESS` подтверждается
`ClientSynchron::getEndiannessWord()` (`0x1f460`): он отправляет
`ENDIANNESS`, ждёт ответ ровно из 2 байт, читает `uint16` и при необходимости
меняет в нём байты местами; по умолчанию возвращает `1`.

## 5. Свойства: как адресуется параметр

`GET`/`PUT` несут имя свойства строкой: `u32 length` (LE) + ASCII-байты.
В `libdevicecom_core_1_1.so` это видно по `DeviceComAdapterSacp::getParameter`
(`0x14aca0`) и `setParameter` (`0x14a978`): обе берут `std::string` имени,
кладут в сообщение и вызывают `createAndTransferMessage` с кодом из
`MessageType::GET` / `MessageType::PUT` (GOT-слоты `0x1cbd58` и `0x1cbd50`,
резолвятся в эти символы).

Подтверждённый словарь имён (из `libembedded_measurement_1_1.so`, строки
`.rodata` рядом с вызовами `SacpBoard_*`):

```
DeviceInfo            MeasList              Limit
FirmwareVersion       CalDataUser           CalDataService
AdaptData             MeasurementCycle      MeasurementCycleLimit
AdaptService.         AdaptUser.            Adjustment.
AdjustData            DeviceId              Serial
ActivateUserAdapt     ActivateServiceAdapt
```

Функции доступа к ним экспортированы как C-API:
`SacpBoard_getDeviceInfo`, `SacpBoard_getMeasList`, `SacpBoard_getSerialNumber`,
`SacpBoard_getFwVersion`, `SacpBoard_getDeviceId`, `SacpBoard_getProbeValue`,
`SacpBoard_getProbeLimit`, `SacpBoard_getMeasCycle`/`setMeasCycle`,
`SacpBoard_getCalDataUser`/`setCalDataUser`, `SacpBoard_getAdjustData`/
`setAdjustData`, `SacpBoard_setProbeLimit`.

Дополнительно в `libembedded_devices_1_1.so` найдена встроенная XML-схема
устройства (`.rodata`, с `0x1438`): 34 группы `<group name="...">` и 181 запись
`<item name="FirmwareVersion" type="string" access="r"/>`. Атрибут `access`
задаёт допустимые операции: `r` — GET, `w` — PUT, `rw` — оба, `rn` — GET +
подписка, `n` — только подписка, `c` — не расшифровано. Это самый полный
источник словаря: полный разбор — в [RE_PROPERTIES.md](RE_PROPERTIES.md)
(209 имён с форматом и операцией, сгруппированы по назначению).

## 6. `Measurement.Values`

Формат, реализованный в `MeasureKitCore`, подтверждается наличием строки
`Measurement.Values` в `libdevicecom_t55x_1_1.so`, `libdevicecom_t565i_1_1.so`,
`libdevicecom_t310_1_1.so`, `libdevicecom_t330_1_1.so` и
`libdevicecom_simulation_t55x_1_1.so`:

```
"Measurement.Values" | count u32 | count × [ channelId u32 | value f32 | status u16 ]
```

`status = 0x0800` — «нет измерения» на канале (подтверждено публичными
наблюдениями по 558s).

Сопоставление `channelId → величина` для 558s по внешним наблюдениям: `0x01` LP,
`0x02` HP, `0x03` T1, `0x04` T2, `0x0B` атмосферное давление, `0x0F` температура
испарения, `0x10` конденсации, `0x11` перегрев, `0x13` переохлаждение.

**Важное уточнение по бинарнику.** Эти числа — не элементы enum `MeasType`:
в `testo::exp::com::MeasType` (`libdevicecom_probes_common_1_1.so`, инициализатор
`0x211bfc`) значения `0x0A…0x11` заняты типами проб (`0x0B` = `PlungeTemperature`,
`0x0F` = `WaterTemperature`, `0x10` = `OilTemperature`). Совпадение с
наблюдаемыми id случайно.

Реальный `channelId` — номер канала в `ChannelInfoCollection`, которую прибор
отдаёт по свойству `Measurement.Channels`. У записи есть `id`, `serialNumber`,
`materialNumber`, `measType` и роль; в `libcore_datatypes` есть
`ChannelInfoCollection::getMeasTypeOfId(u32)`. То есть таблицу «номер → величина»
надо брать с живого прибора, а не из APK: статической таблицы в библиотеках нет
(проверено сканом `.rodata`/`.data`). Подробности и список величин — в
[RE_CHANNELS.md](RE_CHANNELS.md).

Имена величин 55x (словарь `ConverterT55xMeasTypes`, инициализатор `0x130e2c`):
`PressureLow`, `PressureHigh`, `PressureAmbient`, `PressureCurrent`,
`PressureMinimum`, `TemperatureAmbient`, `TemperatureCurrent`,
`TemperatureExtNTCLow`/`High`, `TemperatureOutdoorDryBulb`,
`TemperatureReturnAirWetBulb`, `TemperatureDL`, `CalcTemperatureEv`/`Co`/`SH`/`SC`/`TSH`,
`CalcPressureDelta`, `CalcTemperatureH2O`, `BatteryLevel`, `BatteryCapacity`,
`VacuumExt`, `Frequency`, `ClampCurrentAC`/`DC`, `CurrentWeight`, `ChargedWeight`,
`ValveState`, `PumpState`. Перегрев/переохлаждение/испарение/конденсация —
**вычисляемые** (`Calc*`), а не отдельные датчики.

## 7. Единицы TJF

`libclimatecommon_bl.so` содержит 42 идентификатора `UNIT_*`, которые
приложение подставляет в TJF. Полный список (важно для `TJFExporter.swift`):

```
UNIT_BTU_PER_FLOZ   UNIT_BTU_PER_FT3    UNIT_BTU_PER_HOUR   UNIT_DEG_C
UNIT_DEG_C_DEWPOINT UNIT_DEG_F          UNIT_DEG_F_DEWPOINT UNIT_DELTA_T
UNIT_FLOZ           UNIT_FOZ_PER_HOUR   UNIT_FT3            UNIT_FT3_PER_HOUR
UNIT_GAL_PER_HOUR   UNIT_G_PER_GJ       UNIT_G_PER_HORSEPOWER_HOUR
UNIT_HORSEPOWER     UNIT_HOUR           UNIT_HPA            UNIT_HUMIDITY_ABS
UNIT_INH2O          UNIT_INHG           UNIT_KG_PER_HOUR    UNIT_KW
UNIT_KWH_PER_L      UNIT_KWH_PER_M3     UNIT_LBS_PER_MBTU   UNIT_L_PER_MIN
UNIT_L_PER_SEC      UNIT_M3             UNIT_M3_PER_HOUR    UNIT_MBAR
UNIT_MG_KWH         UNIT_MG_M3          UNIT_MINUTE         UNIT_MMH2O
UNIT_NONE           UNIT_PA             UNIT_PERCENT        UNIT_PPM
UNIT_PSI            UNIT_SECOND         UNIT_S_LITER
```

Отсюда две ошибки в текущем экспортёре:

* `°F` и `K` маппятся в `UNIT_DEG_C` — должны быть `UNIT_DEG_F` (для кельвинов
  отдельного `UNIT_*` в списке нет, значит либо `UNIT_NONE`, либо конвертация в °C);
* `Pa` маппится в `UNIT_MBAR` — есть отдельный `UNIT_PA`.

## 8. Что осталось

1. **Таблица `channelId → величина` статически не восстанавливается.** Её
   назначает прошивка прибора и присылает в `Measurement.Channels`. Нужен один
   живой кадр: прочитать `Measurement.Channels` (список `ChannelInfo`), затем
   `Measurement.Values` с того же прибора и сопоставить `id` с `measType`.
   Это же снимет вопрос про id для других моделей.
2. Разобрать кодирование `MeasList` и `Measurement.Channels` (структура записей,
   а не только имена полей).
3. Понять семантику `flags` в заголовке: `ENDIANNESS` использует его как признак,
   `SUBSCRIBE` — со значениями 0 и 4; в `Message` это одно поле.
4. Сверить список моделей (`libclimatecommon_bl.so` знает `testo 110`, `300`,
   `316`, `330i`, `400`, `416`, `417`, `425`, `512`, `535`, `545`, `560i`,
   `565i`, `625`, `862`, `922`, `925` и др.) с тем, что умеет MeasureKit.
5. Проверить статус `0x0800` («нет измерения») на бинарнике — сейчас это
   утверждение из внешних наблюдений, не из кода.

## 9. Как воспроизвести

```bash
python -m pip install capstone

# 1. распаковать нужные .so из ABI-сплита
unzip config.arm64_v8a.apk 'lib/arm64-v8a/libdevicecom_*' -d libs
# 2. символы
python tools/re/elfdump.py libs/libdevicecom_core_1_1.so symbols --out syms.txt
# 3. дизасм
python tools/re/disasm.py libs/libcore_protocol_1_1.so \
    '_ZN5testo3exp4sacp6Header6decodeEPKc'
```

Подробности по каждому скрипту — [tools/re/README.md](../tools/re/README.md).
