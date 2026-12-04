import XCTest

@testable import MeasureKitCore

final class TestoFrameTests: XCTestCase {
    private func bytes(_ hex: String) -> [UInt8] {
        hex.split(separator: " ").compactMap { UInt8($0, radix: 16) }
    }

    func testEncodesFrameWithoutPayload() {
        let frame = TestoFrame(command: 0x20, sequence: 0x00)
        XCTAssertEqual(frame.encoded(), bytes("20 00 00 00 00 00 07 7B"))
    }

    func testEncodesFrameWithPayload() {
        let frame = TestoFrame(command: 0x56, sequence: 0x00, payload: [0x02])
        XCTAssertEqual(frame.encoded(), bytes("56 00 03 00 00 00 0C 69 02 3E 81"))
    }

    func testParsesFrameWithoutPayload() throws {
        let parser = TestoFrameParser()
        let frames = try parser.consume(bytes("20 00 00 00 00 00 07 7B"))
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].command, 0x20)
        XCTAssertEqual(frames[0].sequence, 0x00)
        XCTAssertTrue(frames[0].payload.isEmpty)
    }

    func testParsesFrameWithPayload() throws {
        let parser = TestoFrameParser()
        let frames = try parser.consume(bytes("56 00 03 00 00 00 0C 69 02 3E 81"))
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].command, 0x56)
        XCTAssertEqual(frames[0].payload, [0x02])
    }

    func testReassemblesFrameSplitAcrossNotifications() throws {
        let parser = TestoFrameParser()
        let raw = bytes("56 00 03 00 00 00 0C 69 02 3E 81")

        XCTAssertTrue(try parser.consume(Array(raw[0..<5])).isEmpty)
        XCTAssertTrue(try parser.consume(Array(raw[5..<9])).isEmpty)
        let frames = try parser.consume(Array(raw[9...]))
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0].payload, [0x02])
    }

    func testParsesSeveralFramesFromOneChunk() throws {
        let parser = TestoFrameParser()
        var chunk = bytes("20 00 00 00 00 00 07 7B")
        chunk.append(contentsOf: bytes("20 01 00 00 00 00 3A BB"))
        let frames = try parser.consume(chunk)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(frames[1].sequence, 0x01)
    }

    func testRejectsCorruptedHeaderChecksum() {
        let parser = TestoFrameParser()
        var raw = bytes("56 00 03 00 00 00 0C 69 02 3E 81")
        raw[6] ^= 0xFF
        XCTAssertThrowsError(try parser.consume(raw)) { error in
            XCTAssertEqual(error as? TestoFrameError, .headerChecksumMismatch)
        }
    }

    func testRejectsCorruptedPayloadChecksum() {
        let parser = TestoFrameParser()
        var raw = bytes("56 00 03 00 00 00 0C 69 02 3E 81")
        raw[raw.count - 1] ^= 0xFF
        XCTAssertThrowsError(try parser.consume(raw)) { error in
            XCTAssertEqual(error as? TestoFrameError, .payloadChecksumMismatch)
        }
    }

    func testWaitsForMoreDataOnTruncatedFrame() throws {
        let parser = TestoFrameParser()
        let raw = bytes("56 00 03 00 00 00 0C 69 02 3E 81")
        XCTAssertTrue(try parser.consume(Array(raw.dropLast(2))).isEmpty)
    }

    func testRejectsFrameThatClaimsOneByteOfPayload() {
        // A non-empty payload always carries a two-byte CRC, so length 1 is
        // malformed and used to crash the parser with an invalid slice.
        let header: [UInt8] = [0x10, 0x00, 0x01, 0x00, 0x00, 0x00]
        let crc = CRC16.modbus(header)
        var raw = header + [UInt8(crc & 0xFF), UInt8((crc >> 8) & 0xFF)]
        raw.append(0x00)

        XCTAssertThrowsError(try TestoFrameParser().consume(raw)) { error in
            XCTAssertEqual(error as? TestoFrameError, .invalidLength)
        }
    }

    func testRejectsFrameThatClaimsFourGigabytes() {
        let header: [UInt8] = [0x10, 0x00, 0xFF, 0xFF, 0xFF, 0xFF]
        let crc = CRC16.modbus(header)
        let raw = header + [UInt8(crc & 0xFF), UInt8((crc >> 8) & 0xFF)]

        XCTAssertThrowsError(try TestoFrameParser().consume(raw)) { error in
            XCTAssertEqual(error as? TestoFrameError, .frameTooLarge)
        }
    }

    func testResetDiscardsPartialFrame() throws {
        let parser = TestoFrameParser()
        let raw = bytes("56 00 03 00 00 00 0C 69 02 3E 81")
        _ = try parser.consume(Array(raw[0..<6]))
        parser.reset()
        let frames = try parser.consume(Array(raw[0...]))
        XCTAssertEqual(frames.count, 1)
    }
}
