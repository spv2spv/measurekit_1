import Foundation

/// Exports recordings as a comma separated table.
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
        let model = recording.instrument.modelIdentifier
        var channelOrder: [UInt32] = []
        var grouped: [UInt32: [TestoChannelReading]] = [:]

        for sample in recording.samples {
            for reading in sample.readings {
                if grouped[reading.channelId] == nil {
                    grouped[reading.channelId] = []
                    channelOrder.append(reading.channelId)
                }
                grouped[reading.channelId]?.append(reading)
            }
        }

        let descriptors = channelOrder.map { channelId -> TestoChannelDescriptor in
            registry.descriptor(forChannelId: channelId, modelIdentifier: model)
                ?? CSVExporter.descriptor(for: channelId, in: recording)
        }

        var lines: [String] = []
        if includesHeader {
            var header = ["Timestamp"]
            header.append(contentsOf: descriptors.map { "\($0.name) [\($0.unit)]" })
            lines.append(header.map(escaped).joined(separator: separator))
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for sample in recording.samples {
            var row = [escaped(formatter.string(from: sample.timestamp))]
            for channelId in channelOrder {
                let reading = sample.readings.first { $0.channelId == channelId }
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
