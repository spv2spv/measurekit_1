import Foundation

/// A single frame of the testo BLE protocol.
///
/// Wire format:
/// ```
/// cmd (1) | seq (1) | length (u32 LE) | header CRC16 (2)
///         | payload (length - 2)      | payload CRC16 (2)
/// ```
///
/// `length` counts the payload **and** its CRC. A `length` of zero means the
/// frame carries no payload, and then no payload CRC is present either.
public struct TestoFrame: Equatable, Sendable {
    public let command: UInt8
    public let sequence: UInt8
    public let payload: [UInt8]

    public init(command: UInt8, sequence: UInt8, payload: [UInt8] = []) {
        self.command = command
        self.sequence = sequence
        self.payload = payload
    }

    /// Encodes the frame into its wire representation.
    public func encoded() -> [UInt8] {
        var body = payload
        if !payload.isEmpty {
            let crc = CRC16.modbus(payload)
            body.append(UInt8(crc & 0xFF))
            body.append(UInt8((crc >> 8) & 0xFF))
        }
        let length = UInt32(body.count)
        var header: [UInt8] = [command, sequence]
        header.append(UInt8(length & 0xFF))
        header.append(UInt8((length >> 8) & 0xFF))
        header.append(UInt8((length >> 16) & 0xFF))
        header.append(UInt8((length >> 24) & 0xFF))

        let headerCRC = CRC16.modbus(header)
        return header + [UInt8(headerCRC & 0xFF), UInt8((headerCRC >> 8) & 0xFF)] + body
    }
}

/// Errors raised while decoding a frame.
public enum TestoFrameError: Error, Equatable {
    /// The header checksum did not match the computed value.
    case headerChecksumMismatch
    /// The payload checksum did not match the computed value.
    case payloadChecksumMismatch
    /// A non-empty payload must be at least as long as its CRC.
    case invalidLength
    /// The length field asks for more bytes than an instrument can send.
    case frameTooLarge
}

extension TestoFrameError: LocalizedError {
    /// Human readable text for the diagnostics screen; the default
    /// description of a Swift enum is only "TestoFrameError error 0".
    public var errorDescription: String? {
        switch self {
        case .headerChecksumMismatch:
            return "Frame header checksum mismatch"
        case .payloadChecksumMismatch:
            return "Frame payload checksum mismatch"
        case .invalidLength:
            return "Frame length is invalid"
        case .frameTooLarge:
            return "Frame is too large"
        }
    }
}

/// Reassembles a byte stream into complete `TestoFrame` values.
///
/// Notifications on the BLE characteristic may deliver a single frame split
/// across several packets, so incoming bytes are buffered until a whole
/// frame is available.
public final class TestoFrameParser {
    /// Upper bound for the payload length.
    ///
    /// The length field is four bytes wide, so a corrupted header (or a frame
    /// from a different protocol) could ask for gigabytes. Real notifications
    /// are far below this limit.
    private static let maxPayloadLength = 64 * 1024

    private var buffer: [UInt8] = []

    public init() {}

    /// Appends received bytes and returns every frame that became complete.
    public func consume(_ bytes: [UInt8]) throws -> [TestoFrame] {
        buffer.append(contentsOf: bytes)
        var frames: [TestoFrame] = []

        while let frame = try parseNext() {
            frames.append(frame)
        }
        return frames
    }

    /// Discards any buffered partial frame.
    public func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    /// Attempts to decode one frame from the head of the buffer.
    ///
    /// Returns `nil` when more bytes are required.
    private func parseNext() throws -> TestoFrame? {
        guard buffer.count >= 8 else { return nil }

        let command = buffer[0]
        let sequence = buffer[1]
        let length = Int(UInt32(buffer[2])
            | (UInt32(buffer[3]) << 8)
            | (UInt32(buffer[4]) << 16)
            | (UInt32(buffer[5]) << 24))

        let headerCRC = UInt16(buffer[6]) | (UInt16(buffer[7]) << 8)
        guard CRC16.modbus(Array(buffer[0..<6])) == headerCRC else {
            // A corrupted header means we cannot trust the length field, so the
            // stream cannot be resynchronised reliably.
            buffer.removeAll(keepingCapacity: false)
            throw TestoFrameError.headerChecksumMismatch
        }

        if length == 0 {
            buffer.removeFirst(8)
            return TestoFrame(command: command, sequence: sequence, payload: [])
        }

        // A non-empty payload always carries its own two-byte CRC.
        guard length >= 2 else {
            buffer.removeFirst(8)
            throw TestoFrameError.invalidLength
        }
        guard length <= Self.maxPayloadLength else {
            buffer.removeAll(keepingCapacity: false)
            throw TestoFrameError.frameTooLarge
        }

        let total = 8 + length
        guard buffer.count >= total else { return nil }

        let payload = Array(buffer[8..<(total - 2)])
        let payloadCRC = UInt16(buffer[total - 2]) | (UInt16(buffer[total - 1]) << 8)
        guard CRC16.modbus(payload) == payloadCRC else {
            buffer.removeAll(keepingCapacity: false)
            throw TestoFrameError.payloadChecksumMismatch
        }

        buffer.removeFirst(total)
        return TestoFrame(command: command, sequence: sequence, payload: payload)
    }
}
