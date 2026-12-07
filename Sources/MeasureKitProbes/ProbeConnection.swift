import Foundation
import MeasureKitBLE
import MeasureKitCore

/// One connected smart probe: its link, its protocol session and everything the
/// probe has measured.
///
/// The application keeps one connection per probe, so a measurement of one
/// probe can never overwrite the channels, the history or the settings of
/// another. `AppModel` mirrors the active connection for the screens that were
/// written before several probes were possible.
public final class ProbeConnection: Identifiable {
    /// Identifier of the peripheral.
    public let id: UUID

    /// The probe as it was found while scanning.
    public let device: TestoBLEDevice

    /// Model and serial number, known from the advertisement and completed by
    /// the property replies of the probe.
    public var instrument: TestoInstrumentIdentity?

    /// Link to the probe, once the central has handed it over.
    public var transport: TestoTransport?

    /// Protocol session of this probe.
    public var session: TestoSession?

    /// Current state of the link.
    public var state: TestoConnectionState

    /// Most recent reading of every channel of this probe.
    public var readings: [UInt32: TestoChannelReading] = [:]

    /// Recent values of every channel, for the live chart.
    public var history: [UInt32: [ChannelPoint]] = [:]

    /// Smoothed values of this probe's damping filter.
    public var smoothed: [UInt32: Float] = [:]

    /// Moment the last measurement frame of this probe arrived.
    public var lastMeasurementAt: Date?

    /// Last frame that could not be decoded, or the reason the link failed.
    public var lastProtocolError: String?

    /// Measurement settings of this probe.
    public var configuration: MeasurementConfiguration

    public init(device: TestoBLEDevice, configuration: MeasurementConfiguration = .default) {
        self.id = device.id
        self.device = device
        self.state = .connecting
        self.configuration = configuration

        // Smart probes advertise as "T915i SN:83237649", so the model and the
        // serial number are known before the first measurement.
        let model = ProbeCatalog.model(forAdvertisement: device.name)
        self.instrument = TestoInstrumentIdentity(
            displayName: model?.displayName ?? device.name,
            modelIdentifier: model?.id ?? device.name,
            serialNumber: ProbeCatalog.serialNumber(fromAdvertisement: device.name),
            firmwareVersion: nil,
            deviceIdentifier: device.id.uuidString
        )
    }

    /// Name shown for the probe: the advertised name, which carries the model
    /// and the serial number.
    public var displayName: String { device.name }

    /// `true` when the link is up and measurements may arrive.
    public var isReady: Bool { state == .ready }

    /// `true` while the link is being opened.
    public var isConnecting: Bool { state == .connecting }

    /// A readable description of the connection state.
    public var stateDescription: String { state.userDescription }
}

public extension TestoConnectionState {
    /// A readable description used by the list of connected probes and the
    /// live screen.
    var userDescription: String {
        switch self {
        case .idle:
            return "Not connected"
        case .discovering:
            return "Searching for instruments"
        case .connecting:
            return "Connecting"
        case .ready:
            return "Connected"
        case .disconnected:
            return "Disconnected"
        case .failed(let reason):
            return "Connection failed: \(reason)"
        }
    }
}
