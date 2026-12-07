import Foundation

/// Stable identity of one recorded channel.
///
/// Smart probes report the same property names (`Temperature`, `Humidity`, …)
/// and therefore the same `channelId`; the probe is what makes a channel
/// unique. The key is `probeID + channelId`, where `nil` marks a channel of a
/// recording that was written before probes were bound to channels.
public struct ChannelKey: Codable, Equatable, Hashable, Comparable, Sendable, Identifiable {
    /// Probe that produced the value; `nil` for a legacy single-probe record.
    public let probeID: String?

    /// Numeric channel identifier inside that probe.
    public let channelId: UInt32

    public init(probeID: String?, channelId: UInt32) {
        self.probeID = probeID
        self.channelId = channelId
    }

    /// Identity for SwiftUI lists.
    public var id: String {
        let probe = probeID ?? "legacy"
        return "\(probe)/\(channelId)"
    }

    /// Legacy channels (no probe) sort first, then by probe and channel id.
    public static func < (lhs: ChannelKey, rhs: ChannelKey) -> Bool {
        if let left = lhs.probeID {
            if let right = rhs.probeID {
                if left != right { return left < right }
            } else {
                return false
            }
        } else if rhs.probeID != nil {
            return true
        }
        return lhs.channelId < rhs.channelId
    }
}
