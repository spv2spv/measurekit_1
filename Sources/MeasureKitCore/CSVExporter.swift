import Foundation

/// Exports recordings as a comma separated table.
///
/// Every channel column is identified by the full `ChannelKey`: two probes
/// that report the same property get two columns, and a value of one probe can
/// never fill the column of the other.
public struct CSVExporter {
    /// Separator between the columns.
    public var separator: String
    /// Whether the first line contains the column names.
    public var includesHeader: Bool

    public init(separator: String = ",", includesHeader: Bool = true) {
        self.separator = separator
        self.includesHeader = includesHeader
    }

    /// Builds the CSV text of a recording.
    public func export(recording: MeasurementRecording, registry: TestoChannelRegistry = .empty) -> String {
        let keys = recording.channelKeys

        var lines: [String] = []
        if includesHeader {
            var header = ["Timestamp"]
            header.append(contentsOf: keys.map { key in
                let descriptor = descriptor(for: key, in: recording, registry: registry)
                var name = "\(descriptor.name) [\(descriptor.unit)]"
                if !recording.probes.isEmpty {
                    name += " — \(recording.probeIdentity(for: key.probeID).shortLabel)"
                }
                return name
            })
            lines.append(header.map(escaped).joined(separator: separator))
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for sample in recording.samples {
            var row = [escaped(formatter.string(from: sample.timestamp))]
            for key in keys {
                let reading = recording.reading(for: key, in: sample)
                if let reading, reading.hasValue {
                    row.append(String(format: "%.3f", reading.value))
                } else {
                    row.append("")
                }
            }
            lines.append(row.joined(separator: separator))
        }

        return lines.joined(separator: "\n")
    }

    /// Quotes a field that would otherwise break the table.
    private func escaped(_ field: String) -> String {
        guard field.contains(separator)
            || field.contains("\"")
            || field.contains("\n")
            || field.contains("\r")
        else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Description of a channel: the registry first, then the property name the
    /// instrument reported, then a generic name, taken only from the samples of
    /// the same probe.
    private func descriptor(
        for key: ChannelKey,
        in recording: MeasurementRecording,
        registry: TestoChannelRegistry
    ) -> TestoChannelDescriptor {
        let model = recording.probeIdentity(for: key.probeID).instrument.modelIdentifier
        if let known = registry.descriptor(forChannelId: key.channelId, modelIdentifier: model) {
            return known
        }
        if let label = recording.samples.lazy
            .filter({ $0.probeID == key.probeID })
            .compactMap({ $0.readings.first { $0.channelId == key.channelId }?.label })
            .first {
            return TestoChannelDescriptor(
                channelId: key.channelId,
                name: label,
                unit: TestoPropertyChannel.unit(for: label),
                quantity: TestoPropertyChannel.quantity(for: label)
            )
        }
        return TestoChannelRegistry.fallbackDescriptor(forChannelId: key.channelId)
    }
}
