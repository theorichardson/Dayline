import UIKit

/// Remembers the timeline's vertical offset so newly shown days open at the same place
/// instead of jumping to the top. Does not live-mirror scrolling across pages.
@MainActor
final class SharedTimelineScrollState {
    private(set) var offset: CGFloat

    init(offset: CGFloat = TimelineMetrics.defaultScrollOffset()) {
        self.offset = offset
    }

    func remember(_ scrollView: UIScrollView) {
        offset = max(0, scrollView.contentOffset.y)
    }

    func restore(to scrollView: UIScrollView) {
        let target = max(0, offset)
        if abs(scrollView.contentOffset.y - target) > 0.5 {
            scrollView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
        }
    }
}
