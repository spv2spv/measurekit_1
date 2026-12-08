import Foundation

/// One channel of a smart probe.
public struct ProbeChannelSpec: Equatable, Sendable {
    /// Property name the probe sends, e.g. `Temperature`.
    public let property: String
    /// Human readable channel name.
    public let name: String
    /// Unit of the value as the probe reports it.
    public let unit: String
    /// Physical quantity.
    public let quantity: TestoQuantity
    /// Lower end of the measuring range, when known.
    public let minimum: Float?
    /// Upper end of the measuring range, when known.
    public let maximum: Float?

    public init(
        property: String,
        name: String,
        unit: String,
        quantity: TestoQuantity,
        minimum: Float? = nil,
        maximum: Float? = nil
    ) {
        self.property = property
        self.name = name
        self.unit = unit
        self.quantity = quantity
        self.minimum = minimum
        self.maximum = maximum
    }
}

/// A supported testo smart probe.
public struct ProbeModel: Identifiable, Equatable, Sendable {
    /// Short model id, e.g. `915i`.
    public let id: String
    /// Name shown in the interface, e.g. `testo 915i`.
    public let displayName: String
    /// What the probe measures.
    public let summary: String
    /// Channels the probe reports.
    public let channels: [ProbeChannelSpec]

    public init(id: String, displayName: String, summary: String, channels: [ProbeChannelSpec]) {
        self.id = id
        self.displayName = displayName
        self.summary = summary
        self.channels = channels
    }

    /// Specification of a property, when the model reports it.
    public func channel(for property: String) -> ProbeChannelSpec? {
        channels.first { $0.property.caseInsensitiveCompare(property) == .orderedSame }
    }
}

/// The smart probes the application knows about.
///
/// Smart probes have no display: everything the user sees comes from these
/// descriptions, so a model that is missing here still works but shows the raw
/// property name without a range.
public enum ProbeCatalog {
    public static let models: [ProbeModel] = [
        ProbeModel(
            id: "915i",
            displayName: "testo 915i",
            summary: "Immersion and penetration temperature probe.",
            channels: [
                ProbeChannelSpec(
                    property: "Temperature",
                    name: "Temperature",
                    unit: "°C",
                    quantity: .temperature,
                    minimum: -50,
                    maximum: 400
                ),
            ]
        ),
        ProbeModel(
            id: "115i",
            displayName: "testo 115i",
            summary: "Clamp thermometer for pipe temperatures.",
            channels: [
                ProbeChannelSpec(
                    property: "LineTemperature",
                    name: "Pipe temperature",
                    unit: "°C",
                    quantity: .temperature,
                    minimum: -40,
                    maximum: 150
                ),
            ]
        ),
        ProbeModel(
            id: "549i",
            displayName: "testo 549i",
            summary: "High pressure probe for refrigeration systems.",
            channels: [
                ProbeChannelSpec(
                    property: "Pressure",
                    name: "Pressure",
                    unit: "bar",
                    quantity: .pressure,
                    minimum: 0,
                    maximum: 60
                ),
            ]
        ),
        ProbeModel(
            id: "510i",
            displayName: "testo 510i",
            summary: "Differential pressure probe.",
            channels: [
                ProbeChannelSpec(
                    property: "DifferentialPressure",
                    name: "Differential pressure",
                    unit: "hPa",
                    quantity: .differentialPressure,
                    minimum: -150,
                    maximum: 150
                ),
            ]
        ),
        ProbeModel(
            id: "605i",
            displayName: "testo 605i",
            summary: "Thermo-hygrometer for room temperature and humidity.",
            channels: [
                ProbeChannelSpec(
                    property: "Temperature",
                    name: "Temperature",
                    unit: "°C",
                    quantity: .temperature,
                    minimum: -20,
                    maximum: 60
                ),
                ProbeChannelSpec(
                    property: "Humidity",
                    name: "Humidity",
                    unit: "%RH",
                    quantity: .humidity,
                    minimum: 0,
                    maximum: 100
                ),
            ]
        ),
        ProbeModel(
            id: "405i",
            displayName: "testo 405i",
            summary: "Hot wire anemometer for air velocity and volume flow.",
            channels: [
                ProbeChannelSpec(
                    property: "Velocity",
                    name: "Air velocity",
                    unit: "m/s",
                    quantity: .velocity,
                    minimum: 0,
                    maximum: 30
                ),
                ProbeChannelSpec(
                    property: "Temperature",
                    name: "Temperature",
                    unit: "°C",
                    quantity: .temperature,
                    minimum: -20,
                    maximum: 60
                ),
            ]
        ),
    ]

    /// Model for a short id such as `915i`.
    public static func model(id: String) -> ProbeModel? {
        models.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    /// Model detected from the advertised name.
    ///
    /// Probes advertise as `T915i SN:83237649`, sometimes without the serial.
    public static func model(forAdvertisement name: String) -> ProbeModel? {
        guard let range = name.range(of: #"T\d{3}i"#, options: .regularExpression) else {
            return nil
        }
        let token = String(name[range]).dropFirst() // drop the leading T
        return model(id: String(token))
    }

    /// Serial number from an advertised name such as `T915i SN:83237649`.
    public static func serialNumber(fromAdvertisement name: String) -> String? {
        guard let range = name.range(
            of: #"SN[:\s]*([A-Za-z0-9]+)"#,
            options: .regularExpression
        ) else { return nil }
        let token = String(name[range])
        guard let separator = token.firstIndex(where: { $0 == ":" || $0 == " " }) else {
            return nil
        }
        let value = token[token.index(after: separator)...]
        return value.isEmpty ? nil : String(value)
    }
}
