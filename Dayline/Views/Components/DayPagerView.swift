import SwiftUI
import UIKit

/// Native horizontal page controller for day-to-day swiping.
struct DayPagerView<Page: View>: UIViewControllerRepresentable {
    var selectedDay: Date
    /// Called when a swipe passes the commit threshold (pending page). Keep this lightweight.
    var onDayPreview: ((Date) -> Void)? = nil
    /// Called when a swipe finishes on a new day (or a programmatic selection settles).
    var onDayChange: (Date) -> Void
    @ViewBuilder var pageContent: (Date) -> Page

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal
        )
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .clear

        DispatchQueue.main.async {
            if let pageScroll = pager.view.subviews.compactMap({ $0 as? UIScrollView }).first {
                pageScroll.isDirectionalLockEnabled = true
                pageScroll.delaysContentTouches = false
                pageScroll.canCancelContentTouches = true
            }
        }

        let start = Calendar.current.startOfDay(for: selectedDay)
        context.coordinator.displayedDay = start
        pager.setViewControllers(
            [context.coordinator.controller(for: start)],
            direction: .forward,
            animated: false
        )
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        let day = Calendar.current.startOfDay(for: selectedDay)

        // Only replace pages when the selected day jumps (Today / date picker / month tap).
        // Do NOT rebuild page roots on every draft resize — that freezes the app.
        guard context.coordinator.displayedDay != day else { return }

        // Mid-swipe the pager is ahead of `selectedDay` until settle — don't snap back.
        if context.coordinator.isUserTransitioning {
            return
        }

        let direction: UIPageViewController.NavigationDirection =
            day > context.coordinator.displayedDay ? .forward : .reverse
        context.coordinator.displayedDay = day

        // Apply immediately so month-grid taps aren't waiting on the next run-loop turn.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pager.setViewControllers(
            [context.coordinator.controller(for: day)],
            direction: direction,
            animated: false
        )
        CATransaction.commit()
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: DayPagerView
        var displayedDay: Date
        var isUserTransitioning = false
        private var cache: [Date: DayHostingController<Page>] = [:]

        init(parent: DayPagerView) {
            self.parent = parent
            self.displayedDay = Calendar.current.startOfDay(for: parent.selectedDay)
        }

        func controller(for day: Date) -> DayHostingController<Page> {
            let key = Calendar.current.startOfDay(for: day)
            if let cached = cache[key] {
                // Keep the existing controller; its SwiftUI tree observes stores itself.
                cached.rootView = parent.pageContent(key)
                return cached
            }
            let host = DayHostingController(day: key, rootView: parent.pageContent(key))
            cache[key] = host
            pruneCache(around: key)
            return host
        }

        private func pruneCache(around day: Date) {
            let calendar = Calendar.current
            let keep = Set((-2...2).compactMap { calendar.date(byAdding: .day, value: $0, to: day) })
            cache = cache.filter { keep.contains($0.key) }
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? DayHostingController<Page>,
                  let previous = Calendar.current.date(byAdding: .day, value: -1, to: host.day) else {
                return nil
            }
            return controller(for: previous)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? DayHostingController<Page>,
                  let next = Calendar.current.date(byAdding: .day, value: 1, to: host.day) else {
                return nil
            }
            return controller(for: next)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            willTransitionTo pendingViewControllers: [UIViewController]
        ) {
            isUserTransitioning = true
            guard let host = pendingViewControllers.first as? DayHostingController<Page> else { return }
            let day = Calendar.current.startOfDay(for: host.day)
            displayedDay = day
            parent.onDayPreview?(day)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isUserTransitioning = false
            guard let host = pageViewController.viewControllers?.first as? DayHostingController<Page> else {
                return
            }
            let day = Calendar.current.startOfDay(for: host.day)
            displayedDay = day
            if completed {
                parent.onDayChange(day)
            } else {
                // Swipe cancelled — put highlight back on the page that stayed.
                parent.onDayPreview?(day)
            }
        }
    }
}

final class DayHostingController<Content: View>: UIHostingController<Content> {
    let day: Date

    init(day: Date, rootView: Content) {
        self.day = Calendar.current.startOfDay(for: day)
        super.init(rootView: rootView)
        view.backgroundColor = .clear
        safeAreaRegions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
