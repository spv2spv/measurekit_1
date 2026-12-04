# Словарь строковых имён свойств SACP (`libdevicecom_*` / `libembedded_*`)

Реверс ARM64-библиотек Testo (SACP: 8-байтовый заголовок `тип|флаги|len u32 LE|CRC16` + payload;
`0x04`=GET, `0x05`=PUT — типы сообщений в `libcore_protocol_1_1.so`, здесь не дублируются).
Имя свойства — строка payload'а; ниже — полный собранный словарь с группировкой по назначению.

## Источники и методика

| Код | Библиотека | Что дало |
|---|---|---|
| `emb_dev` | libembedded_devices_1_1.so | **схема ToFo в .rodata**: XML-блоки `<group name="..."><item name="..." type="..." access="..."/>` — 414 записей, 209 уникальных имён |
| `t55x` | libdevicecom_t55x_1_1.so | 129 составных имён `Group.Item`; аксессоры `T558sProduction::getX/setX` |
| `pr_common` | libdevicecom_probes_common_1_1.so | имена зондов/плат (Adapt/Adjust/Service), 15 составных |
| `pr_smart` | libdevicecom_probes_smart_1_1.so | Smart-зонды, клещи (Btserver.*), 7 составных |
| `handhelds` | libdevicecom_handhelds_1_1.so | базовый класс HandheldsBase, 4 составных |
| `dev_core` | libdevicecom_core_1_1.so | общие имена `IDeviceCom` (MainScreen, UserSettings, Update.*, Testing.*) |
| `emb_meas` | libembedded_measurement_1_1.so | прошивочная сторона: `SacpBoard_get*/set*` + имена в .rodata |

**Как подтверждались GET/PUT.** В `libdevicecom_*` аксессоры устроены единообразно:
`getX` собирает `std::string` имени и делает виртуальный вызов через слот vtable `+0x50`
(по контексту — `getParameter`), `setX` — прямой вызов `IDeviceCom::setParameter<T>`. Пример (t55x):
`T558sProduction::getMainScreenRefrigerant` @`0x137678`: `adrp/add` → строка `0x9a94e`
"ApplicationSettings.MainScreenRefrigerant", затем `ldr x8,[x8,#0x50]; blr x8`.
`...setMainScreenRefrigerant` @`0x1377d8` → `bl IDeviceCom::setParameter<std::string&>` @`0x13780c`.
Поэтому `get*` = GET, `set*` = PUT.

В `libembedded_measurement_1_1.so` (сторона устройства) каждый `SacpBoard_getX`/`setX`
сериализует имя и вызывает `SacpcClient_sendTimed`, а тип значения виден по
`serialize*/deserialize*`: `deserializeString` (DeviceId, FirmwareVersion),
`deserializeCycleLimits` (MeasurementCycleLimit), `deserializeVecFloat`/`serializeVecFloat` (AdjustData/AdaptData),
`setParameterInt` (Activate*Adapt), `deserializeProbeValue`/`deserializeProbeLimit` (ProbeValue/Limit).
`setProbeLimit` @`0x120b0` строит имя как `<аргумент>` + `"Limit"` (`strcpy`+`strcat`).

В `libembedded_devices_1_1.so` имена лежат в XML-схеме (`access`: `r`=GET, `w`=PUT, `rw`=GET+PUT,
`rn`=GET+NOTIFY(подписка), `n`=NOTIFY, `c`=не расшифровано — вероятно «command/config»).

## Обозначения

* **Оп** — `GET` / `PUT` / `NOTIFY` (подписка) / `?` (access=`c`).
* **Формат** — тип из ToFo-схемы (точный) либо из `Variant::value<T>`/десериализатора (оценочный).
* **Подтв.** — `дизасм` (имя грузится в аксессоре get/set или в коде отправки), `схема`
  (только XML-описание), `строка` (литерал в .rodata/таблицах, операция не подтверждена).
* Сокращения типов: `u8/u16/u32/u64/i32`, `f32`, `структура X`, `массив X`.
* Имя без точки = элемент группы `DeviceParam`; `Group.Item` — вложенная группа схемы
  (`Production`, `Service`, `Network`, `SensorPoints` и т.п.).


## 1. Идентификация прибора

| Имя | Библ. | Оп | Формат | Подтв. |
|---|---|---|---|---|
| `Btserver.ActivateOta` | t55x | PUT | массив | дизасм |
| `Btserver.BootloaderVersion` | pr_smart, t55x | GET | строка | дизасм |
| `Btserver.DeviceInfo` | pr_smart, t55x | GET | массив | дизасм |
| `Btserver.FirmwareVersion` | pr_smart, t55x | GET | строка | дизасм |
| `Btserver.MACAddress` | t55x | GET | массив | дизасм |
| `Btserver.Reset` | t55x | PUT | массив | дизасм |
| `ActiveBLEOTA` | t55x | PUT | f32 | дизасм |
| `BLEFirmwareVersion` | t55x | GET | строка | дизасм |
| `BootloaderDate` | emb_dev | GET | строка | схема |
| `BootloaderVersion` | emb_dev, handhelds, pr_common, pr_smart, t55x | GET | строка | дизасм |
| `DeviceId` | dev_core, emb_meas | GET | строка | дизасм |
| `DeviceIds` | emb_dev | GET | массив string | схема |
| `DeviceInfo` | dev_core, emb_dev, emb_meas, handhelds, pr_common, pr_smart, t55x | GET/PUT | структура DeviceInfo | дизасм |
| `FactoryInfo` | emb_dev, pr_common | GET/PUT | структура FactoryInfo | дизасм |
| `FirmwareVersion` | dev_core, emb_dev, emb_meas, handhelds, pr_common, pr_smart, t55x | GET/? | строка | дизасм |
| `InitialSerial` | emb_dev | GET | массив uint8 | схема |
| `LanguageVersion` | t55x | GET | строка | дизасм |
| `SensorType` | emb_dev, pr_smart | NOTIFY | строка | схема |
| `Serial` | emb_meas | GET | строка | дизасм |
| `Serials` | emb_dev | GET | массив uint64 | схема |
| `SgsInfo` | emb_dev | GET/PUT | структура TSmartSensInfo | схема |
| `Sub1gFwVersion` | emb_dev | GET | u32 | схема |
| `Sub1gHwVersion` | emb_dev | GET | u32 | схема |
| `Sub1gIEEE` | emb_dev | GET | u64 | схема |
| `Sub1gModuleSerial` | emb_dev | GET/PUT | u64 | схема |
| `TISensorID` | emb_dev, pr_common | GET | u64 | дизасм |

<!-- 26 rows -->

## 2. Измерения

| Имя | Библ. | Оп | Формат | Подтв. |
|---|---|---|---|---|
| `Measurement.Channels` | t55x | GET | массив | дизасм |
| `Measurement.Values` | t55x | GET | массив | дизасм |
| `AirTemperature` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `AirTemperatureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `CalcPressureDelta` | dev_core, t55x | GET | целое | дизасм |
| `CalcTemperatureCo` | dev_core, t55x | GET | — | дизасм |
| `CalcTemperatureDelta` | dev_core, t55x | GET | — | дизасм |
| `CalcTemperatureEv` | dev_core, t55x | GET | — | дизасм |
| `CalcTemperatureH2O` | dev_core, t55x | GET | — | дизасм |
| `CalcTemperatureSC` | dev_core, t55x | GET | — | дизасм |
| `CalcTemperatureSH` | dev_core, t55x | GET | — | дизасм |
| `CalcTemperatureTSH` | t55x | GET | bool | дизасм |
| `ChannelConfig` | emb_dev | GET/PUT | массив ChannelSettings | схема |
| `ChargedWeight` | t55x | GET | — | дизасм |
| `ChargedWeightTarget` | t55x | GET | — | дизасм |
| `CO2Continual` | pr_common | GET/PUT | целое | дизасм |
| `CO2Single` | pr_common | GET/PUT | целое | дизасм |
| `CurrentRefrigerant` | dev_core, t55x | GET/PUT | строка | дизасм |
| `CurrentWeight` | t55x | GET | — | дизасм |
| `DifferentialPressure` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `DifferentialPressureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `DifferentialTemperature` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `DifferentialTemperatureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `EvacuationReviewValues` | t55x | GET | bool | дизасм |
| `EvacuationTarget` | t55x | GET | bool | дизасм |
| `Humidity` | emb_dev, pr_common | GET/NOTIFY | структура ProbeValue | схема |
| `HumidityLimit` | emb_dev | GET/PUT | структура ProbeLimit | схема |
| `InChannel` | emb_dev | GET | массив TInChannel | схема |
| `LineTemperature` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `LineTemperatureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `MaxDecayTarget` | t55x | GET | bool | дизасм |
| `MeasList` | emb_dev, emb_meas | GET/? | массив string | дизасм |
| `MeasRanges` | pr_common | PUT | массив | дизасм |
| `MeasurementCycle` | emb_dev, emb_meas, pr_common, pr_smart, t55x | GET/PUT/NOTIFY/? | u32 | дизасм |
| `MeasurementCycleLimit` | emb_dev, emb_meas, pr_common | GET/PUT | структура CycleTimeLimits | дизасм |
| `MeasurementDuration` | dev_core, t55x | GET | целое | дизасм |
| `MeasValue` | emb_dev, pr_common | GET/NOTIFY | структура ProbeValue | схема |
| `MeasValueOnLCD` | emb_dev | GET/PUT | bool | схема |
| `OilQuality` | emb_dev, pr_common | GET/NOTIFY | структура ProbeValue | схема |
| `OilTemperature` | emb_dev, pr_common | GET/NOTIFY | структура ProbeValue | схема |
| `OutChannel` | emb_dev | GET | массив TOutChannel | схема |
| `OutChannelValue` | emb_dev | GET | массив float | схема |
| `PcbTemperature` | emb_dev, pr_common | GET/NOTIFY | структура ProbeValue | схема |
| `PlungeFilter` | emb_dev | GET/PUT | f32 | схема |
| `PlungeTemperature` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `PlungeTemperatureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `PowerProperty` | emb_dev | GET/PUT | структура LoggerPowerProperty | схема |
| `PressureAccuracyType` | t55x | GET/PUT | bool | дизасм |
| `PressureAmbient` | dev_core, t55x | GET | массив | дизасм |
| `PressureCurrent` | dev_core, t55x | GET | — | дизасм |
| `PressureHigh` | dev_core, emb_dev, t55x | GET/NOTIFY | структура ProbeValue | дизасм |
| `PressureHighLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `PressureLow` | dev_core, emb_dev, t55x | GET/NOTIFY | структура ProbeValue | дизасм |
| `PressureLowLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `PressureMeasurementRateType` | t55x | GET/PUT | bool | дизасм |
| `PressureMinimum` | t55x | GET | строка | дизасм |
| `PressureStart` | dev_core, t55x | GET | — | дизасм |
| `ProbeValue` | emb_meas | GET | структура ProbeValue (имя — аргумент) | дизасм |
| `RawValues` | emb_dev, pr_common, pr_smart | GET | массив float | дизасм |
| `Refrigerant` | dev_core, t55x | GET/PUT | строка | дизасм |
| `Resolutions` | pr_common | PUT | массив | дизасм |
| `StartSubcoolingTemperature` | t55x | GET | целое | дизасм |
| `StartSuperheatingTemperature` | t55x | GET | целое | дизасм |
| `SubcoolingTarget` | t55x | GET | целое | дизасм |
| `SuperheatTarget` | t55x | GET | целое | дизасм |
| `SurfaceTemperature` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `SurfaceTemperatureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `SystemCapacity` | t55x | GET | целое | дизасм |
| `Temperature` | dev_core, emb_dev, pr_common, pr_smart | GET/NOTIFY | структура ProbeValue | схема |
| `TemperatureAmbient` | dev_core, t55x | GET | — | дизасм |
| `TemperatureCurrent` | dev_core, t55x | GET | целое | дизасм |
| `TemperatureDL` | t55x | GET | bool | дизасм |
| `TemperatureExtNTCHigh` | dev_core, t55x | GET | — | дизасм |
| `TemperatureExtNTCLow` | dev_core, t55x | GET | — | дизасм |
| `TemperatureFactor` | t55x | GET/PUT | bool | дизасм |
| `TemperatureLimit` | emb_dev | GET/PUT | структура ProbeLimit | схема |
| `TemperatureOutdoorDryBulb` | t55x | GET | строка | дизасм |
| `TemperatureReturnAirWetBulb` | t55x | GET | — | дизасм |
| `TemperatureStart` | dev_core, t55x | GET | целое | дизасм |
| `VacuumExt` | dev_core, t55x | GET | — | дизасм |
| `VacuumPressure` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `VacuumPressureLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `Velocity` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `VelocityLimit` | emb_dev | GET | структура ProbeLimit | схема |
| `WaterTemperature` | emb_dev | GET/NOTIFY | структура ProbeValue | схема |
| `WaterTemperatureLimit` | emb_dev | GET | структура ProbeLimit | схема |

<!-- 86 rows -->

## 3. Калибровка, сервис, производство

| Имя | Библ. | Оп | Формат | Подтв. |
|---|---|---|---|---|
| `Calibration.ADCPressureHigh` | t55x | GET | целое | дизасм |
| `Calibration.ADCPressureLow` | t55x | GET | целое | дизасм |
| `Calibration.AdjustDataExtTemperatureLeft` | t55x | GET/PUT | массив | дизасм |
| `Calibration.AdjustDataExtTemperatureRight` | t55x | GET/PUT | массив | дизасм |
| `Calibration.AdjustDataInternalTemperature` | t55x | GET/PUT | массив | дизасм |
| `Calibration.AdjustDataPressureHigh` | t55x | GET/PUT | массив | дизасм |
| `Calibration.AdjustDataPressureLow` | t55x | GET/PUT | массив | дизасм |
| `Calibration.CaliInfo` | t55x | GET/PUT | массив | дизасм |
| `Calibration.ExtTemperatureLeft` | t55x | GET | — | дизасм |
| `Calibration.ExtTemperatureRight` | t55x | GET | — | дизасм |
| `Calibration.InternalTemperature` | t55x | GET | — | дизасм |
| `Calibration.PressureHigh` | t55x | GET | массив | дизасм |
| `Calibration.PressureLow` | t55x | GET | — | дизасм |
| `Calibration.RawPressureHigh` | t55x | GET | массив | дизасм |
| `Calibration.RawPressureLow` | t55x | GET | массив | дизасм |
| `Calibration.SensorTemperature` | t55x | GET | — | дизасм |
| `Calibration.ZeroPressure` | t55x | PUT | — | дизасм |
| `DropTest.DropTestMode` | t55x | GET/PUT | целое | дизасм |
| `DropTest.DropTestRunTime` | t55x | GET/PUT | целое | дизасм |
| `DropTest.DropTestValue` | t55x | GET/PUT | bool | дизасм |
| `DropTest.DropTestWaitTime` | t55x | GET/PUT | целое | дизасм |
| `ENG007.ActivateCharge` | t55x | PUT | целое | дизасм |
| `ENG007.ChargeCircuitWorkingTime` | t55x | GET/PUT | целое | дизасм |
| `ENG007.ChargeCurrent` | t55x | GET/PUT | f32 | дизасм |
| `ENG007.ChargeEndCurrent` | t55x | GET/PUT | f32 | дизасм |
| `ENG007.ChargeEndVoltage` | t55x | GET/PUT | f32 | дизасм |
| `ENG007.ChargeTemparatureLimit` | t55x | GET | массив | дизасм |
| `ENG007.CheckBatteryInfo` | t55x | GET | bool | дизасм |
| `ENG007.DeviceInfo` | t55x | GET/PUT | строка | дизасм |
| `ENG007.DischargeEndVoltage` | t55x | GET | массив | дизасм |
| `ENG007.DischargeTemparatureLimit` | t55x | GET | массив | дизасм |
| `ENG007.FirmwareVersion` | t55x | GET | строка | дизасм |
| `ENG007.GaugeConfigVersion` | t55x | GET | строка | дизасм |
| `ENG007.GaugeFWVersion` | t55x | GET | строка | дизасм |
| `ENG007.GIFileData` | t55x | PUT | строка | дизасм |
| `ENG007.GIFileSize` | t55x | PUT | строка | дизасм |
| `ENG007.LiBatteryCapacity` | t55x | GET | f32 | дизасм |
| `ENG007.LiBatteryChargingTime` | t55x | GET/PUT | целое | дизасм |
| `ENG007.LiBatteryCurrent` | t55x | GET | f32 | дизасм |
| `ENG007.LiBatteryStatus` | t55x | GET | целое | дизасм |
| `ENG007.LiBatteryTemperature` | t55x | GET | f32 | дизасм |
| `ENG007.LiBatteryVoltage` | t55x | GET | f32 | дизасм |
| `ENG007.PowerSourceType` | t55x | GET | целое | дизасм |
| `EventLog.Data` | t55x | GET | массив | дизасм |
| `EventLog.DataPos` | t55x | GET/PUT | целое | дизасм |
| `EventLog.Delete` | t55x | PUT | bool | дизасм |
| `EventLog.Size` | t55x | GET | целое | дизасм |
| `Production.ActivateBLE` | t55x | PUT | строка | дизасм |
| `Production.ActivateBootloader` | t55x | PUT | целое | дизасм |
| `Production.ActivateServiceMode` | t55x | PUT | массив | дизасм |
| `Production.BackLight` | t55x | PUT | целое | дизасм |
| `Production.BlockInfo` | t55x | GET/PUT | целое | дизасм |
| `Production.Button` | t55x | GET | строка | дизасм |
| `Production.CertCA` | t55x | GET/PUT | массив | дизасм |
| `Production.FactoryReset` | t55x | PUT | целое | дизасм |
| `Production.LCDTest` | t55x | PUT | массив | дизасм |
| `Production.PowerOff` | t55x | PUT | целое | дизасм |
| `Production.PrivateKey` | t55x | PUT | — | дизасм |
| `Production.ReplaceableBatteryVoltage` | t55x | GET | f32 | дизасм |
| `Production.Reset` | t55x | PUT | целое | дизасм |
| `Production.Restart` | t55x | PUT | целое | дизасм |
| `Production.TouchScreenResult` | t55x | GET | массив | дизасм |
| `Production.TouchScreenTest` | t55x | PUT | массив | дизасм |
| `Security.ChipId` | t55x | GET | массив | дизасм |
| `Security.SecuredInfo` | t55x | PUT | — | дизасм |
| `Testing.AvailableButtons` | t55x | GET | массив | дизасм |
| `Testing.TestValueInjector` | dev_core | PUT | — | дизасм |
| `Testing.TestValueSelector` | dev_core | PUT | — | дизасм |
| `Testing.TestValueSelectorList` | dev_core | GET | массив | дизасм |
| `Update.Activate` | dev_core | PUT | массив | дизасм |
| `Update.Data` | dev_core | PUT | массив | дизасм |
| `Update.Header` | dev_core | PUT | — | дизасм |
| `Update.MaxDataSize` | dev_core | GET | целое | дизасм |
| `Update.PackageNumber` | dev_core | GET | строка | дизасм |
| `Update.PackageVersion` | dev_core | GET | строка | дизасм |
| `Update.Signature` | dev_core | PUT | массив | дизасм |
| `Update.State` | dev_core | GET | строка | дизасм |
| `ActivateFactoryAdapt` | emb_dev | GET/PUT | bool | схема |
| `ActivateLogging` | t55x | GET/PUT | bool | дизасм |
| `ActivateServiceAdapt` | emb_dev, emb_meas, pr_common, pr_smart | GET/PUT | bool | дизасм |
| `ActivateServiceMode` | emb_dev | GET/PUT | bool | схема |
| `ActivateUserAdapt` | emb_dev, emb_meas, pr_common | GET/PUT | bool | дизасм |
| `AdaptData` | emb_meas, pr_common | GET/PUT | массив f32 (serializeVecFloat) | дизасм |
| `AdaptDataHumidityService` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdaptDataHumidityUser` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdaptDataService` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdaptDataTemperatureService` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdaptDataTemperatureUser` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdaptDataUser` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdjustData` | emb_dev, pr_common, pr_smart | GET/PUT | массив float | дизасм |
| `AdjustDataFactory` | emb_dev | GET/PUT | массив char | схема |
| `AdjustDataHumidity` | emb_dev, pr_common | GET/PUT | массив float | схема |
| `AdjustDataTemperature` | emb_dev, pr_common | GET/PUT | структура AdjustDataTemperature | схема |
| `AdjustInfoFactory` | emb_dev | GET/PUT | массив char | схема |
| `AlarmLogCtrl` | emb_dev | PUT | u8 | схема |
| `Authority` | emb_dev | GET/PUT | массив char | схема |
| `BackUpFiles` | emb_dev | GET/PUT | строка | схема |
| `BLETest` | emb_dev | PUT | bool | схема |
| `CalData` | emb_dev | GET/PUT | массив char | схема |
| `CalDataService` | emb_dev, emb_meas, pr_common | GET/PUT | массив char | дизасм |
| `CalDataUser` | emb_dev, emb_meas, pr_common | GET/PUT | массив char | дизасм |
| `ComBoardFactoryInfo` | emb_dev | GET/PUT | структура FactoryInfo | схема |
| `ConfigureInfo` | emb_dev | GET/PUT | массив char | схема |
| `DeleteFirstEvent` | emb_dev | PUT | bool | схема |
| `DeleteFirstLog` | emb_dev | PUT | bool | схема |
| `EnterBootLoader` | emb_dev | PUT | bool | схема |
| `EraseAllData` | emb_dev | PUT | bool | схема |
| `EraseErrorLog` | emb_dev | PUT | bool | схема |
| `EraseMeasLog` | emb_dev | PUT | bool | схема |
| `ErrorLogCtrl` | emb_dev | PUT | u8 | схема |
| `EventCount` | emb_dev | GET | u32 | схема |
| `FactoryReset` | emb_dev | PUT | bool | схема |
| `FirmwareKey` | emb_dev | GET/PUT | массив char | схема |
| `ForceHibernate` | emb_dev | PUT | bool | схема |
| `FormatBackupDisk` | emb_dev | PUT | bool | схема |
| `FwUpdateData` | t55x | GET | — | дизасм |
| `GenerateReport` | emb_dev | GET/PUT | bool | схема |
| `GetMxBufSz` | emb_dev | GET | u32 | схема |
| `HDevDef` | emb_dev | PUT | bool | схема |
| `KeyTest` | emb_dev | GET/PUT | char | схема |
| `LaunchBtldr` | emb_dev, pr_common | PUT | bool | схема |
| `Leds` | emb_dev | PUT | массив uint8 | схема |
| `Limit` | emb_meas | GET/PUT | ProbeLimit; имя = <префикс>+"Limit" | дизасм |
| `LogCount` | emb_dev | GET | u32 | схема |
| `MeasBoardFactoryInfo` | emb_dev | GET/PUT | структура FactoryInfo | схема |
| `MeasLogCtrl` | emb_dev | PUT | u8 | схема |
| `NorFlash` | emb_dev | GET/PUT | u32 | схема |
| `NorFlashTest` | emb_dev | GET/PUT | u32 | схема |
| `ProductionStep` | emb_dev, pr_common | GET/PUT | u32 | схема |
| `RangePressure` | pr_common | GET | целое | дизасм |
| `ReadAlarmLog` | emb_dev | GET | массив AlarmLog | схема |
| `ReadErrorLog` | emb_dev | GET | массив SaverisLogError | схема |
| `ReadFirstEvent` | emb_dev | GET | структура LogItem | схема |
| `ReadFirstLog` | emb_dev | GET | массив uint8 | схема |
| `ReadInvalidMeasLog` | emb_dev | GET | массив SaverisLogMeasValue | схема |
| `ReadMeasLog` | emb_dev | GET | массив SaverisLogMeasValue | схема |
| `ReadNextEvent` | emb_dev | GET | структура LogItem | схема |
| `ReadNextLog` | emb_dev | GET | массив uint8 | схема |
| `ResetToFactorySettings` | emb_dev | PUT | bool | схема |
| `RwEepData` | emb_dev | GET/PUT | массив uint8 | схема |
| `SecretKey` | emb_dev | PUT | массив char | схема |
| `SelectCurrentMeasType` | emb_dev | GET/PUT | u16 | схема |
| `SelectCurrentSensor` | emb_dev, pr_common | GET/PUT | u16 | схема |
| `SelectMeasBoard` | emb_dev | GET/PUT | u16 | схема |
| `SelectMeasType` | emb_dev | GET/PUT | u16 | схема |
| `SelectPort` | emb_dev | GET/PUT | u8 | схема |
| `Service` | pr_common | GET | — | дизасм |
| `ServiceData` | emb_dev, pr_common | GET/PUT | массив char | дизасм |
| `ServiceReadAlarmLog` | pr_common | PUT | целое | дизасм |
| `ServiceReadErrorLog` | pr_common | PUT | целое | дизасм |
| `ServiceReadInvalidMeasLog` | pr_common | PUT | целое | дизасм |
| `ServiceReadMeasLog` | pr_common | PUT | целое | дизасм |
| `ServiceText` | emb_dev | GET/PUT | строка | схема |
| `SetEepRwAdr` | emb_dev | PUT | u32 | схема |
| `SoftwareReset` | emb_dev | PUT | bool | схема |
| `StNumToRd` | emb_dev | PUT | u32 | схема |
| `Sub1gCountry` | emb_dev | GET | u8 | схема |
| `Sub1gFrequencyOffset` | emb_dev | GET/PUT | u32 | схема |
| `Sub1gLastRssiValue` | emb_dev | GET | u8 | схема |
| `Sub1gRadioChannel` | emb_dev | GET/PUT | u8 | схема |
| `Sub1gRfOutputPower` | emb_dev | GET | u8 | схема |
| `Sub1gSendData` | emb_dev | PUT | массив char | схема |
| `Sub1ReceivedData` | emb_dev | GET | массив char | схема |
| `SystermAlarm` | emb_dev | GET/PUT | структура SystemAlarmSettings | схема |
| `TriggerStart` | emb_dev | GET/PUT | u8 | схема |
| `TriggerStop` | emb_dev | GET/PUT | u8 | схема |
| `TstGn` | emb_dev | PUT | bool | схема |
| `TstRt` | emb_dev | PUT | bool | схема |
| `User` | pr_common | GET | — | дизасм |
| `ZeroPressure` | emb_dev, pr_common, pr_smart | PUT | bool | дизасм |
| `ZeroPressureHigh` | emb_dev, pr_smart | PUT | bool | дизасм |
| `ZeroPressureLow` | emb_dev, pr_smart | PUT | bool | дизасм |

<!-- 172 rows -->

## 4. Настройки

| Имя | Библ. | Оп | Формат | Подтв. |
|---|---|---|---|---|
| `ApplicationSettings.AFSACMaxCapacity` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AFSCTOptimizeWeightTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AFSHTOptimizeWeightTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AFSPulsedCharge` | t55x | GET/PUT | bool | дизасм |
| `ApplicationSettings.AFSSCTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AFSSHTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AFSSHTargetType` | t55x | GET/PUT | bool | дизасм |
| `ApplicationSettings.AFSTargetWeight` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AFWOptimizeWeightTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.AutoRestartRepeats` | t55x | GET/PUT | целое | дизасм |
| `ApplicationSettings.CompresserRefrigerant` | t55x | GET/PUT | строка | дизасм |
| `ApplicationSettings.EvacuationTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.MainScreenRefrigerant` | t55x | GET/PUT | строка | дизасм |
| `ApplicationSettings.MaxDecayTarget` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.TSHOddb` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.TSHRawb` | t55x | GET/PUT | f32 | дизасм |
| `ApplicationSettings.TSHRefrigerant` | t55x | GET/PUT | строка | дизасм |
| `Logging.Action` | t55x | PUT | строка | дизасм |
| `Logging.ActiveIndex` | t55x | GET/PUT | целое | дизасм |
| `Logging.AmountOfMeasurements` | t55x | GET | целое | дизасм |
| `Logging.AutoStop` | t55x | GET/PUT | bool | дизасм |
| `Logging.Data` | t55x | GET | массив | дизасм |
| `Logging.DataPos` | t55x | GET/PUT | целое | дизасм |
| `Logging.Duration` | t55x | GET/PUT | целое | дизасм |
| `Logging.Errorstate` | t55x | GET | целое | дизасм |
| `Logging.Header` | t55x | GET | массив | дизасм |
| `Logging.MeasurementCycle` | t55x | GET/PUT | целое | дизасм |
| `Logging.PreviewMeasTypes` | t55x | GET | массив | дизасм |
| `Logging.RemainingRunTime` | t55x | GET | целое | дизасм |
| `Logging.RemainingTime` | t55x | GET | целое | дизасм |
| `Logging.Size` | t55x | GET | целое | дизасм |
| `Logging.StartTime` | t55x | GET/PUT | целое | дизасм |
| `Logging.State` | t55x | GET | строка | дизасм |
| `MenuSettings.ActivateAutoZeroing` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.ActivateBluetooth` | t55x | GET/PUT | bool | дизасм |
| `MenuSettings.AmbientPressure` | t55x | GET/PUT | f32 | дизасм |
| `MenuSettings.AutoOff` | t55x | GET/PUT | bool | дизасм |
| `MenuSettings.AutoZeroingPIN` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.BackLightBrightness` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.BackLightDuration` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.LanguageType` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.ManualSelectProbe` | t55x | GET/PUT | bool | дизасм |
| `MenuSettings.PressureType` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.PressureUnit` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.TemperatureFactor` | t55x | GET/PUT | bool | дизасм |
| `MenuSettings.TemperatureUnit` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.VacuumPressureUnit` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.WeightUnit` | t55x | GET/PUT | целое | дизасм |
| `MenuSettings.WizardMode` | t55x | GET/PUT | целое | дизасм |
| `ApplicationList` | dev_core, t55x | GET | массив | дизасм |
| `AutoOffTime` | emb_dev, pr_smart | GET/? | u32 | дизасм |
| `AutoOffTimeOn` | emb_dev, pr_smart | GET/PUT | bool | схема |
| `BaudRate` | emb_dev | GET | массив uint32 | схема |
| `CentralID` | emb_dev | GET | строка | схема |
| `CentralSN` | emb_dev | GET | u64 | схема |
| `CertCA` | emb_dev | PUT | массив char | схема |
| `CertKey` | emb_dev | PUT | массив char | схема |
| `CertUser` | emb_dev | PUT | массив char | схема |
| `Clock` | emb_dev | GET/PUT | u32 | схема |
| `CloudAccountId` | emb_dev | PUT | строка | схема |
| `ConfigurableWay` | emb_dev | GET/PUT | u8 | схема |
| `Console` | emb_dev, pr_common | GET/PUT/NOTIFY | bool | схема |
| `CycleSettings` | emb_dev | GET/PUT | структура SaverisCycleSettings | схема |
| `Display` | emb_dev | PUT | bool | схема |
| `Duration` | emb_dev | GET/PUT | u32 | схема |
| `EapMethod` | emb_dev | PUT | u8 | схема |
| `EapUser` | emb_dev | PUT | строка | схема |
| `InLoggingMode` | emb_dev | GET/PUT | bool | схема |
| `IpSettings` | emb_dev | GET/PUT | структура SaverisUserConfigIp | схема |
| `KeyA` | emb_dev | PUT | массив uint8 | схема |
| `LaserEnable` | emb_dev, pr_smart | GET/PUT | bool | дизасм |
| `Led` | emb_dev | PUT | u8 | схема |
| `LoggingModeCycle` | emb_dev | GET/PUT | u32 | схема |
| `MacAddress` | emb_dev | GET/PUT | массив uint8 | схема |
| `MaterialEmission` | emb_dev, pr_smart | GET/PUT | f32 | дизасм |
| `MaxNumberOfFavoriteRefrigerants` | t55x | GET | целое | дизасм |
| `NetworkCapabilities` | emb_dev | GET | строка | схема |
| `NwpVersion` | emb_dev | GET | строка | схема |
| `OffsetUTC` | t55x | PUT | целое | дизасм |
| `PressureType` | dev_core, emb_dev, pr_smart, t55x | GET/PUT/? | строка | дизасм |
| `RandomKey` | emb_dev | PUT | массив uint8 | схема |
| `RebootOnSacpClose` | emb_dev | GET/PUT | bool | схема |
| `RefrigerantFavoriteList` | t55x | GET/PUT | массив | дизасм |
| `RefrigerantList` | dev_core, t55x | GET/PUT | массив | дизасм |
| `RefrigerantListSize` | dev_core, t55x | GET/PUT | строка | дизасм |
| `RefrigerantListVersion` | dev_core, t55x | GET/PUT | строка | дизасм |
| `SaverisSystemConfigExtension` | emb_dev | GET/PUT | структура SaverisSystemConfigExtension | схема |
| `SecurityType` | emb_dev | PUT | u8 | схема |
| `StartAccessPoint` | emb_dev | PUT | bool | схема |
| `StartTime` | emb_dev | GET/PUT | u64 | схема |
| `StartTimeDelay` | emb_dev | GET/PUT | u64 | схема |
| `StartWifiScan` | emb_dev | PUT | bool | схема |
| `SyncTime` | emb_dev | GET/PUT | u64 | схема |
| `SystemConfig` | emb_dev, pr_common | GET/PUT | структура SaverisSystemConfig | схема |
| `TempCompensationActive` | emb_dev, pr_smart | GET/PUT | bool | дизасм |
| `TemperatureUnit` | emb_dev, pr_smart | GET | char | схема |
| `Time` | emb_dev | GET/PUT | u32 | схема |
| `UseFakeVersionNumber` | emb_dev | GET/PUT | bool | схема |
| `UseServiceMeasCycle` | emb_dev | GET/PUT | bool | схема |
| `VacuumPressureUnit` | emb_dev, pr_smart | GET | строка | схема |
| `WifiProfile` | emb_dev | PUT | u8 | схема |
| `WifiPwd` | emb_dev | PUT | строка | схема |
| `WifiRSSI` | emb_dev | GET/NOTIFY | u8 | схема |
| `WifiScanResult` | emb_dev | GET | строка | схема |
| `WifiSsid` | emb_dev | PUT | строка | схема |

<!-- 105 rows -->

## 5. Статус, диагностика, уведомления

| Имя | Библ. | Оп | Формат | Подтв. |
|---|---|---|---|---|
| `AutoRestartRepeats` | t55x | GET | целое | дизасм |
| `BatteryLevel` | dev_core, emb_dev, pr_smart, t55x | GET/NOTIFY | f32 | дизасм |
| `ButtonClick` | emb_dev, pr_smart | NOTIFY | bool | схема |
| `ButtonClickTUC` | emb_dev | GET/NOTIFY | массив bool | схема |
| `ConnectedModules` | emb_dev | GET/NOTIFY | массив bool | схема |
| `ConnectedPOE` | emb_dev | GET | bool | схема |
| `ConnectedPort` | emb_dev | GET/NOTIFY | u8 | схема |
| `ConnectedProbes` | t55x | GET | массив | дизасм |
| `ConnectedUSB` | emb_dev | GET | bool | схема |
| `ConnectedWifi` | emb_dev | GET | bool | схема |
| `Contact` | emb_dev | GET/NOTIFY | bool | схема |
| `Count` | emb_dev | GET | u8 | схема |
| `CountValues` | emb_dev | GET | массив int32 | схема |
| `CriticalPressureWarning` | emb_dev, pr_smart | GET/NOTIFY | u32 | схема |
| `CurrentApplication` | dev_core, t55x | GET/PUT | строка | дизасм |
| `DeviceState` | handhelds | GET | строка | дизасм |
| `Disconnect` | emb_dev | PUT | u64 | схема |
| `EepromErrorLog` | handhelds | GET | массив | дизасм |
| `ErrorList` | handhelds | GET | массив | дизасм |
| `ErrorsAutoFill` | t55x | GET | целое | дизасм |
| `Errorstate` | t55x | GET | целое | дизасм |
| `InternalBatteryLevel` | t55x | GET | f32 | дизасм |
| `KeyState` | emb_dev | GET | bool | схема |
| `LastHardFault` | emb_dev | GET | массив uint32 | схема |
| `LiveTargetSuperheatActive` | t55x | GET | bool | дизасм |
| `MaxCount` | emb_dev | GET | u8 | схема |
| `PulsedChargingActive` | t55x | GET | bool | дизасм |
| `ReplaceableBatteryLevel` | t55x | GET | f32 | дизасм |
| `RestartRepeatsCountdown` | t55x | GET | целое | дизасм |
| `RSSI` | emb_dev | GET/NOTIFY | u8 | схема |
| `SenorList` | emb_dev | GET | массив uint64 | схема |
| `SensorDiscon` | emb_dev | NOTIFY | bool | схема |
| `ValveState` | t55x | GET | массив | дизасм |
| `WorkingState` | emb_dev | GET/PUT | u16 | схема |

<!-- 34 rows -->

## 6. Общие/служебные имена интерфейса IDeviceCom (dev_core)

| Имя | Оп | Формат | Подтв. |
|---|---|---|---|
| `Action` | PUT | — | дизасм |
| `CalibrationInfo` | GET | — | дизасм |
| `CurrentMode` | GET | — | дизасм |
| `Evacuation` | GET | — | дизасм |
| `InstrumentType` | GET | — | дизасм |
| `LeakTest` | GET | — | дизасм |
| `MainScreen` | GET | — | дизасм |
| `MeasValues` | GET | — | дизасм |
| `Measurements` | GET | — | дизасм |
| `SystemClock` | GET | строка | дизасм |
| `TestingGetSet` | GET | — | дизасм |
| `UserSettings` | GET | строка | дизасм |

## Замеченные закономерности

* `<base>Limit` — предел измерения: `PressureHighLimit`, `TemperatureLimit`, `VelocityLimit`,
  `MeasurementCycleLimit` (тип `ProbeLimit` / `CycleTimeLimits`); в `emb_meas` имя строится
  конкатенацией `<аргумент>`+`"Limit"`.
* `Adjustment.<суффикс>`, `AdaptUser.<суффикс>`, `AdaptService.<суффикс>` — композитные имена
  калибровки на стороне прошивки (`libembedded_measurement`: `strcat` к базе).
* `AdaptData<Измеряемое>{User,Service}` / `AdjustData<Измеряемое>` — калибровочные массивы
  (`vecfloat`) по типам измерений; в `pr_common` встречаются варианты `Press` и `Pressure`.
* `Measurement.Values` / `Measurement.Channels` — массивы значений/каналов;
  `ChannelConfig.C1..C4`, `Voltage.C1..C4` — per-channel параметры платы.
* Пространства имён: `Production.*` (завод/сервис), `Calibration.*`, `MenuSettings.*` (меню),
  `ApplicationSettings.*` (настройки приложения), `Logging.*`/`EventLog.*` (логи),
  `ENG007.*` (инженерное меню), `Btserver.*` (BT-модуль), `Security.*`, `Update.*` (FOTA),
  `Testing.*`, `DropTest.*`, `ErrorHandling.*`.
* Общий словарь: `DeviceInfo`, `FirmwareVersion`, `MeasList`, `CalDataUser`, `CalDataService`,
  `MeasurementCycle`, `MeasurementCycleLimit`, `DeviceId`, `Serial`, `AdaptData`,
  `ActivateUserAdapt`, `ActivateServiceAdapt`, `BatteryLevel`, `CurrentRefrigerant`, `Errorstate`,
  `Limit` присутствуют в 3–7 библиотеках одновременно — это базовый контракт
  `DeviceParam`, а не особенность конкретного прибора.

## Приложение: имена без подтверждённой операции

`AbsPressure`, `Acceleration`, `AdaptDataCO2Service`, `AdaptDataCO2User`, `AdaptDataIlluminanceVisService`, `AdaptDataIlluminanceVisUser`, `AdaptDataIrradianceUvService`, `AdaptDataIrradianceUvUser`, `AdaptDataPressService`, `AdaptDataPressUser`, `AdaptDataPressureService`, `AdaptDataPressureUser`, `AdaptDataVelocityService`, `AdaptDataVelocityUser`, `AdjustDataCO2`, `AdjustDataCO2Continual`, `AdjustDataCO2Single`, `AdjustDataIlluminanceVis`, `AdjustDataIrradianceUv`, `AdjustDataPressure`, `AdjustDataVelocity`, `Backlight`, `BatteryCapacity`, `CO2Concentration`, `Cachefile`, `ChannelConfig.C1`, `ChannelConfig.C2`, `ChannelConfig.C3`, `ChannelConfig.C4`, `ClampCurrent`, `Continuity`, `DeviceNotification`, `DiffPressure`, `Endianess`, `ErrorHandling.CurrentDirectory`, `ErrorHandling.DirectoryContent`, `ErrorHandling.SystemStats`, `FrameCols`, `FrameCompressed`, `FrameRows`, `FrameType`, `FrequencyAvailable`, `FwUpdateSize`, `Heartbeat`, `IlluminanceVis`, `InrushCurrent`, `IrradianceUv`, `Logging.Delete`, `Measboards.Count`, `Measboards.DeviceIds`, `Measboards.Serials`, `Network.WifiPwd`, `NetworkMacAddress`, `OriginalMeasType`, `Pressure`, `Resistance`, `SaveFile`, `SensorSerial`, `ServiceActivateServiceMode`, `ServiceClock`, `ServiceLoggingModeCycle`, `ServiceStartAccessPoint`, `ShuntCurrent`, `SpeedCheckData`, `TInitialDateTime`, `TRecordStartTime`, `TRecordStopTime`, `TemperatureCompensation`, `Testing.PressButtons`, `ToFo`, `UnitPrefix`, `Update.Resources`, `Update.ResourcesChunk`, `UserCaliTime`, `Voltage.C1`, `Voltage.C2`, `Voltage.C3`, `Voltage.C4`, `VolumeFlow`, `Wifi.Password`, `ZeroWeight`

## Чего не хватает

1. **Не разобраны детально остальные семейства** (в задаче — «начни с» этих 7): в них найдено
   ещё ≈950 имён вида `Group.Item`, но без анализа аксессоров (только строки):

   | Библиотека | Имён | Библиотека | Имён |
   |---|---|---|---|
   | libdevicecom_t330_1_1 | 178 | libdevicecom_probes_saveris_1_1 | 81 |
   | libdevicecom_t310_1_1 | 121 | libdevicecom_t174_1_1 | 79 |
   | libdevicecom_probes_gas_1_1 | 61 | libdevicecom_compactclass_1_1 | 51 |
   | libdevicecom_probes_food_1_1 | 43 | libdevicecom_probes_wirelesssensor_1_1 | 40 |
   | libdevicecom_simulation_t55x_1_1 | 34 | libdevicecom_eplatform_1_1 | 32 |
   | libdevicecom_t400_1_1 | 26 | libdevicecom_probes_climate_1_1 | 24 |
   | libdevicecom_camera_1_1 | 20 | libdevicecom_t565i_1_1 | 19 |
   | libdevicecom_simdev_1_1 | 17 | libdevicecom_probes_up_1_1 | 7 |
   | libdevicecom_fluegas_1_1 | 6 | libdevicecom_t300_1_1 | 6 |
   | libembedded_protocol_1_1 | 6 | devicehandler_* (8 шт.) | 4–7 каждая |

2. **Композитные имена `emb_meas`** (`Adjustment.*`, `AdaptUser.*`, `AdaptService.*`,
   `<аргумент>Limit`, `ProbeValue`) не имеют фиксированного литерала — их полный список
   выводится только из аргументов вызовов; восстановлены лишь шаблоны.
3. **`access="c"`** в ToFo-схеме (`AutoOffTime`, `MeasurementCycle`, `PressureType`) не расшифрован:
   неясно, GET это, PUT или команда.
4. **Формат `—`** у части имён: аксессор подтверждён, но тип значения не виден (массив без
   внутреннего типа либо значение-заглушка) — напр. `Calibration.ExtTemperatureLeft`,
   `Logging.Delete`, `Production.PrivateKey`.
5. **`libembedded_adc/data/datatypes/numeric`** — свойств не содержат (внутренние вычисления);
   `libembedded_protocol_1_1` — 6 имён, не разобраны.
6. **Схема `emb_dev`** не сверена с дизасмом: имена платформенного уровня (`Sub1g*`, `SgsInfo`,
   `RwEepData`, `SetEepRwAdr`, `StNumToRd`) могут быть внутренними командами модуля, а не
   SACP-свойствами прибора.
7. Одноимённые свойства разных приборов могут отличаться форматом (напр. `DeviceInfo` —
   `DeviceInfo` в схеме, `DeviceInfo2` в коде t55x, 32 байта в `emb_meas`): тип надо уточнять
   по конкретной модели.
8. **`DataSync` и `DeviceType`** из списка известных примеров в этих 7 библиотеках как
   SACP-строки не встречаются: только внутри имён символов (`DeviceInfo2::getDeviceType`/
   `setDeviceType`, `TenantDataSync`, `setShowDataSyncingInfoPopup`). Похоже, `DeviceType` —
   поле структуры `DeviceInfo2`, а не отдельное свойство; `DataSync` — из другого слоя
   (cloud/climate). Требует проверки по `libclimate_*`.
