import Foundation

/// Application area of a measurement program, as the original application
/// groups them.
enum ProgramArea: String, CaseIterable, Identifiable {
    case refrigeration
    case climate
    case combustion
    case food
    case thermography
    case logging

    var id: String { rawValue }

    var title: String {
        switch self {
        case .refrigeration: return "Refrigeration and AC"
        case .climate: return "Climate and ventilation"
        case .combustion: return "Flue gas and CO"
        case .food: return "Food safety"
        case .thermography: return "Thermography"
        case .logging: return "Data logging"
        }
    }

    var symbol: String {
        switch self {
        case .refrigeration: return "snowflake"
        case .climate: return "wind"
        case .combustion: return "flame"
        case .food: return "fork.knife"
        case .thermography: return "camera.metering.center.weighted"
        case .logging: return "chart.xyaxis.line"
        }
    }
}

/// One measurement program of the catalogue.
struct MeasurementProgram: Identifiable, Hashable {
    let id: String
    let title: String
    let area: ProgramArea
    let summary: String
    /// `true` when the program can already run with the current protocol core.
    let isAvailable: Bool
}

/// The catalogue shown on the main menu.
///
/// The list mirrors the application areas of testo Smart; programs appear here
/// as they are implemented, the rest are marked as planned instead of being
/// hidden.
enum ProgramCatalog {
    static let all: [MeasurementProgram] = [
        MeasurementProgram(
            id: "temperature",
            title: "Temperature",
            area: .climate,
            summary: "One temperature probe, for example a testo 915i immersion probe.",
            isAvailable: true
        ),
        MeasurementProgram(
            id: "pressure",
            title: "Pressure",
            area: .refrigeration,
            summary: "Absolute and differential pressure of a smart probe.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "refrigeration",
            title: "Refrigeration system",
            area: .refrigeration,
            summary: "Low and high pressure, temperatures, superheat and subcooling of a manifold.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "charging",
            title: "Refrigerant charging",
            area: .refrigeration,
            summary: "Charge by superheat or subcooling with a target value.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "tightness",
            title: "Tightness test",
            area: .refrigeration,
            summary: "Pressure decay and let-by test with a protocol.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "evacuation",
            title: "Evacuation",
            area: .refrigeration,
            summary: "Vacuum decay towards a target pressure.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "volume-flow",
            title: "Volume flow",
            area: .climate,
            summary: "Air velocity and volume flow in a duct.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "air-balancing",
            title: "Air balancing",
            area: .climate,
            summary: "Outlet and inlet balancing against a reference.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "climate",
            title: "Indoor climate",
            area: .climate,
            summary: "Temperature, humidity and CO₂ of the room.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "flue-gas",
            title: "Flue gas",
            area: .combustion,
            summary: "O₂, CO, temperature and efficiency of a combustion analyser.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "food",
            title: "Food temperature",
            area: .food,
            summary: "Core temperature and HACCP record with a signature.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "frying-oil",
            title: "Frying oil quality",
            area: .food,
            summary: "Oil quality of a fryer with a limit value.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "thermography",
            title: "Thermography",
            area: .thermography,
            summary: "Thermal image with measurement points and a report.",
            isAvailable: false
        ),
        MeasurementProgram(
            id: "logging",
            title: "Data logging",
            area: .logging,
            summary: "Interval logging on the instrument and download of the data.",
            isAvailable: false
        ),
    ]

    static func programs(in area: ProgramArea) -> [MeasurementProgram] {
        all.filter { $0.area == area }
    }
}
