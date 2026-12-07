import Foundation

/// Statistics of one channel of one probe inside a recording.
public struct ChannelStatistics: Equatable, Sendable, Identifiable {
    /// Channel key the values belong to.
    public let key: ChannelKey
    /// Probe that produced the values.
    public let probe: ProbeIdentity
    /// Channel name, e.g. `Temperature`.
    public let name: String
    /// Unit of the values.
    public let unit: String
    /// Number of values that were not marked as "no measurement".
    public let count: Int
    public let minimum: Float
    public let maximum: Float
    public let average: Float
    public let last: Float
    public let lastDate: Date

    public init(
        key: ChannelKey,
        probe: ProbeIdentity,
        name: String,
        unit: String,
        count: Int,
        minimum: Float,
        maximum: Float,
        average: Float,
        last: Float,
        lastDate: Date
    ) {
        self.key = key
        self.probe = probe
        self.name = name
        self.unit = unit
        self.count = count
        self.minimum = minimum
        self.maximum = maximum
        self.average = average
        self.last = last
        self.lastDate = lastDate
    }

    public var id: ChannelKey { key }

    /// Compact probe label for a table or a section heading.
    public var probeLabel: String { probe.shortLabel }
}

/// All channels of one probe in a recording.
public struct RecordingProbeGroup: Equatable, Sendable, Identifiable {
    public let probe: ProbeIdentity
    /// Channel key prefix of this group; `nil` for a legacy recording.
    public let probeID: String?
    public let sampleCount: Int
    public let channels: [ChannelStatistics]

    public init(
        probe: ProbeIdentity,
        probeID: String?,
        sampleCount: Int,
        channels: [ChannelStatistics]
    ) {
        self.probe = probe
        self.probeID = probeID
        self.sampleCount = sampleCount
        self.channels = channels
    }

    public var id: String { probeID ?? "legacy" }
}

/// Statistics of a recording, computed per `ChannelKey`.
///
/// The report and the tables only draw what this type computes, so the
/// separation of equal channels of two probes is tested without UIKit.
public enum RecordingStatistics {
    /// One entry per channel of one probe, in recording order.
    public static func channels(
        recording: MeasurementRecording,
        registry: TestoChannelRegistry = .empty
    ) -> [ChannelStatistics] {
        var accumulators: [ChannelKey: Accumulator] = [:]
        var order: [ChannelKey] = []

        for sample in recording.samples {
            for reading in sample.readings where reading.hasValue && reading.value.isFinite {
                let key = ChannelKey(probeID: sample.probeID, channelId: reading.channelId)
                if var accumulator = accumulators[key] {
                    accumulator.add(reading.value, date: sample.timestamp)
                    accumulators[key] = accumulator
                } else {
                    accumulators[key] = Accumulator(
                        first: reading.value,
                        date: sample.timestamp,
                        label: reading.label
                    )
                    order.append(key)
                }
            }
        }

        return order.compactMap { key in
            guard let accumulator = accumulators[key] else { return nil }
            let probe = recording.probeIdentity(for: key.probeID)
            let descriptor = registry.descriptor(
                forChannelId: key.channelId,
                modelIdentifier: probe.instrument.modelIdentifier
            )
            let fallback = TestoChannelRegistry.fallbackDescriptor(forChannelId: key.channelId)
            let name = descriptor?.name ?? accumulator.label ?? fallback.name
            let unit = descriptor?.unit
                ?? accumulator.label.map(TestoPropertyChannel.unit(for:))
                ?? fallback.unit
            return ChannelStatistics(
                key: key,
                probe: probe,
                name: name,
                unit: unit,
                count: accumulator.count,
                minimum: accumulator.minimum,
                maximum: accumulator.maximum,
                average: Float(accumulator.sum / Double(accumulator.count)),
                last: accumulator.last,
                lastDate: accumulator.lastDate
            )
        }
    }

    /// Statistics grouped by probe, in the start order of the recording.
    public static func groups(
        recording: MeasurementRecording,
        registry: TestoChannelRegistry = .empty
    ) -> [RecordingProbeGroup] {
        let statistics = channels(recording: recording, registry: registry)

        var probeOrder: [String?] = recording.probes.map { Optional($0.id) }
        for key in statistics.map(\.key) where !probeOrder.contains(where: { $0 == key.probeID }) {
            probeOrder.append(key.probeID)
        }

        return probeOrder.map { probeID in
            RecordingProbeGroup(
                probe: recording.probeIdentity(for: probeID),
                probeID: probeID,
                sampleCount: recording.sampleCount(for: probeID),
                channels: statistics.filter { $0.key.probeID == probeID }
            )
        }
    }

    private struct Accumulator {
        var count: Int
        var minimum: Float
        var maximum: Float
        var sum: Double
        var last: Float
        var lastDate: Date
        var label: String?

        init(first value: Float, date: Date, label: String?) {
            count = 1
            minimum = value
            maximum = value
            sum = Double(value)
            last = value
            lastDate = date
            self.label = label
        }

        mutating func add(_ value: Float, date: Date) {
            count += 1
            minimum = min(minimum, value)
            maximum = max(maximum, value)
            sum += Double(value)
            last = value
            lastDate = date
        }
    }
}
