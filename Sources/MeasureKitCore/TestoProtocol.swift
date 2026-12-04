import Foundation

/// Message types of the SACP protocol spoken by testo instruments.
///
/// Both the values and the names come from `testo::exp::sacp::MessageType` in
/// the testo Smart binary (see `Docs/RE_PROTOCOL.md`). The earlier names in
/// this package (`sessionStart`, `propertyReply`, `push`) described guesses
/// rather than the protocol.
public enum TestoCommand: UInt8, CaseIterable, Sendable {
    /// Empty message type.
    case none = 0x00
    /// Acknowledgement.
    case ack = 0x01
    /// The instrument is busy.
    case busy = 0x02
    /// The checksum of the received frame was wrong.
    case crcError = 0x03
    /// Read a named property from the instrument.
    case get = 0x04
    /// Write a named property.
    case put = 0x05
    /// Command.
    case command = 0x06
    /// Successful reply.
    case success = 0x07
    /// The request failed.
    case failed = 0x08
    /// The instrument raised an exception.
    case exception = 0x09
    /// Pushed frame (measurement or status).
    case notification = 0x10
    /// Subscribe to pushed frames.
    case subscribe = 0x11
    /// Cancel a subscription.
    case unsubscribe = 0x12
    /// Broadcast message.
    case broadcast = 0x13
    /// Byte-order negotiation.
    case endianness = 0x20
    /// Forwarded message.
    case forward = 0x21
    /// Forwarded notification.
    case forwardNotification = 0x22
    /// Forwarded connection.
    case forwardConnect = 0x23
    /// Serial interface transfer.
    case serialInterfaceTransfer = 0x24
    /// Serial interface read.
    case serialInterfaceRead = 0x25
    /// Serial interface write.
    case serialInterfaceWrite = 0x26
    /// Serial channel.
    case serial = 0x30
    /// Device identifier.
    case deviceID = 0x31
    /// Device features.
    case features = 0x32
    /// Firmware version.
    case firmwareVersion = 0x33
    /// Connection request that starts a session.
    case connect = 0x56
    /// Disconnect.
    case disconnect = 0x57
    /// Ping.
    case ping = 0x5A
    /// "Not connected" reply.
    case notConnected = 0x7C
    /// First value of the application defined range.
    case customStart = 0x80
}

/// The handshake sequence sent to an instrument before measurements flow.
///
/// `CONNECT` starts the session, `ENDIANNESS` negotiates the byte order of
/// multi-byte values and `SUBSCRIBE` asks the instrument to push frames. The
/// published captures repeat the last two with a different flag value shortly
/// afterwards.
public enum TestoHandshake {
    /// Payload of the first session-start frame.
    public static let sessionPayload: [UInt8] = [0x02]

    /// Builds the full startup sequence.
    ///
    /// - Parameter sequence: sequence number used for the subscribe frame.
    public static func startupSequence(sequence: UInt8 = 0x00) -> [TestoFrame] {
        [
            TestoFrame(command: TestoCommand.connect.rawValue,
                       sequence: 0x00,
                       payload: sessionPayload),
            TestoFrame(command: TestoCommand.endianness.rawValue,
                       sequence: 0x00),
            TestoFrame(command: TestoCommand.subscribe.rawValue,
                       sequence: sequence),
        ]
    }

    /// The second handshake group that the instrument expects shortly after
    /// the first one.
    ///
    /// It repeats the endianness negotiation with sequence `0x01` and
    /// re-subscribes with sequence `0x04`.
    public static func resubscribeSequence() -> [TestoFrame] {
        [
            TestoFrame(command: TestoCommand.endianness.rawValue,
                       sequence: 0x01),
            TestoFrame(command: TestoCommand.subscribe.rawValue,
                       sequence: 0x04),
        ]
    }

    /// Builds a request that reads a named property.
    public static func readProperty(name: String, sequence: UInt8) -> TestoFrame {
        TestoFrame(command: TestoCommand.get.rawValue,
                   sequence: sequence,
                   payload: TestoProperty.encodeName(name))
    }
}
