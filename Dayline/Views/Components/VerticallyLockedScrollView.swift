import UIKit

/// Vertical scroll view that yields mostly-horizontal pans to the day pager.
final class VerticallyLockedScrollView: UIScrollView {
    /// Applied on the first layout once `contentSize` is valid, avoiding a top→restored jump.
    var initialContentOffsetY: CGFloat?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let y = initialContentOffsetY else { return }
        guard bounds.height > 0, contentSize.height > 0 else { return }
        initialContentOffsetY = nil
        let maxOffset = max(0, contentSize.height - bounds.height)
        let target = min(max(0, y), maxOffset)
        if abs(contentOffset.y - target) > 0.5 {
            contentOffset = CGPoint(x: 0, y: target)
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGestureRecognizer,
              let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        let velocity = pan.velocity(in: self)
        // At gesture start velocity is often (0,0). Allow begin; pager still gets clearly horizontal pans.
        if abs(velocity.x) < 1, abs(velocity.y) < 1 {
            return true
        }
        return abs(velocity.y) >= abs(velocity.x)
    }
}
