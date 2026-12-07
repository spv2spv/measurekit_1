import Foundation

/// One TJF file of a recording.
///
/// The Testo JSON format allows exactly one `device` per document, so a
/// recording of several probes is exported as one document per probe instead of
/// one document in which the channels of the second probe would be attributed
/// to the first one.
public struct TJFExportFile: Equatable, Sendable {
    /// Probe the document belongs to; `nil` for a legacy single-probe record.
    public let probeID: String?
    /// Compact label of the probe, e.g. `915i S/N 83237649`.
    public let probeLabel: String
    /// The document itself.
    public let data: Data

    public init(probeID: String?, probeLabel: String, data: Data) {
        self.probeID = probeID
        self.probeLabel = probeLabel
        self.data = data
    }
}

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

    /// Builds one document per probe of the recording.
    ///
    /// A legacy or single-probe recording yields exactly one file with the same
    /// shape as before. A probe without any value is left out: the schema
    /// requires a non-empty channel list.
    public func exportFiles(
        recording: MeasurementRecording,
        registry: TestoChannelRegistry = .empty
    ) -> [TJFExportFile] {
        guard !recording.samples.isEmpty else { return [] }

        return probeIDs(in: recording).compactMap { probeID in
            let document = makeDocument(recording: recording, registry: registry, probeID: probeID)
            guard !document.isEmpty else { return nil }
            let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys]
            guard let data = try? JSONSerialization.data(withJSONObject: document, options: options) else {
                return nil
            }
            return TJFExportFile(
                probeID: probeID,
                probeLabel: recording.probeIdentity(for: probeID).shortLabel,
                data: data
            )
        }
    }

    /// Builds the document of a single-probe or legacy recording.
    ///
    /// Returns empty data for a recording of several probes: the caller has to
    /// use `exportFiles` so that the second probe is not silently lost.
    public func export(
        recording: MeasurementRecording,
        registry: TestoChannelRegistry = .empty
    ) -> Data {
        let files = exportFiles(recording: recording, registry: registry)
        guard files.count == 1 else { return Data() }
        return files[0].data
    }

    /// Builds the JSON document of the first probe of a recording.
    ///
    /// Kept for callers that inspect one document; `exportFiles` is the API
    /// that keeps every probe.
    public func makeDocument(
        recording: MeasurementRecording,
        registry: TestoChannelRegistry = .empty
    ) -> [String: Any] {
        guard let probeID = probeIDs(in: recording).first else { return [:] }
        return makeDocument(recording: recording, registry: registry, probeID: probeID)
    }

    /// Builds the JSON document of one probe of a recording.
    public func makeDocument(
        recording: MeasurementRecording,
        registry: TestoChannelRegistry = .empty,
        probeID: String?
    ) -> [String: Any] {
        let probe = recording.probeIdentity(for: probeID)
        let model = probe.instrument.modelIdentifier
        var channelOrder: [UInt32] = []
        var grouped: [UInt32: [(reading: TestoChannelReading, timestamp: Date)]] = [:]

        for sample in recording.samples where sample.probeID == probeID {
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
                ?? TJFExporter.descriptor(for: channelId, in: recording, probeID: probeID)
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
            "name": probe.instrument.displayName,
            "serial": probe.instrument.serialNumber ?? "",
        ]
        if let identifier = probe.instrument.deviceIdentifier {
            device["deviceIdentifier"] = identifier
        }
        if let firmware = probe.instrument.firmwareVersion {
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

    /// Probe ids in the order the documents are written: the probes stored in
    /// the recording first, then any probe that only appears in samples.
    private func probeIDs(in recording: MeasurementRecording) -> [String?] {
        var ids: [String?] = recording.probes.map { Optional($0.id) }
        for key in recording.channelKeys where !ids.contains(where: { $0 == key.probeID }) {
            ids.append(key.probeID)
        }
        return ids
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
    ///
    /// The label is taken only from samples of the same probe, so two probes
    /// with equal property names cannot borrow each other's description.
    private static func descriptor(
        for channelId: UInt32,
        in recording: MeasurementRecording,
        probeID: String?
    ) -> TestoChannelDescriptor {
        if let label = recording.samples.lazy
            .filter({ $0.probeID == probeID })
            .compactMap({ $0.readings.first { $0.channelId == channelId }?.label })
            .first {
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
