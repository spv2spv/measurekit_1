import XCTest

@testable import MeasureKitCore

/// Reproduces the published byte sequences of the testo BLE startup handshake.
///
/// Sources:
///  * `developers.testo.dev` — GATT profile documentation, Apache License 2.0
///  * `github.com/damtro/manifold-558s-ble` — MIT, independent protocol notes
final class TestoProtocolVectorTests: XCTestCase {
    private struct Vector {
        let hex: String
        let command: UInt8
        let sequence: UInt8
        let payload: [UInt8]
    }

    private let vectors: [Vector] = [
        Vector(hex: "56 00 03 00 00 00 0C 69 02 3E 81", command: 0x56, sequence: 0x00, payload: [0x02]),
        Vector(hex: "20 00 00 00 00 00 07 7B", command: 0x20, sequence: 0x00, payload: []),
        Vector(hex: "11 00 00 00 00 00 03 5A", command: 0x11, sequence: 0x00, payload: []),
        Vector(hex: "20 01 00 00 00 00 3A BB", command: 0x20, sequence: 0x01, payload: []),
        Vector(hex: "11 04 00 00 00 00 F2 9A", command: 0x11, sequence: 0x04, payload: []),
    ]

    private func bytes(_ hex: String) -> [UInt8] {
        hex.split(separator: " ").compactMap { UInt8($0, radix: 16) }
    }

    func testBuildsPublishedVectors() {
        for vector in vectors {
            let frame = TestoFrame(command: vector.command, sequence: vector.sequence, payload: vector.payload)
            XCTAssertEqual(frame.encoded(), bytes(vector.hex), "vector \(vector.hex)")
        }
    }

    func testParsesPublishedVectors() throws {
        for vector in vectors {
            let parser = TestoFrameParser()
            let frames = try parser.consume(bytes(vector.hex))
            XCTAssertEqual(frames.count, 1, "vector \(vector.hex)")
            XCTAssertEqual(frames[0].command, vector.command)
            XCTAssertEqual(frames[0].sequence, vector.sequence)
            XCTAssertEqual(frames[0].payload, vector.payload)
        }
    }

    func testStartupSequenceMatchesPublishedBytes() {
        let frames = TestoHandshake.startupSequence()
        XCTAssertEqual(frames.count, 3)
        XCTAssertEqual(frames.map { $0.encoded() }, [
            bytes("56 00 03 00 00 00 0C 69 02 3E 81"),
            bytes("20 00 00 00 00 00 07 7B"),
            bytes("11 00 00 00 00 00 03 5A"),
        ])
    }

    func testResubscribeSequenceMatchesPublishedBytes() {
        let frames = TestoHandshake.resubscribeSequence()
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames.map { $0.encoded() }, [
            bytes("20 01 00 00 00 00 3A BB"),
            bytes("11 04 00 00 00 00 F2 9A"),
        ])
    }

    func testFullHandshakeMatchesPublishedCapture() {
        let frames = TestoHandshake.startupSequence() + TestoHandshake.resubscribeSequence()
        XCTAssertEqual(frames.map { $0.encoded() }, vectors.map { bytes($0.hex) })
    }

    func testReadPropertyFrameUsesLengthPrefixedName() {
        let frame = TestoHandshake.readProperty(name: "Measurement.Values", sequence: 0x02)
        let payload = frame.payload
        XCTAssertEqual(payload.count, 4 + "Measurement.Values".utf8.count)
        XCTAssertEqual(Array(payload[0..<4]), [18, 0, 0, 0])
        XCTAssertEqual(String(decoding: payload[4...], as: UTF8.self), "Measurement.Values")
    }
}
