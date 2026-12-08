import Foundation
import MeasureKitBLE
import MeasureKitCore

/// Keeps every connected probe alive at the same time.
///
/// The manager owns one `ProbeConnection` per probe. Connecting a second probe
/// does not close the first one; every probe keeps its own transport, session,
/// channels and history. The active probe is the one the screens show.
///
/// The class is independent of CoreBluetooth: the application hands it the
/// transports of the central and tells it which probe to open or close, so the
/// whole multi-probe behaviour is testable with a mock transport.
public final class ProbeManager {
    /// All probes that are connected or being connected, in connection order.
    public private(set) var connectedProbes: [ProbeConnection] = []

    /// The probe the screens show; `nil` when no probe is connected.
    public private(set) var activeProbeID: UUID?

    /// Settings a new probe starts with. The application loads the stored
    /// settings of the probe model here.
    public var configurationProvider: ((TestoBLEDevice) -> MeasurementConfiguration)?

    /// Called when a probe has to be connected by the central.
    public var onConnectRequest: ((TestoBLEDevice) -> Void)?

    /// Called when a connection attempt has to be cancelled before the central
    /// handed the transport over.
    public var onDisconnectRequest: ((TestoBLEDevice) -> Void)?

    /// Called whenever the list of probes, the active probe or the data of the
    /// active probe changed.
    public var onChange: (() -> Void)?

    /// Called for every decoded measurement, together with the probe it belongs
    /// to.
    public var onMeasurement: ((ProbeConnection, TestoMeasurementSet, Date) -> Void)?

    /// Called for every decoded property reply.
    public var onPropertyReply: ((ProbeConnection, TestoPropertyReply) -> Void)?

    /// Called for every frame, including frames the session does not decode.
    public var onRawFrame: ((ProbeConnection, TestoFrame) -> Void)?

    /// Called for every decoded measurement of any probe, including probes that
    /// are not active. The overview of all probes uses it to refresh.
    public var onProbeUpdate: ((ProbeConnection) -> Void)?

    /// Called for protocol problems that did not stop the session.
    public var onProtocolError: ((ProbeConnection, String) -> Void)?

    /// Called for every state change of one probe.
    public var onStateChange: ((ProbeConnection, TestoConnectionState) -> Void)?

    /// Called for link errors, so the application can show them once.
    public var onError: ((String) -> Void)?

    /// Scheduler of the new sessions; tests replace it with an immediate one.
    public var sessionScheduler: TestoScheduler = MainQueueScheduler()

    /// Number of points kept per channel.
    private let historyLimit: Int

    public init(historyLimit: Int = 600) {
        self.historyLimit = historyLimit
    }

    // MARK: - Lookup

    /// The probe with the given peripheral identifier.
    public func probe(id: UUID) -> ProbeConnection? {
        connectedProbes.first { $0.id == id }
    }

    /// The probe the screens show.
    public var activeProbe: ProbeConnection? {
        guard let activeProbeID = activeProbeID else { return nil }
        return probe(id: activeProbeID)
    }

    // MARK: - Connecting

    /// Connects a probe and makes it active.
    ///
    /// A probe that is already connected (or being connected) is not opened a
    /// second time: the call only makes it active and other probes stay
    /// untouched.
    public func connect(to device: TestoBLEDevice) {
        if probe(id: device.id) != nil {
            activate(device.id)
            return
        }

        let connection = ProbeConnection(
            device: device,
            configuration: configurationProvider?(device) ?? .default
        )
        connectedProbes.append(connection)
        activeProbeID = connection.id
        onChange?()
        onConnectRequest?(device)
    }

    /// Creates the protocol session of a probe whose link is now available.
    ///
    /// The central hands the transport over before the GATT setup finishes, so
    /// the session subscribes to it before the transport reports that the link
    /// is ready.
    public func transportReady(_ transport: TestoTransport) {
        guard let connection = probe(id: transport.identifier) else {
            // The probe was closed while the link was being opened; the
            // transport must not keep the peripheral connected.
            transport.disconnect()
            return
        }
        // The same transport is only wired once; a reconnect brings a new one.
        if connection.session != nil, connection.transport === transport { return }

        connection.transport = transport

        let session = TestoSession(transport: transport)
        session.scheduler = sessionScheduler
        connection.session = session

        session.onMeasurement = { [weak self, weak connection] measurement, date in
            guard let self, let connection else { return }
            self.receive(measurement, at: date, probe: connection)
        }

        session.onPropertyReply = { [weak self, weak connection] reply in
            guard let self, let connection else { return }
            self.handle(reply, probe: connection)
        }

        session.onStateChange = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            self.handle(state, probe: connection)
        }

        session.onProtocolError = { [weak self, weak connection] error in
            guard let self, let connection else { return }
            self.handle(error, probe: connection)
        }

        session.onRawFrame = { [weak self, weak connection] frame in
            guard let self, let connection else { return }

            // A valid frame means the session is alive again; a transient
            // checksum error from one lost notification must not stay on the
            // diagnostics screen forever.
            if connection.lastProtocolError != nil {
                connection.lastProtocolError = nil
                if connection.id == self.activeProbeID {
                    self.onChange?()
                }
            }

            self.onRawFrame?(connection, frame)
        }

        session.start(identifier: transport.identifier)
        onChange?()
    }

    /// Removes a probe whose link ended.
    public func transportDisconnected(_ transport: TestoTransport) {
        guard let connection = probe(id: transport.identifier) else { return }
        connection.transport = nil
        connection.session = nil
        remove(connection)
    }

    // MARK: - Active probe

    /// Makes the probe the one the screens show.
    public func activate(_ probeID: UUID) {
        guard probe(id: probeID) != nil, activeProbeID != probeID else { return }
        activeProbeID = probeID
        onChange?()
    }

    // MARK: - Disconnecting

    /// Stops the session of one probe and removes it; the other probes keep
    /// running.
    public func disconnect(_ probeID: UUID) {
        guard let connection = probe(id: probeID) else { return }
        let session = connection.session
        remove(connection)

        if let session {
            session.stop()
        } else {
            // The link is still being opened and has no session yet.
            onDisconnectRequest?(connection.device)
        }
    }

    /// Marks a probe whose link attempt failed without a transport.
    public func fail(_ probeID: UUID, reason: String) {
        guard let connection = probe(id: probeID) else { return }
        connection.state = .failed(reason)
        connection.lastProtocolError = reason
        onStateChange?(connection, .failed(reason))
        onError?(reason)

        // The probe is removed so the next attempt starts with a fresh link
        // instead of a dead session.
        let session = connection.session
        remove(connection)
        if let session {
            session.stop()
        } else {
            onDisconnectRequest?(connection.device)
        }
    }

    // MARK: - Session callbacks

    private func receive(_ measurements: TestoMeasurementSet, at date: Date, probe connection: ProbeConnection) {
        guard isManaged(connection) else { return }

        connection.lastMeasurementAt = date
        connection.lastProtocolError = nil

        for reading in measurements.readings {
            connection.readings[reading.channelId] = reading

            guard reading.hasValue else { continue }
            var points = connection.history[reading.channelId, default: []]
            points.append(ChannelPoint(date: date, value: reading.value))
            if points.count > historyLimit {
                points.removeFirst(points.count - historyLimit)
            }
            connection.history[reading.channelId] = points
        }

        onMeasurement?(connection, measurements, date)
        onProbeUpdate?(connection)

        // Only the active probe changes what the mirrored single-probe screens
        // show. The overview of all probes listens to onProbeUpdate instead.
        if connection.id == activeProbeID {
            onChange?()
        }
    }

    private func handle(_ state: TestoConnectionState, probe connection: ProbeConnection) {
        guard isManaged(connection) else { return }

        connection.state = state
        onStateChange?(connection, state)

        switch state {
        case .ready:
            requestIdentity(for: connection)
        case .failed(let reason):
            // A failed link is closed and forgotten: the next attempt has to
            // start with a fresh session.
            connection.lastProtocolError = reason
            onError?(reason)
            let session = connection.session
            remove(connection)
            session?.stop()
            return
        case .disconnected:
            // The link ended; the probe cannot be used any more.
            remove(connection)
            return
        default:
            break
        }

        onChange?()
    }

    private func handle(_ reply: TestoPropertyReply, probe connection: ProbeConnection) {
        guard isManaged(connection) else { return }

        // String valued properties are `u32 length + bytes`, the same shape the
        // request uses.
        var reader = ByteReader(reply.rawValue)
        if let value = try? reader.readString(), !value.isEmpty, var identity = connection.instrument {
            switch reply.property {
            case "FirmwareVersion", "BleFirmwareVersion":
                identity.firmwareVersion = value
            case "Serial":
                identity.serialNumber = value
            default:
                break
            }
            connection.instrument = identity
        }

        onPropertyReply?(connection, reply)
        onChange?()
    }

    private func handle(_ error: Error, probe connection: ProbeConnection) {
        guard isManaged(connection) else { return }
        let message = error.localizedDescription
        connection.lastProtocolError = message
        onProtocolError?(connection, message)
        onChange?()
    }

    /// Reads the serial number when the advertisement did not carry one.
    ///
    /// Smart probes advertise model and serial, so they need no property read
    /// at all. The longer reads are deliberately not sent: a DeviceInfo frame
    /// is 24 bytes and a FirmwareVersion frame is 29 bytes, while the write
    /// characteristic of some probes (115i) only takes 20 and answers
    /// "attribute is not long". The firmware version stays unknown until a
    /// read that respects the write limit is available.
    private func requestIdentity(for connection: ProbeConnection) {
        guard let session = connection.session else { return }
        if connection.instrument?.serialNumber == nil {
            // The Serial request frame is exactly 20 bytes and fits.
            session.readProperty("Serial")
        }
    }

    // MARK: - Helpers

    @discardableResult
    private func remove(_ connection: ProbeConnection) -> Bool {
        let countBefore = connectedProbes.count
        connectedProbes.removeAll { $0.id == connection.id }
        guard connectedProbes.count != countBefore else { return false }

        if activeProbeID == connection.id {
            // Keep a working probe active instead of leaving the screens empty
            // while another probe still measures.
            activeProbeID = connectedProbes.last?.id
        }

        onChange?()
        return true
    }

    private func isManaged(_ connection: ProbeConnection) -> Bool {
        connectedProbes.contains { $0 === connection }
    }
}
