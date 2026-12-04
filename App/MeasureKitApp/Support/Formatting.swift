import Foundation

/// Small formatting helpers that are shared by the views.
enum Formatting {

    // MARK: - Numbers

    /// A sensible number of decimals for a measured value.
    ///
    /// Small values keep more precision than large ones, so that a value of
    /// `0.0123` does not collapse into `0.01`.
    static func decimals(for value: Float) -> Int {
        let magnitude = abs(value)
        switch magnitude {
        case 0..<0.01:
            return 4
        case 0.01..<1:
            return 3
        case 1..<100:
            return 2
        case 100..<10_000:
            return 1
        default:
            return 0
        }
    }

    /// Formats a measured value without a unit.
    static func value(_ value: Float) -> String {
        guard value.isFinite else { return "—" }

        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = decimals(for: value)

        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.3f", value)
    }

    /// Formats a measured value with its unit.
    static func value(_ value: Float, unit: String) -> String {
        let text = Formatting.value(value)
        return unit.isEmpty ? text : "\(text) \(unit)"
    }

    // MARK: - Dates

    /// The current date and time in `yyyy-MM-dd HH:mm:ss`.
    static func timestamp(_ date: Date) -> String {
        timestampFormatter.string(from: date)
    }

    /// The current date and time in ISO 8601.
    static func isoTimestamp(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    /// Formatter for `yyyy-MM-dd HH:mm:ss`.
    static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    /// Formatter for ISO 8601 timestamps.
    static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    // MARK: - Bytes

    /// The bytes as a lower case hex string, separated in groups of four.
    static func hex(_ bytes: [UInt8]) -> String {
        guard !bytes.isEmpty else { return "" }

        let digits = bytes.map { String(format: "%02x", $0) }
        var groups: [String] = []
        for index in stride(from: 0, to: digits.count, by: 4) {
            let end = min(index + 4, digits.count)
            groups.append(digits[index..<end].joined())
        }

        return groups.joined(separator: " ")
    }
}
