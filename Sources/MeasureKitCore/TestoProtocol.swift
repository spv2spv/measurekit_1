import Foundation

/// Command codes of the testo BLE protocol.
///
/// Values 0x56, 0x20, 0x04 and 0x11 are the session-setup and subscribe
/// sequence observed on testo Smart instruments and documented publicly.
public enum TestoCommand: UInt8, Sendable {
    /// Session start, carries a one-byte payload.
    case sessionStart = 0x56
    /// Session start, alternate form without payload.
    case sessionStartAlt = 0x20
    /// Read a named property from the instrument.
    case readProperty = 0x04
    /// Subscribe to pushed measurement frames.
    case subscribe = 0x11
    /// Reply to a property read.
    case propertyReply = 0x07
    /// Pushed frame (measurement or status).
    case push = 0x10
}

/// The handshake sequence sent to an instrument before measurements flow.
///
/// The published byte sequences for a testo 558s are reproduced exactly by
/// `MeasureKitCoreTests`, which validates both the frame builder and the
/// checksum implementation against those vectors.
public enum TestoHandshake {
    /// Payload of the first session-start frame.
    public static let sessionPayload: [UInt8] = [0x02]

    /// Builds the full startup sequence.
    ///
    /// - Parameter sequence: sequence number used for the subscribe frame.
    public static func startupSequence(sequence: UInt8 = 0x00) -> [TestoFrame] {
        [
            TestoFrame(command: TestoCommand.sessionStart.rawValue,
                       sequence: 0x00,
                       payload: sessionPayload),
            TestoFrame(command: TestoCommand.sessionStartAlt.rawValue,
                       sequence: 0x00),
            TestoFrame(command: TestoCommand.subscribe.rawValue,
                       sequence: sequence),
        ]
    }

    /// The second handshake group that the instrument expects shortly after
    /// the first one.
    ///
    /// It repeats the alternate session start with sequence `0x01` and
    /// re-subscribes with sequence `0x04`.
    public static func resubscribeSequence() -> [TestoFrame] {
        [
            TestoFrame(command: TestoCommand.sessionStartAlt.rawValue,
                       sequence: 0x01),
            TestoFrame(command: TestoCommand.subscribe.rawValue,
                       sequence: 0x04),
        ]
    }

    /// Builds a request that reads a named property.
    public static func readProperty(name: String, sequence: UInt8) -> TestoFrame {
        TestoFrame(command: TestoCommand.readProperty.rawValue,
                   sequence: sequence,
                   payload: TestoProperty.encodeName(name))
    }
}
