import XCTest

@testable import MeasureKitCore

final class TJFExporterTests: XCTestCase {
    private func makeRecording() -> MeasurementRecording {
        let instrument = TestoInstrumentIdentity(
            displayName: "testo 550s",
            modelIdentifier: "testo 550s",
            serialNumber: "1234567",
            firmwareVersion: "1.02"
        )
        let sample = MeasurementSample(
            timestamp: Date(timeIntervalSince1970: 1_514_377_389),
            readings: [
                TestoChannelReading(channelId: 1, value: 23.7, status: 0),
                TestoChannelReading(channelId: 2, value: 1013.0, status: 0),
                TestoChannelReading(channelId: 3, value: 0, status: TestoValueStatus.noMeasurement),
            ]
        )
        return MeasurementRecording(
            title: "Test",
            instrument: instrument,
            startedAt: Date(timeIntervalSince1970: 1_514_377_389),
            samples: [sample]
        )
    }

    private func makeRegistry() -> TestoChannelRegistry {
        TestoChannelRegistry(profiles: [
            "testo 550s": [
                TestoChannelDescriptor(channelId: 1, name: "T1", unit: "°C", quantity: .temperature, xmlid: "T_Ambient"),
                TestoChannelDescriptor(channelId: 2, name: "P1", unit: "hPa", quantity: .pressure, xmlid: "P_Absolute"),
            ],
        ])
    }

    func testProducesValidJSON() throws {
        let data = TJFExporter().export(recording: makeRecording(), registry: makeRegistry())
        let object = try JSONSerialization.jsonObject(with: data)
        XCTAssertTrue(object is [String: Any])
    }

    func testContainsChannelsDeviceAndType() throws {
        let data = TJFExporter().export(recording: makeRecording(), registry: makeRegistry())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(object["type"] as? [String: String], ["name": "MeasureKit"])
        XCTAssertNotNil(object["timeStamp"])
        XCTAssertNotNil(object["schema"])

        let device = try XCTUnwrap(object["device"] as? [String: Any])
        XCTAssertEqual(device["name"] as? String, "testo 550s")
        XCTAssertEqual(device["serial"] as? String, "1234567")
        XCTAssertEqual(device["firmwareVersion"] as? String, "1.02")

        let channels = try XCTUnwrap(object["channels"] as? [[String: Any]])
        XCTAssertEqual(channels.count, 3)

        let first = try XCTUnwrap(channels[0]["type"] as? [String: Any])
        XCTAssertEqual(first["name"] as? String, "T1")

        let unit = try XCTUnwrap(channels[0]["unit"] as? [String: Any])
        XCTAssertEqual(unit["name"] as? String, "°C")

        let values = try XCTUnwrap(channels[0]["values"] as? [[String: Any]])
        XCTAssertEqual(values.count, 1)
        // The reading is a Float, so 23.7 travels as 23.700000762939453 once it
        // becomes a Double; compare with the precision of the wire type.
        let exported = try XCTUnwrap(values[0]["value"] as? Double)
        XCTAssertEqual(exported, 23.7, accuracy: 0.0001)
    }

    func testMapsUnitsToSchemaIdentifiers() {
        // Identifiers recovered from libclimatecommon_bl.so; there is no kelvin
        // id in that table, so K stays without an xmlid.
        XCTAssertEqual(TJFExporter.unitXMLID(for: "°C"), "UNIT_DEG_C")
        XCTAssertEqual(TJFExporter.unitXMLID(for: "°F"), "UNIT_DEG_F")
        XCTAssertEqual(TJFExporter.unitXMLID(for: "Pa"), "UNIT_PA")
        XCTAssertEqual(TJFExporter.unitXMLID(for: "hPa"), "UNIT_HPA")
        XCTAssertEqual(TJFExporter.unitXMLID(for: "mbar"), "UNIT_MBAR")
        XCTAssertEqual(TJFExporter.unitXMLID(for: ""), "UNIT_NONE")
        XCTAssertNil(TJFExporter.unitXMLID(for: "K"))
    }

    func testMarksChannelsWithoutMeasurementAsEmpty() throws {
        let data = TJFExporter().export(recording: makeRecording(), registry: makeRegistry())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let channels = try XCTUnwrap(object["channels"] as? [[String: Any]])
        let third = try XCTUnwrap(channels[2]["values"] as? [[String: Any]])
        XCTAssertEqual(third[0]["status"] as? String, "empty")
    }

    func testFallsBackToGenericChannelName() throws {
        let data = TJFExporter().export(recording: makeRecording(), registry: .empty)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let channels = try XCTUnwrap(object["channels"] as? [[String: Any]])
        let type = try XCTUnwrap(channels[0]["type"] as? [String: Any])
        XCTAssertEqual(type["name"] as? String, "Channel 1")
    }

    /// The schema does not allow additional top level keys, so the title of the
    /// recording has to live inside the free form "properties" object.
    func testTitleIsPlacedInsideProperties() throws {
        let data = TJFExporter().export(recording: makeRecording(), registry: makeRegistry())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["title"])
        let properties = try XCTUnwrap(object["properties"] as? [String: Any])
        XCTAssertEqual(properties["title"] as? String, "Test")
    }

    func testCSVContainsHeaderAndRows() {
        let csv = CSVExporter().export(recording: makeRecording(), registry: makeRegistry())
        let lines = csv.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("Timestamp"))
        XCTAssertTrue(lines[0].contains("T1 [°C]"))
        XCTAssertTrue(lines[1].contains("23.700"))
    }
}
