import SwiftUI

enum TimelineMetrics {
    static let hourHeight: CGFloat = 60
    static let gutterWidth: CGFloat = 52
    /// Space after the time gutter where hour lines show but events start further right.
    static let eventsLeadingInset: CGFloat = 14
    /// Consistent gap between event blocks (horizontal columns and vertical edges).
    static let eventGap: CGFloat = 2
    static let hourCount = 24
    static let contentHeight: CGFloat = hourHeight * CGFloat(hourCount)
    /// Height of a 30-minute timed block (`hourHeight / 2` minus the usual event gap).
    static let halfHourBlockHeight: CGFloat = hourHeight / 2 - eventGap

    /// Initial vertical offset: near the current time, or 8am.
    static func defaultScrollOffset(referenceDate: Date = Date()) -> CGFloat {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: referenceDate)
        let minute = calendar.component(.minute, from: referenceDate)
        let minutes = CGFloat(hour * 60 + minute)
        let target = (minutes / 60) * hourHeight - (hourHeight * 1.5)
        let maxOffset = contentHeight - 200
        return min(max(0, target), max(0, maxOffset))
    }
}
