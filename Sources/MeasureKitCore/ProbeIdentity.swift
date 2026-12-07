import Foundation

/// Identity of one probe that contributed to a recording.
///
/// The technical key is the peripheral identifier, which is known before the
/// first measurement arrives and stays the same between launches of the
/// application on one phone. Model and serial number are the human readable
/// identity used in reports; they may be filled in only after the probe has
/// answered the identity properties, so a recording snapshots them at start.
public struct ProbeIdentity: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Stable technical key of the probe (the peripheral identifier).
    public let id: String

    /// Model, serial number, firmware and device identifier of the probe.
    public var instrument: TestoInstrumentIdentity

    public init(id: String, instrument: TestoInstrumentIdentity) {
        self.id = id
        self.instrument = instrument
    }

    /// Name the probe advertised.
    public var displayName: String { instrument.displayName }

    /// Short model identifier, e.g. `915i`.
    public var modelIdentifier: String { instrument.modelIdentifier }

    /// Serial number, when the probe reported one.
    public var serialNumber: String? { instrument.serialNumber }

    /// Compact label used in tables and file names, e.g. `915i S/N 83237649`.
    public var shortLabel: String {
        var parts: [String] = []
        let model = instrument.modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append(model.isEmpty ? instrument.displayName : model)
        if let serial = instrument.serialNumber?.trimmingCharacters(in: .whitespacesAndNewlines),
           !serial.isEmpty {
            parts.append("S/N \(serial)")
        }
        return parts.joined(separator: " ")
    }

    /// Label for reports: the advertised name and the compact label when they
    /// differ, so the reader sees both the product name and model/serial.
    public var reportLabel: String {
        let name = instrument.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let short = shortLabel
        guard !name.isEmpty, name != short else { return short }
        return "\(name) · \(short)"
    }
}
