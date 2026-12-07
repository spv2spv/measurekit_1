import XCTest

@testable import MeasureKitCore

final class TestoMeasurementTests: XCTestCase {
    /// Builds a `Measurement.Values` payload with the given channel readings.
    private func makePayload(name: String = "Measurement.Values", readings: [(UInt32, Float, UInt16)]) -> [UInt8] {
        var payload: [UInt8] = []
        let utf8 = Array(name.utf8)
        let length = UInt32(utf8.count)
        payload.append(UInt8(length & 0xFF))
        payload.append(UInt8((length >> 8) & 0xFF))
        payload.append(UInt8((length >> 16) & 0xFF))
        payload.append(UInt8((length >> 24) & 0xFF))
        payload.append(contentsOf: utf8)

        let count = UInt32(readings.count)
        payload.append(UInt8(count & 0xFF))
        payload.append(UInt8((count >> 8) & 0xFF))
        payload.append(UInt8((count >> 16) & 0xFF))
        payload.append(UInt8((count >> 24) & 0xFF))

        for (channelId, value, status) in readings {
            payload.append(UInt8(channelId & 0xFF))
            payload.append(UInt8((channelId >> 8) & 0xFF))
            payload.append(UInt8((channelId >> 16) & 0xFF))
            payload.append(UInt8((channelId >> 24) & 0xFF))

            let bits = value.bitPattern
            payload.append(UInt8(bits & 0xFF))
            payload.append(UInt8((bits >> 8) & 0xFF))
            payload.append(UInt8((bits >> 16) & 0xFF))
            payload.append(UInt8((bits >> 24) & 0xFF))

            payload.append(UInt8(status & 0xFF))
            payload.append(UInt8((status >> 8) & 0xFF))
        }
        return payload
    }

    func testDecodesValues() throws {
        let payload = makePayload(readings: [
            (0x01, 12.5, 0x0000),
            (0x0F, -3.25, TestoValueStatus.noMeasurement),
        ])

        let measurements = try TestoMeasurementDecoder.decodeValues(payload: payload)
        XCTAssertEqual(measurements.property, "Measurement.Values")
        XCTAssertEqual(measurements.readings.count, 2)

        XCTAssertEqual(measurements.readings[0].channelId, 0x01)
        XCTAssertEqual(measurements.readings[0].value, 12.5, accuracy: 0.0001)
        XCTAssertTrue(measurements.readings[0].hasValue)

        XCTAssertEqual(measurements.readings[1].channelId, 0x0F)
        XCTAssertEqual(measurements.readings[1].value, -3.25, accuracy: 0.0001)
        XCTAssertFalse(measurements.readings[1].hasValue)
    }

    func testDecodesEmptyChannelList() throws {
        let measurements = try TestoMeasurementDecoder.decodeValues(payload: makePayload(readings: []))
        XCTAssertTrue(measurements.readings.isEmpty)
    }

    func testRejectsOtherProperties() {
        let payload = makePayload(name: "Measurement.Other", readings: [])
        XCTAssertThrowsError(try TestoMeasurementDecoder.decodeValues(payload: payload))
    }

    func testRejectsTruncatedPayload() {
        let payload = makePayload(readings: [(0x01, 1.0, 0)])
        XCTAssertThrowsError(try TestoMeasurementDecoder.decodeValues(payload: Array(payload.dropLast(4))))
    }

    func testLookupOfSingleChannel() throws {
        let payload = makePayload(readings: [(0x07, 1.0, 0), (0x08, 2.0, 0)])
        let measurements = try TestoMeasurementDecoder.decodeValues(payload: payload)
        XCTAssertEqual(measurements.reading(channelId: 0x08)?.value, 2.0)
        XCTAssertNil(measurements.reading(channelId: 0x09))
    }

    func testEncodesPropertyName() {
        let encoded = TestoProperty.encodeName("Measurement.Values")
        XCTAssertEqual(Array(encoded[0..<4]), [18, 0, 0, 0])
        XCTAssertEqual(String(decoding: encoded[4...], as: UTF8.self), "Measurement.Values")
    }

    func testDecodesSinglePropertyValue() throws {
        var payload: [UInt8] = [11, 0, 0, 0]
        payload.append(contentsOf: Array("Temperature".utf8))
        payload.append(contentsOf: [0xF1, 0x7A, 0xD5, 0x41])  // 26.686
        payload.append(contentsOf: [0x01, 0x00])

        let reading = try TestoMeasurementDecoder.decodePropertyValue(payload: payload)
        XCTAssertEqual(reading.label, "Temperature")
        XCTAssertEqual(reading.value, 26.686, accuracy: 0.01)
        XCTAssertEqual(reading.status, 1)
        XCTAssertTrue(reading.hasValue)
    }

    func testRejectsUnreasonableChannelCount() {
        // The count is read straight from the wire; 0xFFFFFFFF must be rejected
        // before any memory is reserved for the readings.
        var payload: [UInt8] = [18, 0, 0, 0]
        payload.append(contentsOf: Array("Measurement.Values".utf8))
        payload.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFF])

        XCTAssertThrowsError(try TestoMeasurementDecoder.decodeValues(payload: payload))
    }

    func testDecodesPropertyReply() throws {
        var payload = TestoProperty.encodeName("Device.Name")
        payload.append(contentsOf: Array("testo 550s".utf8))
        let reply = try TestoProperty.decodeReply(payload: payload)
        XCTAssertEqual(reply.property, "Device.Name")
        XCTAssertEqual(String(decoding: reply.rawValue, as: UTF8.self), "testo 550s")
    }
}
