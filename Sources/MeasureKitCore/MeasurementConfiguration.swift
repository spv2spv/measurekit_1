import Foundation

/// Temperature unit of the live screen and the reports.
public enum TemperatureUnit: String, CaseIterable, Codable, Identifiable {
    case celsius
    case fahrenheit
    case kelvin

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .celsius: return "Celsius"
        case .fahrenheit: return "Fahrenheit"
        case .kelvin: return "Kelvin"
        }
    }

    public var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        case .kelvin: return "K"
        }
    }

    /// Converts a value given in degrees Celsius.
    public func fromCelsius(_ value: Float) -> Float {
        switch self {
        case .celsius: return value
        case .fahrenheit: return value * 9 / 5 + 32
        case .kelvin: return value + 273.15
        }
    }

    /// Converts a value of any supported unit back to degrees Celsius.
    public func toCelsius(_ value: Float, unit: String) -> Float {
        switch unit {
        case "°F", "F": return (value - 32) * 5 / 9
        case "K": return value - 273.15
        default: return value
        }
    }
}

/// Pressure unit of the live screen and the reports.
public enum PressureUnit: String, CaseIterable, Codable, Identifiable {
    case pascal
    case hectopascal
    case millibar
    case bar
    case psi

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pascal: return "Pascal"
        case .hectopascal: return "Hectopascal"
        case .millibar: return "Millibar"
        case .bar: return "Bar"
        case .psi: return "psi"
        }
    }

    public var symbol: String {
        switch self {
        case .pascal: return "Pa"
        case .hectopascal: return "hPa"
        case .millibar: return "mbar"
        case .bar: return "bar"
        case .psi: return "psi"
        }
    }

    /// Converts a value given in pascal.
    public func fromPascal(_ value: Float) -> Float {
        switch self {
        case .pascal: return value
        case .hectopascal, .millibar: return value / 100
        case .bar: return value / 100_000
        case .psi: return value / 6_894.757
        }
    }
}

/// Alarm window of one channel.
public struct ChannelLimit: Codable, Equatable {
    public var minimum: Float?
    public var maximum: Float?

    public init(minimum: Float? = nil, maximum: Float? = nil) {
        self.minimum = minimum
        self.maximum = maximum
    }

    public var isEmpty: Bool { minimum == nil && maximum == nil }
}

/// Per instrument measurement settings.
///
/// The settings belong to one connected probe: switching between two probes
/// also switches the units, the damping and the visible channels.
public struct MeasurementConfiguration: Codable, Equatable {
    public var temperatureUnit: TemperatureUnit = .celsius
    public var pressureUnit: PressureUnit = .hectopascal
    /// Smoothing between 0 (off) and 0.9 (heavy).
    public var damping: Double = 0
    public var hiddenChannels: Set<UInt32> = []
    public var limits: [String: ChannelLimit] = [:]

    public init() {}

    public static let `default` = MeasurementConfiguration()

    public func limit(for channelId: UInt32) -> ChannelLimit {
        limits[String(channelId)] ?? ChannelLimit()
    }
}
