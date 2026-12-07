import Foundation

/// A value of one channel over time, kept for the chart.
public struct ChannelPoint: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let value: Float

    public init(id: UUID = UUID(), date: Date, value: Float) {
        self.id = id
        self.date = date
        self.value = value
    }
}
