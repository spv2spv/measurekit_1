import Foundation

/// Temperature unit of the live screen and the reports.
enum TemperatureUnit: String, CaseIterable, Codable, Identifiable {
    case celsius
    case fahrenheit
    case kelvin

    var id: String { rawValue }

    var title: String {
        switch self {
        case .celsius: return "Celsius"
        case .fahrenheit: return "Fahrenheit"
        case .kelvin: return "Kelvin"
        }
    }

    var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        case .kelvin: return "K"
        }
    }

    /// Converts a value given in degrees Celsius.
    func fromCelsius(_ value: Float) -> Float {
        switch self {
        case .celsius: return value
        case .fahrenheit: return value * 9 / 5 + 32
        case .kelvin: return value + 273.15
        }
    }

    /// Converts a value of any supported unit back to degrees Celsius.
    func toCelsius(_ value: Float, unit: String) -> Float {
        switch unit {
        case "°F", "F": return (value - 32) * 5 / 9
        case "K": return value - 273.15
        default: return value
        }
    }
}

/// Pressure unit of the live screen and the reports.
enum PressureUnit: String, CaseIterable, Codable, Identifiable {
    case pascal
    case hectopascal
    case millibar
    case bar
    case psi

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pascal: return "Pascal"
        case .hectopascal: return "Hectopascal"
        case .millibar: return "Millibar"
        case .bar: return "Bar"
        case .psi: return "psi"
        }
    }

    var symbol: String {
        switch self {
        case .pascal: return "Pa"
        case .hectopascal: return "hPa"
        case .millibar: return "mbar"
        case .bar: return "bar"
        case .psi: return "psi"
        }
    }

    /// Converts a value given in pascal.
    func fromPascal(_ value: Float) -> Float {
        switch self {
        case .pascal: return value
        case .hectopascal, .millibar: return value / 100
        case .bar: return value / 100_000
        case .psi: return value / 6_894.757
        }
    }
}

/// Alarm window of one channel.
struct ChannelLimit: Codable, Equatable {
    var minimum: Float?
    var maximum: Float?

    var isEmpty: Bool { minimum == nil && maximum == nil }
}

/// Per instrument measurement settings.
struct MeasurementConfiguration: Codable, Equatable {
    var temperatureUnit: TemperatureUnit = .celsius
    var pressureUnit: PressureUnit = .hectopascal
    /// Smoothing between 0 (off) and 0.9 (heavy).
    var damping: Double = 0
    var hiddenChannels: Set<UInt32> = []
    var limits: [String: ChannelLimit] = [:]

    static let `default` = MeasurementConfiguration()

    func limit(for channelId: UInt32) -> ChannelLimit {
        limits[String(channelId)] ?? ChannelLimit()
    }
}

/// Persists the measurement settings per instrument model.
enum MeasurementConfigurationStore {
    private static let prefix = "measurekit.configuration."

    static func load(model: String) -> MeasurementConfiguration {
        guard let data = UserDefaults.standard.data(forKey: prefix + model),
              let value = try? JSONDecoder().decode(MeasurementConfiguration.self, from: data)
        else { return .default }
        return value
    }

    static func save(_ configuration: MeasurementConfiguration, model: String) {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        UserDefaults.standard.set(data, forKey: prefix + model)
    }
}
