import XCTest

@testable import MeasureKitCore

final class CRC16Tests: XCTestCase {
    func testCanonicalCheckValue() {
        XCTAssertEqual(CRC16.modbus(Array("123456789".utf8)), 0x4B37)
    }

    func testEmptyInput() {
        XCTAssertEqual(CRC16.modbus([]), 0xFFFF)
    }

    func testDataOverloadMatchesArrayOverload() {
        let bytes: [UInt8] = [0x01, 0x02, 0x03, 0x04]
        XCTAssertEqual(CRC16.modbus(Data(bytes)), CRC16.modbus(bytes))
    }

    func testSingleBitFlipChangesChecksum() {
        let a = CRC16.modbus([0x10, 0x20, 0x30])
        let b = CRC16.modbus([0x10, 0x20, 0x31])
        XCTAssertNotEqual(a, b)
    }
}
