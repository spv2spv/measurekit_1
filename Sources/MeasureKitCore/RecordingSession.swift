import Foundation

/// One recording that collects the frames of several probes.
///
/// The session owns the list of probes that write into the recording and
/// forwards every frame with its probe id to the store. It is deliberately
/// independent of CoreBluetooth and SwiftUI: the application calls
/// `probeDisconnected` when a link ends, and the same behaviour is testable
/// with a plain `RecordingStore`.
public final class RecordingSession {
    /// All probes that started the recording, in start order.
    public private(set) var participants: [ProbeIdentity] = []

    /// Probes that still deliver frames; a disconnected probe is removed.
    public private(set) var writingProbeIDs: Set<String> = []

    /// Whether a recording is being written.
    public private(set) var isActive = false

    private let store: RecordingStore

    public init(store: RecordingStore) {
        self.store = store
    }

    /// Starts a recording on the primary probe and every additional one.
    ///
    /// A recording that is still running is finished first, so samples are
    /// never lost silently.
    @discardableResult
    public func start(
        title: String,
        primary: ProbeIdentity,
        additional: [ProbeIdentity] = []
    ) -> MeasurementRecording? {
        if isActive {
            stop()
        }

        var identities = [primary]
        for probe in additional where !identities.contains(where: { $0.id == probe.id }) {
            identities.append(probe)
        }

        let recording = store.startRecording(
            title: title,
            instrument: primary.instrument,
            probes: identities
        )
        participants = identities
        writingProbeIDs = Set(identities.map(\.id))
        isActive = true
        return recording
    }

    /// Appends a frame of one probe; a probe that does not write is ignored.
    public func append(
        _ readings: [TestoChannelReading],
        from probeID: String,
        timestamp: Date = Date()
    ) {
        guard isActive, writingProbeIDs.contains(probeID) else { return }
        store.append(readings, probeID: probeID, timestamp: timestamp)
    }

    /// Removes a probe whose link ended.
    ///
    /// The probe keeps its place in `participants`, so the finished recording
    /// still shows that it contributed; only new frames stop. Returns `true`
    /// when the last writing probe is gone and the recording was finished.
    @discardableResult
    public func probeDisconnected(_ probeID: String) -> Bool {
        guard isActive, writingProbeIDs.remove(probeID) != nil else { return false }
        if writingProbeIDs.isEmpty {
            stop()
            return true
        }
        return false
    }

    /// Whether a probe currently writes into the recording.
    public func isWriting(_ probeID: String) -> Bool {
        isActive && writingProbeIDs.contains(probeID)
    }

    /// Finishes the recording and stores it.
    @discardableResult
    public func stop() -> MeasurementRecording? {
        guard isActive else { return nil }
        isActive = false
        let recording = store.stopRecording()
        participants = []
        writingProbeIDs = []
        return recording
    }
}
