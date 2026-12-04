import Foundation
import XCTest

@testable import MeasureKitCore

/// The message-type table recovered from `testo::exp::sacp::MessageType`
/// (`libcore_protocol_1_1.so`, `.rodata` at `0xcebe`); see Docs/RE_PROTOCOL.md.
final class TestoCommandTests: XCTestCase {
    private let expected: [(UInt8, String)] = [
        (0x00, "none"), (0x01, "ack"), (0x02, "busy"), (0x03, "crcError"),
        (0x04, "get"), (0x05, "put"), (0x06, "command"), (0x07, "success"),
        (0x08, "failed"), (0x09, "exception"), (0x10, "notification"),
        (0x11, "subscribe"), (0x12, "unsubscribe"), (0x13, "broadcast"),
        (0x20, "endianness"), (0x21, "forward"), (0x22, "forwardNotification"),
        (0x23, "forwardConnect"), (0x24, "serialInterfaceTransfer"),
        (0x25, "serialInterfaceRead"), (0x26, "serialInterfaceWrite"),
        (0x30, "serial"), (0x31, "deviceID"), (0x32, "features"),
        (0x33, "firmwareVersion"), (0x56, "connect"), (0x57, "disconnect"),
        (0x5A, "ping"), (0x7C, "notConnected"), (0x80, "customStart"),
    ]

    func testTableMatchesTheBinary() {
        XCTAssertEqual(TestoCommand.allCases.count, expected.count)
        for (raw, name) in expected {
            let command = TestoCommand(rawValue: raw)
            XCTAssertNotNil(command, "0x\(String(raw, radix: 16)) is missing")
            XCTAssertEqual(String(describing: command!), name)
        }
    }

    func testHandshakeUsesTheRealMessageTypes() {
        let startup = TestoHandshake.startupSequence().map(\.command)
        XCTAssertEqual(startup, [0x56, 0x20, 0x11])

        let second = TestoHandshake.resubscribeSequence().map(\.command)
        XCTAssertEqual(second, [0x20, 0x11])

        let read = TestoHandshake.readProperty(name: "DeviceInfo", sequence: 1)
        XCTAssertEqual(read.command, TestoCommand.get.rawValue)
    }
}
