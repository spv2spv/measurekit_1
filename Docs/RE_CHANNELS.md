# t55x (550s/557s/558s): id каналов Measurement.Values → величина/единица

Реверс `libdevicecom_t55x_1_1.so`, `libdevicecom_simulation_t55x_1_1.so`,
`libdevicecom_probes_common_1_1.so`, `libdevicecom_probes_climate_1_1.so`,
`libclimatecommon_bl.so`. Все адреса — vaddr из `.text/.rodata/.data.rel.ro`.

## 0. Главный вывод (коротко)

1. **Статической таблицы «channelId → величина» в этих библиотеках НЕТ.**
   Скан `.rodata/.data.rel.ro/.data` на массивы u32 и u8, содержащие
   маркеры 0x0F/0x10/0x11/0x13, дал 0 совпадений (`re\out\tab_t55x_u32.txt`,
   `tab_t55x_u8.txt`). Строк «LP»/«HP»/«T1»/«T2» в `.rodata` тоже нет
   (есть только случайные вхождения внутри `.text`/`.eh_frame`).
2. **id из кадра — это НЕ `testo::exp::com::MeasType`.** Опровергнуто по
   бинарнику (см. §2): в общем enum значения 0x0A…0x11 — это типы
   температурных проб (0x0B = PlungeTemperature и т.д.), а не
   атмосферное/Ev/Co/SH/SC. Значит id канала — собственный номер канала
   прибора из `ChannelInfoCollection` (поле id в `ChannelInfo`), а не enum.
3. Набор величин прибора и их имена — **подтверждены** (§1). Привязка
   «номер → величина» для 550s/557s/558s формируется на устройстве и
   приходит в property `Measurement.Channels` (`ChannelInfoCollection`:
   id, serialNumber, materialNumber, measType, role).

## 1. Что подтверждено: величины прибора

### 1.1 Таблица имён MeasType/XML-свойств T55x (реально найдена)

Статический инициализатор `init_array[13]` = **0x130e2c** (libdevicecom_t55x)
строит оба словаря `ConverterT55xMeasTypes`:
- `_ZN5testo3com22ConverterT55xMeasTypes25m_mapStringToMeasTypeT55xE`
  `map<std::string, MeasType>` — **.bss 0x16fea0**, 24 байта;
- `_ZN5testo3com22ConverterT55xMeasTypes34m_mapMeasTypeStringToXMLStringT55xE`
  `map<std::string, std::string>` — **.bss 0x16feb8**, 24 байта.
Обращение к ним идёт через GOT-слоты 0x167138 / 0x167140 (R_AARCH64_GLOB_DAT,
подтверждено `resolve.py`).

Порядок регистрации в 0x130e2c (адрес строки в `.rodata` — порядок кода):
```
0x9bd74 CalcTemperatureEv        0x9b7c2 PressureMinimum
0x9acbf PressureHigh             0x9a8d4 TemperatureAmbient
0x9c67d CalcTemperatureCo        0x9cd27 CalcTemperatureDelta
0x9acb3 PressureLow              0x9b9eb VacuumExt
0x9c68f CalcTemperatureSH        0x9b4ba CalcTemperatureH2O
0x9c4d9 TemperatureExtNTCLow     0x9b1c0 TemperatureOutdoorDryBulb
0x9c7ed CalcTemperatureSC        0x9b387 TemperatureReturnAirWetBulb
0x9c306 TemperatureExtNTCHigh    0x9c82e CalcTemperatureTSH
0x9c2f9 BatteryLevel             0x9c1e7 Frequency
0x9bd86 BatteryCapacity          0x9b9f9 TemperatureDL
0x9c158 PressureCurrent          0x9c9bc ClampCurrentAC
0x9b4cd TemperatureCurrent       0x9c740 ClampCurrentDC
0x9bac4 CalcPressureDelta        0x9cee0 CurrentWeight
                                 0x9aa93 ChargedWeight
                                 0x9a992 ValveState
                                 0x9ae32 PumpState
```
Ключевое: **Ev/Co/SH/SC — это `CalcTemperature*`, т.е. вычисляемые
величины**, отдельные от измеряемых каналов; атмосферное — `PressureAmbient`
(0x9bb95, встречается также в `T55xDevice::getParameters` 0x101990).

Строковое поле (пул) — `.rodata` 0x9a650…0xa5f50 (size 0xb900):
```
0009c670  65 6e 74 2e 43 68 61 6e 6e 65 6c 73 00 43 61 6c  ent.Channels.Cal
0009c680  63 54 65 6d 70 65 72 61 74 75 72 65 43 6f 00 43  cTemperatureCo.C
0009c690  61 6c 63 54 65 6d 70 65 72 61 74 75 72 65 53 48  alcTemperatureSH
0009c6a0  00 54 65 6d 70 65 72 61 74 75 72 65 53 74 61 72  .TemperatureStar
0009acb0  32 35 00 50 72 65 73 73 75 72 65 4c 6f 77 00 50  25.PressureLow.P
0009acc0  72 65 73 73 75 72 65 48 69 67 68 00 20 6e 6f 74  ressureHigh. not
0009bb90  00 64 31 33 00 50 72 65 73 73 75 72 65 41 6d 62  .d13.PressureAmb
0009bba0  69 65 6e 74 00 4f 00 74 6f 51 56 61 72 69 61 6e  ient.O.toQVarian
```
(`Measurement.Channels` = 0x9c65d, `Measurement.Values` = 0x9b608.)

### 1.2 Доступ к списку MeasType прибора
- `T55xDevice::getMeasTypes()` — 0x1016d8, **4 байта**: `b 0x1581f0` (PLT).
  PLT-стаб 0x1581f0 → GOT slot 0x167c88 (R_AARCH64_JUMP_SLOT, sym)
  → **`ConverterT55xMeasTypes::getT55xMeasTypes()` 0x12ffdc** (824 байта).
  Т.е. `getMeasTypes()` = «все ключи map<string,MeasType> 0x16fea0»
  (обход красно-чёрного дерева, `ldr w23,[x24,#0x38]` = value).
- `T55xDevice::getMeasTypesForChannelsNotification()` — 0x1016dc, **12 байт**:
  ```
  ldr x9,[x0] ; ldr x1,[x9,#0xf0] ; br x1
  ```
  т.е. чистый форвард на виртуальный слот +0xf0 объекта `[this]`; собственной
  таблицы в этой lib у него нет.

### 1.3 Порядок величин в интерфейсе (vtable IT55GeneralDevice, 0x15d8f8)
```
[24] +0xc0  getCalcTemperatureEv      (температура испарения)
[25] +0xc8  getCalcTemperatureCo      (конденсации)
[26] +0xd0  getCalcTemperatureSH      (перегрев)
[27] +0xd8  getCalcTemperatureSC      (переохлаждение)
[28] +0xe0  getPressureLow            (LP)
[29] +0xe8  getPressureHigh           (HP)
[30] +0xf0  getPressureAmbient        (атмосферное)
[31] +0xf8  getBatteryLevel
```
vtable `T55xDevice` — 0x1632e0 (280 байт), `IT55GeneralDevice` — 0x15d8f8.

## 2. Что опровергнуто: id ≠ MeasType

Enum `testo::exp::com::MeasType` (им же пользуется t55x:
`ConverterT55xMeasTypes` хранит именно его) заполняется в
`libdevicecom_probes_common_1_1.so` инициализатором
**0x211bfc…0x212140** через `ProbeConverter::ConvertMapItem`
(PLT 0x3bb620, конструктор 0x20a260, кладёт пару в
`ProbeConverter::mapMeasType2String`, .bss 0x3e5b78 / GOT 0x3d8568).

Пары, прочитанные по коду (`litrange.py`; `mov w1,#imm` перед `bl`):

| MeasType | строка | адрес строки |
|---|---|---|
| 0x00 | `ProbeValue` | 0x1674b9 |
| 0x01 | `Temperature` | 0x16a678 |
| 0x0A | `SurfaceTemperature` | 0x168424 |
| 0x0B | `PlungeTemperature` | 0x167edc |
| 0x0C | `AirTemperature` | 0x167eee |
| 0x0E | `LineTemperature` | 0x16a9cb |
| 0x0F | `WaterTemperature` | 0x168a2a |
| 0x10 | `OilTemperature` | 0x16902a |
| 0x11 | `PcbTemperature` | 0x168437 |
| … | `DifferentialTemperature`, `TemperatureConn1`, `TemperatureConn2`, `TemperatureTC1/2`, `TemperatureNTC1…4`, `TemperatureLow`, `TemperatureHigh` | 0x167cbe, 0x168099, 0x169940, 0x16ade3, 0x1696fd, 0x16970c…0x16a0ad, 0x16a3f7, 0x16886b |
| 0xDC | `ProbeValue` | 0x1674b9 |

Т.е. в enum'е после 0x11 идут термодатчики (TC/NTC/Conn/Low/High), а не
переохлаждение. Enum `MeasType` в APK **один** — `testo::exp::com::MeasType`
(тип `_ZTSN5testo3exp3com8MeasTypeE` найден в 7 библиотеках, второго
`testo::com::MeasType` нет).

Вывод: 0x0B в этом enum — «погружная температура» (проба), а не
атмосферное давление; 0x0F/0x10 — вода/масло, а не испарение/конденсация.
Совпадение чисел 0x0B/0x0F…0x13 с наблюдением — случайное совпадение
диапазонов, а не семантика.

Дополнительно: `ProbeConverter::getAllMeasTypes()` 0x20dccc,
`getStringFromMeasType()` 0x20b734, `getMeasTypeFromString()` 0x20b9e0 —
всё через тот же `map<MeasType,string>`.

## 3. Откуда берутся id (подтверждённый маршрут)

- Кадр `Measurement.Values` разбирается кодом, который читает property по
  пути: строка `Measurement.Values` = 0x9b608, её потребители в t55x —
  инструкции 0xe0928 (внутри `IT55GeneralDevice::getSingleContainerValue`)
  и 0xd8f88 (внутри `IT55GeneralDevice::getSingleChannelInfoValue` 0xd8edc).
  Оба собирают JSON-путь `$.Measurement.Values[...]` и работают поверх
  `ChannelInfoCollection`, а не поверх enum.
- `ChannelInfoCollection` (libcore_datatypes): `getMeasTypeOfId(u32)`,
  `getIdOfSerialAndMeasType(u64, string)` — id ↔ MeasType берётся из
  коллекции, пришедшей с прибора (`Measurement.Channels`,
  `Measurement.Channels` = 0x9c65d; лог «Value not in channelInfo!»).
- На устройстве каналы кладёт `T55xStorage::addChannelInfoToContainer`
  (sim lib 0xff408; внутри строит ключ `Measurement.Channels` из 0xa291d)
  и `T55xSimulationHandler::createContainer` (0x11534c),
  `addValueToChannelInfoContainer` (0x1104d4),
  `addChannelInfoToContainer(... , nChannelId u32, u64 serial, string, string,
  ChannelInfo::Role, u64)`. Номера каналов — параметры (w1), не константы.

## 4. Осталось неясным

1. **Точное соответствие 1↔LP, 2↔HP, 3↔T1, 4↔T2, 0x0B↔атм., 0x0F…0x13↔
   Ev/Co/SH/SC по бинарнику не подтверждено**: значения приходят с прибора
   в `ChannelInfoCollection` (id присваивает прошивка), в .so констант нет.
   Проверять надо на живом кадре: взять `Measurement.Channels` с того же
   прибора и сопоставить id ↔ measType-строку (она есть в §1.1), затем
   сверить с id из `Measurement.Values`.
2. Направление in/out (LP/HP — сторона высокого/низкого давления) в
   бинарнике отдельным флагом не найдено; есть только строки-свойства
   `isAbsPressure`, `PressureType` и сеттеры/геттеры давления
   (`IT55GeneralDevice::setPressureType` 0x0d7f18, vtable +0xa8
   `getPressureType`).
3. Единицы: `ChannelInfo` несёт unit-строку, а `T552Device::getUnit(MeasType)`
   (probes_climate 0x1361f4) мапит только *профили* единиц
   («TemperatureUnit» 15 симв., «VacuumPressureUnit» 18 симв.) на текущие
   настройки; жёсткой связи «id → бар/°C» нет.
4. Статус 0x0800 = «нет измерения» — **не проверял** (не дошёл).

## 5. Инструменты, добавленные в re\out (для продолжения)

`refscan.py` (xref по литералам/GOT с инвалидацией регистров),
`vt2.py` (vtable с ABS64/RELATIVE), `calls.py` (вызовы символа через PLT +
контекст), `litrange.py` (литералы и малые `mov` в диапазоне — так читаются
инициализаторы таблиц), `findstr.py` (точные строки + vaddr),
`strv.py` (строки по vaddr/диапазону), `ptrarr.py` (таблицы указателей),
`tablescan.py` (поиск id-таблиц), `relocs.py`/`relocfind.py` (RELATIVE/
GLOB_DAT/JUMP_SLOT), `vtable.py`, `run.py` (обёртка для записи вывода
инструментов в файл без пайпов).

Ключевые дампы: `d_t55xinit.txt` (init 0x130e2c, 0x1000 байт),
`lit_t55xinit.txt`, `lit_probes.txt` (таблица MeasType, §2),
`lit_params.txt` (getParameters), `vt_t55x.txt`/`vt_t55gen.txt`,
`r1.txt`/`r2.txt`/`r3.txt` (резолв GOT-слотов).

## 6. Формат `Measurement.Channels` (добавлено позже)

Разбор `libembedded_datatypes_1_1.so` (`serializeChannelInfo` 0xa5d8,
`deserializeChannelInfoCollection` 0xa7c8, `sizeofChannelInfo` 0xa71c) даёт точную
раскладку — этого достаточно, чтобы разобрать живой кадр без догадок:

```
collection: u8  header          // счётчик устройств/версия, не расшифровано
            u32 count
            count x record
record:     u32 id
            u32 materialNumber
            u64 serialNumber
            u32 len1 | char field1[len1]     // буфер 15 байт
            u32 len2 | char field2[len2]     // буфер 41 байт
            u8  role
            u64 value
размер записи = 33 + len1 + len2
```

Порядок `id/material/serial` и наличие 16-байтового префикса подтверждены
`serializeChannelInfo` (копирует 16 байт как есть, затем две строки с длинами,
затем `role` из смещения 0x48 и `u64` из 0x50).

Что в `field1`/`field2` — единица или имя — однозначно не установлено: первое поле
ограничено 15 байтами, второе 41. Имена вида `CalcTemperatureEv` (17 символов) в
15 байт не влезают, поэтому, скорее всего, **имя — второе поле, единица — первое**.
Проверяется одним живым кадром.

Готовый декодер: [`tools/decode_channelinfo.py`](../tools/decode_channelinfo.py)
(`python tools/decode_channelinfo.py 01...`), с самопроверкой `--selftest`.

## 7. Что сделать с живым прибором

1. Подключиться, отправить `CONNECT` → `ENDIANNESS` → `SUBSCRIBE`.
2. Прочитать `GET Measurement.Channels` (payload — `u32 len` + имя).
3. Прочитать `GET Measurement.Values` (или дождаться `NOTIFICATION`).
4. `tools/decode_channelinfo.py <hex из п.2>` → таблица `id → field1/field2/role`.
5. Сопоставить `id` из п.2 с `id` в кадрах п.3 — получить полную таблицу каналов
   именно своего прибора; её и заливать в `device-profiles.json`.
