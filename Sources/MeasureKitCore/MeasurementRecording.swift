import Foundation

/// One measurement frame with a timestamp.
public struct MeasurementSample: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let readings: [TestoChannelReading]

    public init(id: UUID = UUID(), timestamp: Date, readings: [TestoChannelReading]) {
        self.id = id
        self.timestamp = timestamp
        self.readings = readings
    }
}

/// A recorded measurement session of one instrument.
public struct MeasurementRecording: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var instrument: TestoInstrumentIdentity
    public var startedAt: Date
    public var samples: [MeasurementSample]

    public init(
        id: UUID = UUID(),
        title: String,
        instrument: TestoInstrumentIdentity,
        startedAt: Date,
        samples: [MeasurementSample] = []
    ) {
        self.id = id
        self.title = title
        self.instrument = instrument
        self.startedAt = startedAt
        self.samples = samples
    }

    /// Channel identifiers that appear in the recording.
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

    /// Where the running recording is snapshotted, so that a termination in
    /// the background does not lose it.
    private var activeSnapshotURL: URL? {
        fileURL?.appendingPathExtension("active")
    }

    public init(fileURL: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
    }

    /// Starts a new recording for an instrument.
    ///
    /// A recording that is still running is finished first, so its samples are
    /// never lost silently.
    @discardableResult
    public func startRecording(
        title: String,
        instrument: TestoInstrumentIdentity
    ) -> MeasurementRecording {
        if activeRecording != nil {
            stopRecording()
        }
        let recording = MeasurementRecording(
            title: title,
            instrument: instrument,
            startedAt: now()
        )
        activeRecording = recording
        onChange?()
        return recording
    }

    /// Appends a measurement frame to the active recording.
    public func append(_ readings: [TestoChannelReading], timestamp: Date = Date()) {
        // Mutating through the optional avoids copying the whole sample array
        // on every frame (copy-on-write would copy once per append).
        activeRecording?.samples.append(MeasurementSample(timestamp: timestamp, readings: readings))
    }

    /// Finishes the active recording and stores it.
    @discardableResult
    public func stopRecording() -> MeasurementRecording? {
        guard let recording = activeRecording else { return nil }
        activeRecording = nil
        recordings.insert(recording, at: 0)
        onChange?()
        persist()
        removeActiveSnapshot()
        return recording
    }

    /// Writes the running recording to disk without finishing it.
    public func persistActiveSnapshot() {
        guard let url = activeSnapshotURL, let recording = activeRecording else { return }
        let encoder = makeEncoder()
        guard let data = try? encoder.encode(recording) else { return }
        try? data.write(to: url, options: .atomic)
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
        guard let data = try? Data(contentsOf: fileURL) else { return }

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

        guard var stored = try? decoder.decode([MeasurementRecording].self, from: data) else {
            return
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
