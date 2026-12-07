import Foundation

/// State of the connection to an instrument.
public enum TestoConnectionState: Equatable, Sendable {
    /// Nothing is running.
    case idle
    /// The instrument is being looked for.
    case discovering
    /// The link is being established.
    case connecting
    /// The link is up and the handshake may be sent.
    case ready
    /// The link is down.
    case disconnected
    /// The link failed with the given reason.
    case failed(String)
}

/// Transport that carries the testo frame protocol over a link.
///
/// The protocol implementation lives in `MeasureKitCore` and is therefore
/// independent of the concrete radio technology. `MeasureKitBLE` provides
/// the CoreBluetooth implementation.
///
/// The protocol supports several observers because two independent parts of
/// the app need the same events: the session reacts to the state changes, and
/// the Bluetooth manager has to know when a link comes up or goes down.
public protocol TestoTransport: AnyObject {
    /// Identifier of the peripheral the transport belongs to.
    ///
    /// The multi-probe manager uses it to hand the transport to the right
    /// `ProbeConnection`.
    var identifier: UUID { get }
    /// Called whenever the connection state changes.
    var onStateChange: ((TestoConnectionState) -> Void)? { get set }
    /// Called with every chunk of received bytes.
    var onData: (([UInt8]) -> Void)? { get set }

    /// Registers an additional observer for connection state changes.
    func addStateObserver(_ observer: @escaping (TestoConnectionState) -> Void)
    /// Registers an additional observer for received bytes.
    func addDataObserver(_ observer: @escaping ([UInt8]) -> Void)

    /// Opens the link to the instrument with the given identifier.
    func connect(to identifier: UUID)
    /// Closes the link.
    func disconnect()
    /// Sends raw bytes to the instrument.
    func send(_ bytes: [UInt8])
}

/// Runs the delayed second part of the handshake.
///
/// A protocol instead of a closure keeps the call site free of nested
/// closure types and makes the timing testable.
public protocol TestoScheduler: AnyObject {
    /// Executes `work` after `delay` seconds.
    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void)
}

/// Scheduler that runs the work on the main queue.
public final class MainQueueScheduler: TestoScheduler {
    public init() {}

    public func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

/// Drives one instrument session: handshake, property reads and measurements.
///
/// The session owns the frame parser and the handshake state machine. It is
/// transport agnostic, so it can be tested without any radio hardware.
public final class TestoSession {
    /// Called for every decoded measurement frame.
    public var onMeasurement: ((TestoMeasurementSet, Date) -> Void)?
    /// Called for every decoded property reply.
    public var onPropertyReply: ((TestoPropertyReply) -> Void)?
    /// Called whenever the session state changes.
    public var onStateChange: ((TestoConnectionState) -> Void)?
    /// Called for protocol level problems that did not stop the session.
    public var onProtocolError: ((Error) -> Void)?
    /// Called for every frame, including frames the session does not decode.
    /// Used by the diagnostic screen.
    public var onRawFrame: ((TestoFrame) -> Void)?

    /// Current state of the session.
    public private(set) var state: TestoConnectionState = .idle

    /// Delay between the two handshake groups.
    ///
    /// The instrument expects the re-subscribe shortly after the first
    /// handshake; the published capture shows a gap of a few hundred
    /// milliseconds.
    public var resubscribeDelay: TimeInterval = 0.5

    /// Scheduler used for the delayed re-subscribe.
    public var scheduler: TestoScheduler = MainQueueScheduler()

    private let transport: TestoTransport
    private let parser = TestoFrameParser()
    private var nextSequence: UInt8 = 0
    private var handshakeFinished = false
    /// Bumped on every `start`, so a delayed resubscribe cannot land on a
    /// newer connection.
    private var handshakeGeneration = 0

    public init(transport: TestoTransport) {
        self.transport = transport
        transport.addStateObserver { [weak self] state in
            self?.handle(state)
        }
        transport.addDataObserver { [weak self] bytes in
            self?.handle(bytes)
        }
    }

    /// Opens the connection to the instrument.
    public func start(identifier: UUID) {
        handshakeGeneration &+= 1
        handshakeFinished = false
        nextSequence = 0
        parser.reset()
        transport.connect(to: identifier)
    }

    /// Closes the connection.
    public func stop() {
        transport.disconnect()
    }

    /// Requests a named property from the instrument.
    public func readProperty(_ name: String) {
        let sequence = nextSequence
        nextSequence &+= 1
        let frame = TestoHandshake.readProperty(name: name, sequence: sequence)
        send(frame)
    }

    /// Sends a frame to the instrument.
    public func send(_ frame: TestoFrame) {
        transport.send(frame.encoded())
    }

    // MARK: - Transport callbacks

    private func handle(_ newState: TestoConnectionState) {
        TestoLog.session.notice("state \(String(describing: newState), privacy: .public)")
        state = newState
        onStateChange?(newState)

        switch newState {
        case .ready:
            sendHandshake()
        case .idle, .disconnected, .failed:
            handshakeFinished = false
            parser.reset()
        case .discovering, .connecting:
            break
        }
    }

    private func handle(_ bytes: [UInt8]) {
        let frames: [TestoFrame]
        do {
            frames = try parser.consume(bytes)
        } catch {
            // The parser discards the corrupt frame itself; the session keeps
            // running and waits for the next notification.
            onProtocolError?(error)
            return
        }

        for frame in frames {
            TestoLog.session.debug(
                "frame cmd=0x\(String(frame.command, radix: 16), privacy: .public) seq=\(frame.sequence) bytes=\(frame.payload.count)"
            )
            onRawFrame?(frame)
            do {
                switch frame.command {
                case TestoCommand.notification.rawValue:
                    // A notification may carry any property; only the one with
                    // the readings is decoded and the others are expected.
                    var probe = ByteReader(frame.payload)
                    guard let name = try? probe.readString() else { break }

                    if name == TestoMeasurementDecoder.valuesProperty {
                        let measurements = try TestoMeasurementDecoder.decodeValues(payload: frame.payload)
                        onMeasurement?(measurements, Date())
                    } else if TestoPropertyChannel.measurands.contains(name) {
                        let reading = try TestoMeasurementDecoder.decodePropertyValue(payload: frame.payload)
                        onMeasurement?(TestoMeasurementSet(property: name, readings: [reading]), Date())
                    } else {
                        TestoLog.session.debug("notification \(name, privacy: .public) ignored")
                    }
                case TestoCommand.success.rawValue:
                    let reply = try TestoProperty.decodeReply(payload: frame.payload)
                    onPropertyReply?(reply)
                default:
                    break
                }
            } catch {
                // A frame we cannot decode must not swallow the rest of the chunk.
                let hex = frame.payload.map { String(format: "%02x", $0) }.joined()
                TestoLog.session.error(
                    "decode failed: \(error.localizedDescription, privacy: .public) payload=\(hex, privacy: .public)"
                )
                onProtocolError?(error)
            }
        }
    }

    // MARK: - Handshake

    private func sendHandshake() {
        guard !handshakeFinished else { return }
        TestoLog.session.notice("handshake start")
        handshakeFinished = true

        for frame in TestoHandshake.startupSequence() {
            send(frame)
        }
        // The handshake already used flags 0x00 and the resubscribe group uses
        // 0x01/0x04; property reads start after them.
        nextSequence = 0x05

        let delay = resubscribeDelay
        let generation = handshakeGeneration
        scheduler.schedule(after: delay) { [weak self] in
            guard let self,
                  self.state == .ready,
                  self.handshakeGeneration == generation
            else { return }
            for frame in TestoHandshake.resubscribeSequence() {
                self.send(frame)
            }
        }
    }
}
