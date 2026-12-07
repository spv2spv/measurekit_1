import Foundation
import MeasureKitCore

/// Persists the measurement settings per instrument model.
///
/// The settings live in a `ProbeConnection`, so two probes of different models
/// keep independent units and visible channels. A probe of a model that was
/// configured before starts with the stored settings of that model.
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
