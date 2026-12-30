import Foundation

/// How long unpinned clipboard items are kept after they were last copied.
public enum Retention: String, CaseIterable, Sendable {
    case day, week, month, threeMonths, year, forever

    public var label: String {
        switch self {
        case .day: "24 hours"
        case .week: "1 week"
        case .month: "1 month"
        case .threeMonths: "3 months"
        case .year: "1 year"
        case .forever: "Forever"
        }
    }

    /// Items older than this are deleted. Nil means nothing is.
    public func cutoff(from now: Date = Date()) -> Date? {
        let days: Double
        switch self {
        case .day: days = 1
        case .week: days = 7
        case .month: days = 30
        case .threeMonths: days = 90
        case .year: days = 365
        case .forever: return nil
        }
        return now.addingTimeInterval(-days * 86_400)
    }
}
