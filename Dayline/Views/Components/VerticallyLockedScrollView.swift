import UIKit

/// Vertical scroll view that yields mostly-horizontal pans to the day pager.
final class VerticallyLockedScrollView: UIScrollView {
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
