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
public final class RecordingStore: @unchecked Sendable {
    /// All known recordings, newest first.
    public private(set) var recordings: [MeasurementRecording] = []

    /// The recording that is currently being written, if any.
    public private(set) var activeRecording: MeasurementRecording?

    /// Called whenever the list of recordings changes.
    public var onChange: (() -> Void)?

    private let fileURL: URL?
    private let now: () -> Date

    public init(fileURL: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
    }

    /// Starts a new recording for an instrument.
    @discardableResult
    public func startRecording(
        title: String,
        instrument: TestoInstrumentIdentity
    ) -> MeasurementRecording {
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
        guard var recording = activeRecording else { return }
        recording.samples.append(MeasurementSample(timestamp: timestamp, readings: readings))
        activeRecording = recording
    }

    /// Finishes the active recording and stores it.
    @discardableResult
    public func stopRecording() -> MeasurementRecording? {
        guard let recording = activeRecording else { return nil }
        activeRecording = nil
        recordings.insert(recording, at: 0)
        onChange?()
        persist()
        return recording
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
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let stored = try? decoder.decode([MeasurementRecording].self, from: data) {
            recordings = stored
            onChange?()
        }
    }

    /// Writes the recordings to disk.
    public func persist() {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(recordings) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
