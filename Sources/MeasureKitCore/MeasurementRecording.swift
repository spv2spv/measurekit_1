import Foundation

/// One measurement frame with a timestamp.
public struct MeasurementSample: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    /// Probe that sent the frame; `nil` in recordings written before channels
    /// were bound to probes.
    public let probeID: String?
    public let readings: [TestoChannelReading]

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        probeID: String? = nil,
        readings: [TestoChannelReading]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.probeID = probeID
        self.readings = readings
    }
}

/// A recorded measurement session, possibly of several probes.
public struct MeasurementRecording: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    /// Primary probe of the recording.
    ///
    /// It is the first participant for recordings made by this version and the
    /// only instrument of a recording written before probes were bound to
    /// channels. The field stays stored so old files keep their shape.
    public var instrument: TestoInstrumentIdentity
    /// Every probe that contributed to this recording, in start order.
    ///
    /// Empty for recordings written before the multi-probe stage; such a
    /// recording used exactly one instrument (`instrument`).
    public var probes: [ProbeIdentity]
    public var startedAt: Date
    public var samples: [MeasurementSample]

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case instrument
        case probes
        case startedAt
        case samples
    }

    public init(
        id: UUID = UUID(),
        title: String,
        instrument: TestoInstrumentIdentity,
        probes: [ProbeIdentity] = [],
        startedAt: Date,
        samples: [MeasurementSample] = []
    ) {
        self.id = id
        self.title = title
        self.instrument = instrument
        self.probes = probes
        self.startedAt = startedAt
        self.samples = samples
    }

    /// Reads recordings of both shapes: with and without probe bindings.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        instrument = try container.decode(TestoInstrumentIdentity.self, forKey: .instrument)
        probes = try container.decodeIfPresent([ProbeIdentity].self, forKey: .probes) ?? []
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        samples = try container.decode([MeasurementSample].self, forKey: .samples)
    }

    /// Identities used by the screens and reports.
    ///
    /// A legacy recording has no stored probes, so its single instrument is
    /// presented as one probe instead of an empty list.
    public var probeIdentities: [ProbeIdentity] {
        if !probes.isEmpty { return probes }
        return [ProbeIdentity(id: instrument.deviceIdentifier ?? "legacy", instrument: instrument)]
    }

    /// Human readable summary of the probes, e.g. `915i S/N 1 · 605i S/N 2`.
    public var probeSummary: String {
        probeIdentities.map(\.shortLabel).joined(separator: " · ")
    }

    /// Identity for one channel key.
    ///
    /// A `nil` key belongs to the single instrument of a legacy recording; an
    /// unknown probe id falls back to the primary one instead of hiding data.
    public func probeIdentity(for probeID: String?) -> ProbeIdentity {
        if let probeID, let match = probes.first(where: { $0.id == probeID }) {
            return match
        }
        if let first = probes.first {
            return first
        }
        return ProbeIdentity(id: probeID ?? instrument.deviceIdentifier ?? "legacy", instrument: instrument)
    }

    /// Channel identifiers that appear in the recording, without probe binding.
    ///
    /// Kept for callers written before several probes were possible; new code
    /// uses `channelKeys`.
    public var channelIds: [UInt32] {
        var seen = Set<UInt32>()
        var result: [UInt32] = []
        for sample in samples {
            for reading in sample.readings where !seen.contains(reading.channelId) {
                seen.insert(reading.channelId)
                result.append(reading.channelId)
            }
        }
        return result
    }

    /// Channel keys grouped by probe: probes in start order, channels inside a
    /// probe in the order they first appeared.
    public var channelKeys: [ChannelKey] {
        var probeOrder: [String?] = probes.map { Optional($0.id) }
        for sample in samples {
            let probeID = sample.probeID
            if !probeOrder.contains(where: { $0 == probeID }) {
                probeOrder.append(probeID)
            }
        }

        var seen = Set<ChannelKey>()
        var result: [ChannelKey] = []
        for probeID in probeOrder {
            for sample in samples where sample.probeID == probeID {
                for reading in sample.readings {
                    let key = ChannelKey(probeID: probeID, channelId: reading.channelId)
                    if seen.insert(key).inserted {
                        result.append(key)
                    }
                }
            }
        }
        return result
    }

    /// Channel keys of one probe, in first-appearance order.
    public func channelKeys(for probeID: String?) -> [ChannelKey] {
        var seen = Set<ChannelKey>()
        var result: [ChannelKey] = []
        for sample in samples where sample.probeID == probeID {
            for reading in sample.readings {
                let key = ChannelKey(probeID: probeID, channelId: reading.channelId)
                if seen.insert(key).inserted {
                    result.append(key)
                }
            }
        }
        return result
    }

    /// Reading of one channel of one probe inside a sample.
    ///
    /// The probe has to match exactly, so a sample of probe A can never supply
    /// a value for a column of probe B with the same `channelId`.
    public func reading(for key: ChannelKey, in sample: MeasurementSample) -> TestoChannelReading? {
        guard sample.probeID == key.probeID else { return nil }
        return sample.readings.first { $0.channelId == key.channelId }
    }

    /// Number of samples that came from one probe.
    public func sampleCount(for probeID: String?) -> Int {
        samples.reduce(0) { $0 + ($1.probeID == probeID ? 1 : 0) }
    }
}

/// Collects recordings and persists them as JSON in the app container.
public final class RecordingStore {
    /// All known recordings, newest first.
    public private(set) var recordings: [MeasurementRecording] = []

    /// The recording that is currently being written, if any.
    public private(set) var activeRecording: MeasurementRecording?

    /// Called whenever the list of recordings changes.
    public var onChange: (() -> Void)?

    private let fileURL: URL?
    private let now: () -> Date

    /// How often the running recording is snapshotted to disk.
    private let snapshotInterval: TimeInterval = 30

    /// Moment of the last automatic snapshot.
    private var lastSnapshotAt: Date?

    /// Where the running recording is snapshotted, so that a termination in
    /// the background does not lose it.
    private var activeSnapshotURL: URL? {
        fileURL?.appendingPathExtension("active")
    }

    public init(fileURL: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
    }

    /// Starts a new recording for one or several probes.
    ///
    /// `probes` is the snapshot of the identities that write into this
    /// recording; `instrument` stays the primary one for compatibility with
    /// files written before several probes were possible.
    ///
    /// A recording that is still running is finished first, so its samples are
    /// never lost silently.
    @discardableResult
    public func startRecording(
        title: String,
        instrument: TestoInstrumentIdentity,
        probes: [ProbeIdentity] = []
    ) -> MeasurementRecording {
        if activeRecording != nil {
            stopRecording()
        }
        let recording = MeasurementRecording(
            title: title,
            instrument: instrument,
            probes: probes,
            startedAt: now()
        )
        activeRecording = recording
        lastSnapshotAt = nil
        onChange?()
        return recording
    }

    /// Appends a measurement frame of one probe to the active recording.
    public func append(
        _ readings: [TestoChannelReading],
        probeID: String? = nil,
        timestamp: Date = Date()
    ) {
        guard activeRecording != nil else { return }
        // Mutating through the optional avoids copying the whole sample array
        // on every frame (copy-on-write would copy once per append).
        activeRecording?.samples.append(
            MeasurementSample(timestamp: timestamp, probeID: probeID, readings: readings)
        )
        snapshotIfNeeded()
    }

    /// Finishes the active recording and stores it.
    @discardableResult
    public func stopRecording() -> MeasurementRecording? {
        guard let recording = activeRecording else { return nil }
        activeRecording = nil
        lastSnapshotAt = nil
        recordings.insert(recording, at: 0)
        onChange?()
        persist()
        removeActiveSnapshot()
        return recording
    }

    /// Writes the running recording to disk without finishing it.
    public func persistActiveSnapshot() {
        guard let url = activeSnapshotURL, let recording = activeRecording else { return }
        lastSnapshotAt = now()
        let encoder = makeEncoder()
        guard let data = try? encoder.encode(recording) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Snapshots the running recording at most once per `snapshotInterval`.
    private func snapshotIfNeeded() {
        guard activeRecording != nil else { return }
        let moment = now()
        if let lastSnapshotAt, moment.timeIntervalSince(lastSnapshotAt) < snapshotInterval {
            return
        }
        persistActiveSnapshot()
    }

    private func removeActiveSnapshot() {
        guard let url = activeSnapshotURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes a recording.
    public func delete(_ id: UUID) {
        recordings.removeAll { $0.id == id }
        onChange?()
        persist()
    }

    /// Removes every recording.
    public func removeAll() {
        recordings.removeAll()
        onChange?()
        persist()
    }

    /// Loads the persisted recordings from disk.
    public func load() {
        guard let fileURL else { return }

        let decoder = makeDecoder()

        // A missing list is not an error: the very first recording may exist
        // only as the snapshot of a terminated run.
        var stored: [MeasurementRecording] = []
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? decoder.decode([MeasurementRecording].self, from: data) {
            stored = decoded
        }

        // A snapshot left behind by a termination in the background becomes a
        // finished recording instead of being lost.
        if let url = activeSnapshotURL,
           let snapshotData = try? Data(contentsOf: url),
           let snapshot = try? decoder.decode(MeasurementRecording.self, from: snapshotData),
           !stored.contains(where: { $0.id == snapshot.id }) {
            stored.append(snapshot)
            removeActiveSnapshot()
        }

        recordings = stored.sorted { $0.startedAt > $1.startedAt }
        onChange?()
    }

    /// Writes the recordings to disk.
    public func persist() {
        guard let fileURL else { return }
        let encoder = makeEncoder()
        guard let data = try? encoder.encode(recordings) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func makeDecoder() -> JSONDecoder {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = fractional.date(from: text) ?? plain.date(from: text) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported date: \(text)"
            )
        }
        return decoder
    }

    private func makeEncoder() -> JSONEncoder {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
