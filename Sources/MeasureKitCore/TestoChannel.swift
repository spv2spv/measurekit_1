import Foundation

/// Physical quantity of a measurement channel.
public enum TestoQuantity: String, Codable, Sendable, CaseIterable {
    case temperature
    case surfaceTemperature
    case humidity
    case dewPoint
    case pressure
    case differentialPressure
    case velocity
    case volumeFlow
    case massFlow
    case windSpeed
    case electricalCurrent
    case electricalVoltage
    case electricalResistance
    case power
    case energy
    case illuminance
    case soundLevel
    case carbonDioxide
    case oxygen
    case gasQuality
    case radiation
    case unknown

    /// Unknown quantities decode to `.unknown` instead of failing the whole
    /// registry: a profile written for a newer build must not be dropped.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TestoQuantity(rawValue: raw) ?? .unknown
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Description of a single channel of an instrument.
public struct TestoChannelDescriptor: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Numeric identifier as transmitted by the instrument.
    public let channelId: UInt32
    /// Human readable channel name, e.g. `T1` or `Humidity`.
    public let name: String
    /// Unit of the value, e.g. `°C`.
    public let unit: String
    /// Physical quantity the channel measures.
    public let quantity: TestoQuantity
    /// Optional ZIV mapping id used by the Testo JSON format.
    public let xmlid: String?

    public init(
        channelId: UInt32,
        name: String,
        unit: String,
        quantity: TestoQuantity = .unknown,
        xmlid: String? = nil
    ) {
        self.channelId = channelId
        self.name = name
        self.unit = unit
        self.quantity = quantity
        self.xmlid = xmlid
    }

    public var id: UInt32 { channelId }
}

/// Channel descriptions of the known instrument models.
///
/// The numeric channel identifiers of the testo instruments are not part of
/// any public specification, so the table is filled per model from observed
/// traffic. `Docs/DEVICE_PROFILES.md` describes how to capture it.
public struct TestoChannelRegistry: Codable, Equatable, Sendable {
    /// Channels per model identifier.
    public var profiles: [String: [TestoChannelDescriptor]]

    public init(profiles: [String: [TestoChannelDescriptor]] = [:]) {
        self.profiles = profiles
    }

    /// An empty registry; every channel is reported with a generic name.
    public static let empty = TestoChannelRegistry()

    /// Loads a registry from its JSON representation.
    public static func load(from data: Data) throws -> TestoChannelRegistry {
        try JSONDecoder().decode(TestoChannelRegistry.self, from: data)
    }

    /// Returns the channels of a model, trying an exact, a case-insensitive
    /// and finally a prefix match on the model identifier.
    public func channels(forModel modelIdentifier: String) -> [TestoChannelDescriptor] {
        if let exact = profiles[modelIdentifier] { return exact }
        let lowered = modelIdentifier.lowercased()
        if let match = profiles.first(where: { $0.key.lowercased() == lowered }) {
            return match.value
        }
        // The longest prefix wins, so "testo 550s" is not captured by "testo"
        // and the result does not depend on dictionary ordering.
        let candidates = profiles
            .filter { !$0.key.isEmpty && lowered.hasPrefix($0.key.lowercased()) }
            .sorted { $0.key.count > $1.key.count }
        return candidates.first?.value ?? []
    }

    /// Returns the description of a channel of a model, if it is known.
    public func descriptor(forChannelId channelId: UInt32, modelIdentifier: String?) -> TestoChannelDescriptor? {
        guard let modelIdentifier else { return nil }
        return channels(forModel: modelIdentifier).first { $0.channelId == channelId }
    }

    /// Returns a generic description for a channel that is not in the table.
    public static func fallbackDescriptor(forChannelId channelId: UInt32) -> TestoChannelDescriptor {
        TestoChannelDescriptor(
            channelId: channelId,
            name: "Channel \(channelId)",
            unit: "",
            quantity: .unknown
        )
    }
}
