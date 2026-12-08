import Foundation
import XCTest

@testable import MeasureKitCore

final class ProbeCatalogTests: XCTestCase {
    func testDetectsModelFromAdvertisement() {
        XCTAssertEqual(ProbeCatalog.model(forAdvertisement: "T915i SN:83237649")?.id, "915i")
        XCTAssertEqual(ProbeCatalog.model(forAdvertisement: "T549i SN:123")?.id, "549i")
        XCTAssertEqual(ProbeCatalog.model(forAdvertisement: "T605i")?.id, "605i")
        XCTAssertNil(ProbeCatalog.model(forAdvertisement: "testo 550s"))
    }

    func testExtractsSerialNumber() {
        XCTAssertEqual(
            ProbeCatalog.serialNumber(fromAdvertisement: "T915i SN:83237649"),
            "83237649"
        )
        XCTAssertNil(ProbeCatalog.serialNumber(fromAdvertisement: "T915i"))
    }

    func testChannelSpecOfTemperatureProbe() {
        let model = ProbeCatalog.model(id: "915i")
        let channel = model?.channel(for: "Temperature")
        XCTAssertEqual(channel?.unit, "°C")
        XCTAssertEqual(channel?.quantity, .temperature)
        XCTAssertEqual(channel?.maximum, 400)
    }

    func testModelWithTwoChannels() {
        let model = ProbeCatalog.model(id: "605i")
        XCTAssertEqual(model?.channels.count, 2)
        XCTAssertEqual(model?.channel(for: "Humidity")?.unit, "%RH")
    }

    func testClampProbeReportsLineTemperature() {
        let model = ProbeCatalog.model(id: "115i")
        let channel = model?.channel(for: "LineTemperature")
        XCTAssertEqual(channel?.name, "Pipe temperature")
        XCTAssertEqual(channel?.unit, "°C")
        XCTAssertEqual(channel?.quantity, .temperature)
    }

    func testUnknownPropertyIsNotInvented() {
        XCTAssertNil(ProbeCatalog.model(id: "915i")?.channel(for: "Pressure"))
    }
}
