import SwiftUI
import UIKit

/// Vertical timeline host using standard UIKit gesture rules:
/// - Scroll vertically freely
/// - Horizontal pans go to the day pager
/// - Tap empty slot (pan must fail first) → 30-minute draft
/// - Long-press empty/draft → create or resize by dragging; sheet waits until lift
struct DayTimelineScrollView: UIViewRepresentable {
    let day: Date
    let events: [CalendarEvent]
    @Binding var draft: EventDraft?
    let scrollState: SharedTimelineScrollState
    let onSelectEvent: (CalendarEvent) -> Void
    var onAdjustingDraft: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> VerticallyLockedScrollView {
        let scrollView = VerticallyLockedScrollView()
        scrollView.delegate = context.coordinator
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delaysContentTouches = true
        scrollView.canCancelContentTouches = true
        scrollView.isDirectionalLockEnabled = true

        let host = UIHostingController(
            rootView: DayTimelineContent(
                day: day,
                events: events,
                draft: draft,
                onSelectEvent: onSelectEvent
            )
        )
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []

        scrollView.addSubview(host.view)
        context.coordinator.hostingController = host
        context.coordinator.scrollView = scrollView
        context.coordinator.hostedDay = Calendar.current.startOfDay(for: day)

        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            host.view.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        ])

        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.22
        longPress.allowableMovement = 24
        longPress.cancelsTouchesInView = false
        longPress.delegate = context.coordinator
        scrollView.addGestureRecognizer(longPress)
        context.coordinator.longPress = longPress

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        tap.require(toFail: scrollView.panGestureRecognizer)
        tap.require(toFail: longPress)
        scrollView.addGestureRecognizer(tap)
        context.coordinator.tap = tap

        DispatchQueue.main.async {
            context.coordinator.scrollState.restore(to: scrollView)
        }
        return scrollView
    }

    func updateUIView(_ scrollView: VerticallyLockedScrollView, context: Context) {
        let coordinator = context.coordinator
        let previousDay = coordinator.hostedDay
        coordinator.parent = self
        coordinator.scrollState = scrollState
        coordinator.hostedDay = Calendar.current.startOfDay(for: day)

        coordinator.hostingController?.rootView = DayTimelineContent(
            day: day,
            events: events,
            draft: draft,
            onSelectEvent: onSelectEvent
        )

        if previousDay != coordinator.hostedDay, !coordinator.isTracking, !coordinator.isCreating {
            DispatchQueue.main.async {
                guard !coordinator.isTracking, !coordinator.isCreating else { return }
                coordinator.scrollState.restore(to: scrollView)
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: DayTimelineScrollView
        var scrollState: SharedTimelineScrollState
        var hostingController: UIHostingController<DayTimelineContent>?
        weak var scrollView: VerticallyLockedScrollView?
        weak var tap: UITapGestureRecognizer?
        weak var longPress: UILongPressGestureRecognizer?

        var hostedDay = Date.distantPast
        private(set) var isTracking = false
        private(set) var isCreating = false
        private var createStart: Date?
        private let feedback = UIImpactFeedbackGenerator(style: .light)

        init(_ parent: DayTimelineScrollView) {
            self.parent = parent
            self.scrollState = parent.scrollState
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard parent.draft == nil else { return }
            guard let start = dateIfEmptySlot(gesture) else { return }
            feedback.impactOccurred()
            parent.draft = .thirtyMinutes(day: parent.day, startingAt: start)
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                let startedFresh = parent.draft == nil
                if startedFresh {
                    guard let start = dateIfEmptySlot(gesture) else {
                        softCancel(gesture)
                        return
                    }
                    // Suppress the editor sheet until the finger lifts so duration can be dragged.
                    parent.onAdjustingDraft(true)
                    feedback.impactOccurred()
                    parent.draft = .thirtyMinutes(day: parent.day, startingAt: start)
                }
                guard let draft = parent.draft else {
                    parent.onAdjustingDraft(false)
                    return
                }
                isCreating = true
                createStart = draft.startDate
                scrollView?.isScrollEnabled = false

            case .changed:
                guard isCreating, let start = createStart, let host = hostingController?.view else { return }
                let endMinute = max(Self.snap(gesture.location(in: host).y), minute(from: start) + 30)
                resizeDraft(endMinute: endMinute)

            case .ended, .cancelled, .failed:
                let wasCreating = isCreating
                isCreating = false
                createStart = nil
                scrollView?.isScrollEnabled = true
                if wasCreating {
                    parent.onAdjustingDraft(false)
                }

            default:
                break
            }
        }

        private func resizeDraft(endMinute: CGFloat) {
            guard var draft = parent.draft else { return }
            let dayStart = Calendar.current.startOfDay(for: parent.day)
            let startMinute = minute(from: draft.startDate)
            let end = min(max(endMinute, startMinute + 30), 24 * 60)
            guard let endDate = Calendar.current.date(byAdding: .minute, value: Int(end), to: dayStart) else { return }
            draft = draft.updating(endDate: endDate)
            parent.draft = draft
        }

        private func dateIfEmptySlot(_ gesture: UIGestureRecognizer) -> Date? {
            let point = gesture.location(in: hostingController?.view)
            guard point.x >= TimelineMetrics.gutterWidth else { return nil }
            let minute = min(Self.snap(point.y), CGFloat(24 * 60 - 30))
            if hitsEvent(minute) { return nil }
            let dayStart = Calendar.current.startOfDay(for: parent.day)
            return Calendar.current.date(byAdding: .minute, value: Int(minute), to: dayStart)
        }

        private func hitsEvent(_ minute: CGFloat) -> Bool {
            TimelineLayout.compute(events: parent.events, day: parent.day).contains {
                minute >= $0.startMinute && minute < $0.endMinute
            }
        }

        private func minute(from date: Date) -> CGFloat {
            let dayStart = Calendar.current.startOfDay(for: parent.day)
            return CGFloat(date.timeIntervalSince(dayStart) / 60)
        }

        private func softCancel(_ gesture: UIGestureRecognizer) {
            gesture.isEnabled = false
            gesture.isEnabled = true
        }

        /// Snap to the nearest hour or half-hour mark.
        static func snap(_ y: CGFloat) -> CGFloat {
            let raw = max(0, min(y / TimelineMetrics.hourHeight * 60, CGFloat(24 * 60)))
            return (raw / 30).rounded() * 30
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === tap || gestureRecognizer === longPress {
                if let scrollView, scrollView.isDragging || scrollView.isDecelerating {
                    return false
                }
            }
            if gestureRecognizer === tap {
                return parent.draft == nil && dateIfEmptySlot(gestureRecognizer) != nil
            }
            if gestureRecognizer === longPress {
                if parent.draft != nil { return true }
                return dateIfEmptySlot(gestureRecognizer) != nil
            }
            return true
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isTracking = true
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {
                isTracking = false
                scrollState.remember(scrollView)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            isTracking = false
            scrollState.remember(scrollView)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard isTracking || scrollView.isDragging || scrollView.isDecelerating else { return }
            scrollState.remember(scrollView)
        }
    }
}
