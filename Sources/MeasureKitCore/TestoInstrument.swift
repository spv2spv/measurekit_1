import Foundation

/// Identity of a connected instrument.
public struct TestoInstrumentIdentity: Codable, Equatable, Hashable, Sendable {
    /// Name shown in the user interface.
    public var displayName: String
    /// Model identifier, e.g. `testo 550s` or `Smart Probes`.
    public var modelIdentifier: String
    /// Serial number, when the instrument reports one.
    public var serialNumber: String?
    /// Firmware version, when the instrument reports one.
    public var firmwareVersion: String?
    /// Stable identifier of the instrument used by the Testo JSON format.
    public var deviceIdentifier: String?

    public init(
        displayName: String,
        modelIdentifier: String,
        serialNumber: String? = nil,
        firmwareVersion: String? = nil,
        deviceIdentifier: String? = nil
    ) {
        self.displayName = displayName
        self.modelIdentifier = modelIdentifier
        self.serialNumber = serialNumber
        self.firmwareVersion = firmwareVersion
        self.deviceIdentifier = deviceIdentifier
    }
}
