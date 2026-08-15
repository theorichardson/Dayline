import SwiftUI
import UIKit

/// Full month grid (Apple Calendar–style). Months page vertically with a real finger-following
/// drag; tapping a day selects it immediately. When `selectedDay` changes externally, the
/// pager follows that month.
struct MonthCalendarView: View {
    @EnvironmentObject private var calendarStore: CalendarStore

    let selectedDay: Date
    @Binding var displayedMonth: Date
    var onMonthPreview: ((Date) -> Void)? = nil
    let onSelectDay: (Date) -> Void

    var body: some View {
        VStack(spacing: 4) {
            weekdayHeader

            MonthPagerView(
                displayedMonth: $displayedMonth,
                selectedDay: selectedDay,
                calendarStore: calendarStore,
                onMonthPreview: onMonthPreview,
                onSelectDay: onSelectDay
            )
            .frame(height: MonthGridMetrics.gridHeight)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .onChange(of: displayedMonth) { _, newMonth in
            calendarStore.retainMonth(newMonth)
        }
        .onAppear {
            calendarStore.retainMonth(displayedMonth)
        }
    }

    private var weekdayHeader: some View {
        let symbols = Self.weekdaySymbols
        return HStack(spacing: 0) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    static func startOfMonth(for date: Date) -> Date {
        CalendarStore.startOfMonth(for: date)
    }

    static var weekdaySymbols: [String] {
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        guard first > 0, first < symbols.count else { return symbols }
        return Array(symbols[first...]) + Array(symbols[..<first])
    }

    static func daysInMonthGrid(for month: Date) -> [Date] {
        CalendarStore.daysInMonthGrid(for: month)
    }
}

enum MonthGridMetrics {
    static let dayNumberSize: CGFloat = 32
    static let stripeHeight: CGFloat = 5
    /// Max pill width when showing `maxEventStripes` colors.
    static let stripeWidth: CGFloat = 22
    static let rowHeight: CGFloat = 44
    static let rowSpacing: CGFloat = 2
    static let gridHeight: CGFloat = 6 * rowHeight + 5 * rowSpacing
    static let maxEventStripes = 4

    /// Width grows with count: 1 event → circle, more → longer multi-color capsule.
    static func stripeContentWidth(forCount count: Int) -> CGFloat {
        let n = min(max(count, 0), maxEventStripes)
        guard n > 0 else { return 0 }
        if n == 1 { return stripeHeight }
        if n >= maxEventStripes { return stripeWidth }
        let t = CGFloat(n - 1) / CGFloat(maxEventStripes - 1)
        return stripeHeight + (stripeWidth - stripeHeight) * t
    }
}

/// Shared so the hosted month grid can animate selection without rebuilding the page.
private final class MonthDaySelection: ObservableObject {
    @Published var day: Date

    init(day: Date) {
        self.day = Calendar.current.startOfDay(for: day)
    }
}

/// Vertical month pager — UIPageViewController so months track the finger like day paging.
private struct MonthPagerView: UIViewControllerRepresentable {
    @Binding var displayedMonth: Date
    var selectedDay: Date
    var calendarStore: CalendarStore
    var onMonthPreview: ((Date) -> Void)?
    var onSelectDay: (Date) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .vertical
        )
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.view.backgroundColor = .clear
        pager.view.clipsToBounds = true

        DispatchQueue.main.async {
            if let pageScroll = pager.view.subviews.compactMap({ $0 as? UIScrollView }).first {
                pageScroll.isDirectionalLockEnabled = true
                pageScroll.delaysContentTouches = false
                pageScroll.canCancelContentTouches = true
                pageScroll.showsVerticalScrollIndicator = false
            }
        }

        let start = CalendarStore.startOfMonth(for: displayedMonth)
        context.coordinator.currentMonth = start
        pager.setViewControllers(
            [context.coordinator.controller(for: start)],
            direction: .forward,
            animated: false
        )
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        context.coordinator.parent = self

        let previousSelected = context.coordinator.selection.day
        if !Calendar.current.isDate(previousSelected, inSameDayAs: selectedDay) {
            let coordinator = context.coordinator
            let newDay = selectedDay
            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            DispatchQueue.main.async {
                guard !Calendar.current.isDate(coordinator.selection.day, inSameDayAs: newDay) else {
                    return
                }
                if reduceMotion {
                    coordinator.selection.day = newDay
                } else {
                    withAnimation(.spring(duration: 0.28, bounce: 0.22)) {
                        coordinator.selection.day = newDay
                    }
                }
            }
        }

        let month = CalendarStore.startOfMonth(for: displayedMonth)

        if context.coordinator.currentMonth == month {
            return
        }

        // Title updated mid-swipe — don't interrupt the interactive transition.
        if context.coordinator.isUserTransitioning {
            context.coordinator.currentMonth = month
            return
        }

        let direction: UIPageViewController.NavigationDirection =
            month > context.coordinator.currentMonth ? .forward : .reverse
        context.coordinator.currentMonth = month
        pager.setViewControllers(
            [context.coordinator.controller(for: month)],
            direction: direction,
            animated: false
        )
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: MonthPagerView
        var currentMonth: Date
        var isUserTransitioning = false
        let selection: MonthDaySelection
        private var cache: [Date: MonthHostingController] = [:]

        init(parent: MonthPagerView) {
            self.parent = parent
            self.currentMonth = CalendarStore.startOfMonth(for: parent.displayedMonth)
            self.selection = MonthDaySelection(day: parent.selectedDay)
        }

        func hasCached(_ month: Date) -> Bool {
            cache[CalendarStore.startOfMonth(for: month)] != nil
        }

        func page(for month: Date) -> MonthGridPage {
            MonthGridPage(
                selection: selection,
                calendarStore: parent.calendarStore,
                month: month,
                onSelectDay: { [weak self] day in
                    self?.parent.onSelectDay(day)
                }
            )
        }

        func controller(for month: Date) -> MonthHostingController {
            let key = CalendarStore.startOfMonth(for: month)
            if let cached = cache[key] {
                return cached
            }
            let host = MonthHostingController(month: key, rootView: page(for: key))
            cache[key] = host
            pruneCache(around: key)
            return host
        }

        private func pruneCache(around month: Date) {
            let calendar = Calendar.current
            let keep = Set((-2...2).compactMap {
                calendar.date(byAdding: .month, value: $0, to: month).map {
                    CalendarStore.startOfMonth(for: $0)
                }
            })
            cache = cache.filter { keep.contains($0.key) }
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerBefore viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? MonthHostingController,
                  let previous = Calendar.current.date(byAdding: .month, value: -1, to: host.month) else {
                return nil
            }
            return controller(for: previous)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            viewControllerAfter viewController: UIViewController
        ) -> UIViewController? {
            guard let host = viewController as? MonthHostingController,
                  let next = Calendar.current.date(byAdding: .month, value: 1, to: host.month) else {
                return nil
            }
            return controller(for: next)
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            willTransitionTo pendingViewControllers: [UIViewController]
        ) {
            isUserTransitioning = true
            guard let host = pendingViewControllers.first as? MonthHostingController else { return }
            parent.onMonthPreview?(CalendarStore.startOfMonth(for: host.month))
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isUserTransitioning = false
            guard let host = pageViewController.viewControllers?.first as? MonthHostingController else {
                return
            }
            let month = CalendarStore.startOfMonth(for: host.month)
            currentMonth = month
            if completed {
                parent.displayedMonth = month
            }
            parent.onMonthPreview?(month)
        }
    }
}

private final class MonthHostingController: UIHostingController<MonthGridPage> {
    let month: Date

    init(month: Date, rootView: MonthGridPage) {
        self.month = CalendarStore.startOfMonth(for: month)
        super.init(rootView: rootView)
        view.backgroundColor = .clear
        safeAreaRegions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct MonthGridPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var selection: MonthDaySelection
    @ObservedObject var calendarStore: CalendarStore

    let month: Date
    let onSelectDay: (Date) -> Void

    var body: some View {
        let days = CalendarStore.daysInMonthGrid(for: month)
        let rows = days.chunked(into: 7)

        VStack(spacing: MonthGridMetrics.rowSpacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in
                        dayCell(day)
                            .frame(maxWidth: .infinity)
                            .frame(height: MonthGridMetrics.rowHeight)
                    }
                }
            }
        }
        .frame(height: MonthGridMetrics.gridHeight)
        .contentShape(Rectangle())
    }

    private func dayCell(_ day: Date) -> some View {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        let inDisplayedMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let isSelected = calendar.isDate(day, inSameDayAs: selection.day)
        let isToday = calendar.isDateInToday(day)
        let isWeekend = calendar.isDateInWeekend(day)
        let dayNumber = calendar.component(.day, from: day)
        let stripes = Array(
            calendarStore.events(for: dayStart)
                .prefix(MonthGridMetrics.maxEventStripes)
                .map(\.displayColor)
        )

        return Button {
            let start = calendar.startOfDay(for: day)
            if reduceMotion {
                selection.day = start
            } else {
                withAnimation(.spring(duration: 0.28, bounce: 0.22)) {
                    selection.day = start
                }
            }
            onSelectDay(day)
        } label: {
            VStack(spacing: 2) {
                Text("\(dayNumber)")
                    .font(.body.weight(isSelected || isToday ? .bold : .semibold))
                    .foregroundStyle(dayNumberColor(
                        isSelected: isSelected,
                        isToday: isToday,
                        isWeekend: isWeekend,
                        inDisplayedMonth: inDisplayedMonth
                    ))
                    .frame(width: MonthGridMetrics.dayNumberSize, height: MonthGridMetrics.dayNumberSize)
                    .background {
                        Circle()
                            .fill(Color.accentColor)
                            .scaleEffect(isSelected ? 1 : 0.001)
                    }
                    .animation(daySelectionAnimation(isSelected: isSelected), value: isSelected)

                DayEventStripePill(colors: stripes)
                    .opacity(inDisplayedMonth ? 1 : 0.4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(for: day, eventCount: stripes.count))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Expand with a little overshoot; shrink a hair faster so the handoff reads as a pop.
    private func daySelectionAnimation(isSelected: Bool) -> Animation? {
        if reduceMotion { return nil }
        return isSelected
            ? .spring(duration: 0.28, bounce: 0.22)
            : .spring(duration: 0.2, bounce: 0)
    }

    private func accessibilityLabel(for day: Date, eventCount: Int) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        if eventCount == 0 { return date }
        return "\(date), \(eventCount) \(eventCount == 1 ? "event" : "events")"
    }

    private func dayNumberColor(
        isSelected: Bool,
        isToday: Bool,
        isWeekend: Bool,
        inDisplayedMonth: Bool
    ) -> Color {
        if isSelected { return .white }
        if !inDisplayedMonth { return .secondary.opacity(0.45) }
        if isToday { return .accentColor }
        if isWeekend { return .secondary }
        return .primary
    }
}

/// Compact month indicator: one event is a circle; more events stretch into equal color stripes.
private struct DayEventStripePill: View {
    @Environment(\.colorScheme) private var colorScheme

    let colors: [Color]

    var body: some View {
        let contentWidth = MonthGridMetrics.stripeContentWidth(forCount: colors.count)

        Group {
            if colors.isEmpty {
                Color.clear
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                        color.eventDisplayColor(for: colorScheme)
                    }
                }
                .frame(width: contentWidth, height: MonthGridMetrics.stripeHeight)
                .clipShape(Capsule())
            }
        }
        // Fixed slot so day cells stay aligned; pill is centered when shorter.
        .frame(width: MonthGridMetrics.stripeWidth, height: MonthGridMetrics.stripeHeight)
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [] }
        var result: [[Element]] = []
        var index = 0
        while index < count {
            let end = Swift.min(index + size, count)
            result.append(Array(self[index..<end]))
            index = end
        }
        return result
    }
}
