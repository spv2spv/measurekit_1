import Foundation

/// Exports recordings in the Testo JSON format (TJF).
///
/// The structure follows the public schema
/// `schema/measurement-slim-v2.0.0.json` of the Testo JSON format repository
/// (<https://github.com/testo/tjf>, Apache License 2.0), so that the files can
/// be opened by the Testo applications and by other tools that support the
/// format.
public struct TJFExporter {
    /// Name of the measurement type written into the document.
    public var measurementTypeName: String
    /// Location of the schema the document refers to.
    public var schemaReference: String
    /// Name of the measuring point.
    public var measuringPointName: String

    public init(
        measurementTypeName: String = "MeasureKit",
        schemaReference: String = "https://github.com/testo/tjf/blob/public/schema/measurement-slim-v2.0.0.json",
        measuringPointName: String = "Measuring point"
    ) {
        self.measurementTypeName = measurementTypeName
        self.schemaReference = schemaReference
        self.measuringPointName = measuringPointName
    }

    /// Builds the JSON document of a recording.
    public func export(recording: MeasurementRecording, registry: TestoChannelRegistry = .empty) -> Data {
        // The schema requires a non-empty channel list, so an empty recording
        // must not produce a file at all.
        guard !recording.samples.isEmpty else { return Data() }
        let document = makeDocument(recording: recording, registry: registry)
        guard !document.isEmpty else { return Data() }
        // The document is built as a dictionary because the Testo JSON format
        // mixes objects, arrays and free-form additional data.
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys]
        guard let data = try? JSONSerialization.data(withJSONObject: document, options: options) else {
            return Data()
        }
        return data
    }

    /// Builds the JSON document of a recording as a dictionary.
    public func makeDocument(recording: MeasurementRecording, registry: TestoChannelRegistry = .empty) -> [String: Any] {
        let model = recording.instrument.modelIdentifier
        var channelOrder: [UInt32] = []
        var grouped: [UInt32: [(reading: TestoChannelReading, timestamp: Date)]] = [:]

        for sample in recording.samples {
            for reading in sample.readings {
                if grouped[reading.channelId] == nil {
                    grouped[reading.channelId] = []
                    channelOrder.append(reading.channelId)
                }
                grouped[reading.channelId]?.append((reading, sample.timestamp))
            }
        }

        guard !channelOrder.isEmpty else { return [:] }

        let formatter = TJFExporter.timestampFormatter()
        let numberFormatter = TJFExporter.numberFormatter()

        let channels: [[String: Any]] = channelOrder.map { channelId in
            let descriptor = registry.descriptor(forChannelId: channelId, modelIdentifier: model)
                ?? TJFExporter.descriptor(for: channelId, in: recording)
            let entries = grouped[channelId] ?? []

            var type: [String: Any] = ["name": descriptor.name]
            if !descriptor.name.isEmpty {
                type["description"] = descriptor.name
            }
            if let xmlid = descriptor.xmlid {
                type["xmlid"] = xmlid
            }

            var unit: [String: Any] = ["name": descriptor.unit]
            if let unitXML = TJFExporter.unitXMLID(for: descriptor.unit) {
                unit["xmlid"] = unitXML
            }

            let values: [[String: Any]] = entries.map { entry in
                var value: [String: Any] = [:]
                // JSONSerialization не принимает NaN/±Inf: битый f32 от прибора
                // иначе уронит экспорт исключением, которое нельзя поймать.
                let numeric = Double(entry.reading.value)
                let safe = numeric.isFinite ? numeric : 0
                value["value"] = safe
                value["description"] = numberFormatter.string(from: NSNumber(value: safe)) ?? ""
                value["timeStamp"] = formatter.string(from: entry.timestamp)
                if let status = TJFExporter.statusString(for: entry.reading.status) {
                    value["status"] = status
                }
                return value
            }

            return [
                "type": type,
                "unit": unit,
                "values": values,
            ]
        }

        var device: [String: Any] = [
            "name": recording.instrument.displayName,
            "serial": recording.instrument.serialNumber ?? "",
        ]
        if let identifier = recording.instrument.deviceIdentifier {
            device["deviceIdentifier"] = identifier
        }
        if let firmware = recording.instrument.firmwareVersion {
            device["firmwareVersion"] = firmware
        }

        var document: [String: Any] = [
            "channels": channels,
            "device": device,
            "measuringPoint": ["name": measuringPointName],
            "schema": schemaReference,
            "timeStamp": formatter.string(from: recording.startedAt),
            "type": ["name": measurementTypeName],
        ]

        // The schema does not allow additional top level keys, so the title of
        // the recording goes into the free form "properties" object.
        if !recording.title.isEmpty {
            document["properties"] = ["title": recording.title]
        }

        return document
    }

    /// Maps a raw status word onto the status names of the Testo JSON format.
    static func statusString(for status: UInt16) -> String? {
        guard status != 0 else { return nil }
        if status == TestoValueStatus.noMeasurement { return "empty" }
        return "invalid"
    }

    /// Maps a unit onto its ZIV mapping id.
    ///
    /// The identifiers are the ones the testo Smart binary actually emits
    /// (recovered from `libclimatecommon_bl.so`, see Docs/RE_PROTOCOL.md):
    /// there is no kelvin, watt, ampere, volt, ohm, lux or decibel id in that
    /// table, so those units are exported without an `xmlid`.
    static func unitXMLID(for unit: String) -> String? {
        switch unit {
        case "°C": return "UNIT_DEG_C"
        case "°F": return "UNIT_DEG_F"
        case "%", "%RH": return "UNIT_PERCENT"
        case "hPa": return "UNIT_HPA"
        case "mbar", "bar": return "UNIT_MBAR"
        case "Pa": return "UNIT_PA"
        case "ppm": return "UNIT_PPM"
        case "": return "UNIT_NONE"
        default: return nil
        }
    }

    static func timestampFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }

    static func numberFormatter() -> NumberFormatter {
        let formatter = NumberFormatter()
        // The schema expects a dot as the decimal separator; without this the
        // formatter follows the device locale and writes "23,7".
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 0
        return formatter
    }

    /// Description of a channel: the registry first, then the property name the
    /// instrument reported, then a generic name.
    private static func descriptor(
        for channelId: UInt32,
        in recording: MeasurementRecording
    ) -> TestoChannelDescriptor {
        if let label = recording.samples.lazy.compactMap({
            $0.readings.first { $0.channelId == channelId }?.label
        }).first {
            return TestoChannelDescriptor(
                channelId: channelId,
                name: label,
                unit: TestoPropertyChannel.unit(for: label),
                quantity: TestoPropertyChannel.quantity(for: label)
            )
        }
        return TestoChannelRegistry.fallbackDescriptor(forChannelId: channelId)
    }
}
