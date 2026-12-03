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
                ?? TestoChannelRegistry.fallbackDescriptor(forChannelId: channelId)
        }

        var lines: [String] = []
        if includesHeader {
            var header = ["Timestamp"]
            header.append(contentsOf: descriptors.map { "\($0.name) [\($0.unit)]" })
            lines.append(header.joined(separator: separator))
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        for sample in recording.samples {
            var row = [formatter.string(from: sample.timestamp)]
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
}
