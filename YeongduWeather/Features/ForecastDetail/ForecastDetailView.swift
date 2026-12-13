import Charts
import OSLog
import SwiftUI
import UIKit

private let forecastDetailSignposter = OSSignposter(
    subsystem: "com.yeongdu.YeongduWeather",
    category: "ForecastDetailPerformance"
)

/// 선택 날짜 및 날짜 버튼 이동 요청만 격리하여 보관한다.
/// 날짜 전환 시 `ForecastDetailView.body`(NavigationStack·툴바·메뉴)를 다시 평가하지 않는다.
@Observable
@MainActor
final class ForecastPagerState {
    var selectedDay: Date
    @ObservationIgnored var onNavigate: ((Date) -> Void)?

    init(initialDay: Date) {
        self.selectedDay = initialDay
    }

    func requestNavigation(to date: Date) {
        onNavigate?(date)
    }
}

struct ForecastDetailView: View {
    let request: ForecastDetailRequest
    let repository: WeatherRepository?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.weatherPreferences) private var preferences

    @State private var pagerState: ForecastPagerState
    @State private var cache: ForecastDetailCache
    @State private var chartSelection: ForecastDetailChartSelection
    @State private var category: ForecastDetailTopic
    @State private var temperatureMetric: ForecastDetailMetric
    @State private var warnings = KMAWarningsState()
    @State private var hasOpenedWarnings: Bool
    @State private var historyRevision = 0
    @State private var hasOpenedToday = false
    @State private var isLoadingHistory = false

    init(request: ForecastDetailRequest, repository: WeatherRepository? = nil) {
        self.request = request
        self.repository = repository
        _pagerState = State(initialValue: ForecastPagerState(initialDay: request.initialDay))
        _cache = State(initialValue: ForecastDetailCache(data: request.data, preferences: .default))
        _chartSelection = State(initialValue: ForecastDetailChartSelection(time: request.initialTime))
        _category = State(initialValue: request.initialTopic)
        _temperatureMetric = State(initialValue: request.initialTopic == .apparent ? .apparent : .temperature)
        _hasOpenedWarnings = State(initialValue: request.initialTopic == .warnings)
    }

    var body: some View {
        let _ = cache.updatePreferences(preferences)
        let supportedTopics = cache.supportedTopics
        let availableDates = cache.availableDates

        NavigationStack {
            sheetContent(availableDates: availableDates)
                .background(Color(uiColor: .systemGroupedBackground))
                .navigationTitle(category.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("닫기", systemImage: "xmark") { dismiss() }
                            .labelStyle(.iconOnly)
                            .accessibilityIdentifier("forecast-detail-close")
                    }
                    ToolbarItem(placement: .principal) {
                        Label(category.title, systemImage: category.icon)
                            .labelStyle(.titleAndIcon)
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            ForEach(ForecastDetailTopic.allCases.filter {
                                $0 == category || supportedTopics.contains($0)
                            }) { option in
                                Button {
                                    if category != option {
                                        category = option
                                        chartSelection.clear()
                                        if option == .temperature { temperatureMetric = .temperature }
                                        if option == .apparent { temperatureMetric = .apparent }
                                        if option == .warnings { hasOpenedWarnings = true }
                                    }
                                } label: {
                                    Label(option.title, systemImage: option == category ? "checkmark" : option.icon)
                                }
                            }
                        } label: {
                            Label("기상 정보 종류", systemImage: "line.3.horizontal.decrease")
                                .labelStyle(.iconOnly)
                        }
                        .accessibilityIdentifier("forecast-detail-metric-menu")
                    }
                }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task(id: hasOpenedWarnings) {
            if hasOpenedWarnings && !request.data.isMock { await warnings.loadIfNeeded() }
        }
        // The sheet owns this snapshot. Leaving today's page must not restart its history flight.
        .task(id: hasOpenedToday) {
            guard hasOpenedToday, let repository, !request.data.isMock else { return }
            let day = request.data.today
            let grid = request.data.grid
            let cached = await repository.cachedDetailHistory(grid: grid, day: day)
            guard !Task.isCancelled else { return }
            applyHistory(cached)
            isLoadingHistory = true
            let refreshed = await repository.refreshDetailHistory(grid: grid, day: day)
            guard !Task.isCancelled else { return }
            applyHistory(refreshed)
            isLoadingHistory = false
        }
        .environment(\.calendar, KMACalendar.gregorianKST)
        .environment(\.timeZone, KMACalendar.kstTimeZone)
    }

    private func applyHistory(_ value: WeatherDayHistory) {
        // Retry metadata alone doesn't affect the chart.
        let current = cache.history
        guard value.observations != (current?.observations ?? [:]) || value.forecasts != (current?.forecasts ?? []) else { return }
        historyRevision += 1
        cache.updateHistory(value, revision: historyRevision)
    }

    @ViewBuilder
    private func sheetContent(availableDates: [Date]) -> some View {
        if category == .warnings && !request.data.isMock {
            KMAWarningsContent(state: warnings)
        } else if category.hasDates {
            VStack(spacing: 16) {
                ForecastDateHeader(
                    dateOptions: request.data.dateOptions,
                    availableDates: availableDates,
                    today: request.data.today,
                    pagerState: pagerState,
                    hasPrimaryMetric: category.primaryMetric != nil,
                    reduceMotion: reduceMotion,
                    onSelect: { date in
                        guard availableDates.contains(date) else { return }
                        if date == pagerState.selectedDay { chartSelection.clear() }
                        pagerState.requestNavigation(to: date)
                    },
                    onOpenedToday: {
                        if !hasOpenedToday { hasOpenedToday = true }
                    }
                )
                .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)

                ForecastDayPagingView(
                    dates: availableDates,
                    pagerState: pagerState,
                    cache: cache,
                    locationName: request.locationName,
                    category: category,
                    temperatureMetric: temperatureMetric,
                    preferences: preferences,
                    historyRevision: historyRevision,
                    reduceMotion: reduceMotion,
                    chartSelection: chartSelection,
                    isLoadingHistory: $isLoadingHistory,
                    onChangeTemperatureMetric: { newMetric in
                        chartSelection.clear()
                        temperatureMetric = newMetric
                    }
                )
            }
        } else {
            let model = cache.pageModel(
                for: pagerState.selectedDay,
                category: category,
                temperatureMetric: temperatureMetric
            )
            ScrollView {
                ForecastPageBodyContent(
                    locationName: request.locationName,
                    data: request.data,
                    model: model,
                    chartSelection: chartSelection,
                    isLoadingHistory: $isLoadingHistory,
                    onChangeTemperatureMetric: { newMetric in
                        chartSelection.clear()
                        temperatureMetric = newMetric
                    }
                )
            }
        }
    }
}

// MARK: - 상단 날짜 헤더 (선택 날짜 변화만 독립 관찰)

private struct ForecastDateHeader: View {
    let dateOptions: [Date]
    let availableDates: [Date]
    let today: Date
    let pagerState: ForecastPagerState
    let hasPrimaryMetric: Bool
    let reduceMotion: Bool
    let onSelect: (Date) -> Void
    let onOpenedToday: () -> Void

    var body: some View {
        let selectedDay = pagerState.selectedDay
        let availableSet = Set(availableDates)
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(dateOptions, id: \.self) { date in
                        let selected = selectedDay == date
                        let isToday = today == date
                        let available = availableSet.contains(date)
                        Button {
                            onSelect(date)
                        } label: {
                            VStack(spacing: 4) {
                                Text(WeatherPresentationFormatter.koreanWeekdayKST(for: date)).font(.caption.weight(.medium))
                                Text(KMACalendar.gregorianKST.component(.day, from: date), format: .number)
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                    .padding(6)
                                    .frame(minWidth: 38, minHeight: 38)
                                    .background(selected ? Color.accentColor : .clear, in: Circle())
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .overlay {
                                        if isToday && !selected { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) }
                                    }
                            }
                            .frame(minWidth: 46, minHeight: 58)
                            .foregroundStyle(selected || isToday ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(!available)
                        .opacity(available ? 1 : 0.42)
                        .id(date)
                        .accessibilityLabel(WeatherPresentationFormatter.fullDateKST(for: date) + (isToday ? ", 오늘" : "") + (available ? "" : ", 데이터 없음"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("forecast-date-\(KMACalendar.isoDateStringKST(for: date))")
                    }
                }
                .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedDay, initial: true) { previous, date in
                if date == today && hasPrimaryMetric { onOpenedToday() }
                withAnimation(reduceMotion || previous == date ? nil : .easeInOut(duration: 0.22)) {
                    reader.scrollTo(date, anchor: .center)
                }
            }
        }
    }
}

// MARK: - 네이티브 UIKit 수평 페이징 엔진 (UIScrollView + 최대 5페이지 LRU UIHostingController 풀)

private struct ForecastDayPagingView: UIViewControllerRepresentable {
    let dates: [Date]
    let pagerState: ForecastPagerState
    let cache: ForecastDetailCache
    let locationName: String
    let category: ForecastDetailTopic
    let temperatureMetric: ForecastDetailMetric
    let preferences: WeatherPreferences
    let historyRevision: Int
    let reduceMotion: Bool
    let chartSelection: ForecastDetailChartSelection
    @Binding var isLoadingHistory: Bool
    let onChangeTemperatureMetric: (ForecastDetailMetric) -> Void

    func makeUIViewController(context: Context) -> ForecastPagingViewController {
        ForecastPagingViewController(
            dates: dates,
            pagerState: pagerState,
            cache: cache,
            locationName: locationName,
            category: category,
            temperatureMetric: temperatureMetric,
            preferences: preferences,
            historyRevision: historyRevision,
            reduceMotion: reduceMotion,
            chartSelection: chartSelection,
            isLoadingHistory: $isLoadingHistory,
            onChangeTemperatureMetric: onChangeTemperatureMetric
        )
    }

    func updateUIViewController(_ controller: ForecastPagingViewController, context: Context) {
        controller.applyUpdate(
            dates: dates,
            category: category,
            temperatureMetric: temperatureMetric,
            preferences: preferences,
            historyRevision: historyRevision,
            reduceMotion: reduceMotion,
            isLoadingHistory: $isLoadingHistory,
            onChangeTemperatureMetric: onChangeTemperatureMetric
        )
    }
}

@Observable
@MainActor
private final class HostedForecastPageState {
    var model: ForecastDetailPageModel

    init(model: ForecastDetailPageModel) {
        self.model = model
    }
}

private struct ForecastHostedPageView: View {
    let locationName: String
    let data: ForecastDetailData
    let pageState: HostedForecastPageState
    let chartSelection: ForecastDetailChartSelection
    @Binding var isLoadingHistory: Bool
    let onChangeTemperatureMetric: (ForecastDetailMetric) -> Void

    var body: some View {
        ScrollView {
            ForecastPageBodyContent(
                locationName: locationName,
                data: data,
                model: pageState.model,
                chartSelection: chartSelection,
                isLoadingHistory: $isLoadingHistory,
                onChangeTemperatureMetric: onChangeTemperatureMetric
            )
        }
        .environment(\.calendar, KMACalendar.gregorianKST)
        .environment(\.timeZone, KMACalendar.kstTimeZone)
    }
}

@MainActor
final class ForecastPagingViewController: UIViewController, UIGestureRecognizerDelegate {
    private static let maxCachedPages = 5

    private struct PageSignature: Equatable {
        let category: ForecastDetailTopic
        let temperatureMetric: ForecastDetailMetric
        let preferences: WeatherPreferences
        let historyRevision: Int
    }

    private struct HostedEntry {
        let controller: UIHostingController<ForecastHostedPageView>
        let state: HostedForecastPageState
        var signature: PageSignature
    }

    private struct ActiveJump {
        let targetDate: Date
        let targetIndex: Int
        let slotIndex: Int
        let displacedDate: Date
    }

    /// 일반 `UIView` 스테이지의 `transform`만 이동하므로, 바깥 `UIScrollView` 스크롤 관찰로 인한
    /// `_UIHostingView.layoutSubviews()` 및 Swift Charts `CGDrawingLayer` 픽셀별 재래스터화가 발생하지 않는다.
    let stageView = UIView()
    private lazy var panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))

    private var dates: [Date]
    private let pagerState: ForecastPagerState
    private let cache: ForecastDetailCache
    private let locationName: String
    private var category: ForecastDetailTopic
    private var temperatureMetric: ForecastDetailMetric
    private var preferences: WeatherPreferences
    private var historyRevision: Int
    private var reduceMotion: Bool
    private let chartSelection: ForecastDetailChartSelection
    private var isLoadingHistory: Binding<Bool>
    private var onChangeTemperatureMetric: (ForecastDetailMetric) -> Void

    private var currentIndex: Int = 0
    private var lastLayoutSize: CGSize = .zero
    private var hostedPages: [Date: HostedEntry] = [:]
    private var lruOrder: [Date] = []
    private var activeJump: ActiveJump?
    private var prewarmToken = 0

    private var panStartPoint: CGPoint = .zero
    private var dragOriginOffset: CGFloat = 0
    private var isDraggingHorizontally = false
    private var settlingAnimator: UIViewPropertyAnimator?
    private var settlingGeneration = 0

    init(
        dates: [Date],
        pagerState: ForecastPagerState,
        cache: ForecastDetailCache,
        locationName: String,
        category: ForecastDetailTopic,
        temperatureMetric: ForecastDetailMetric,
        preferences: WeatherPreferences,
        historyRevision: Int,
        reduceMotion: Bool,
        chartSelection: ForecastDetailChartSelection,
        isLoadingHistory: Binding<Bool>,
        onChangeTemperatureMetric: @escaping (ForecastDetailMetric) -> Void
    ) {
        self.dates = dates
        self.pagerState = pagerState
        self.cache = cache
        self.locationName = locationName
        self.category = category
        self.temperatureMetric = temperatureMetric
        self.preferences = preferences
        self.historyRevision = historyRevision
        self.reduceMotion = reduceMotion
        self.chartSelection = chartSelection
        self.isLoadingHistory = isLoadingHistory
        self.onChangeTemperatureMetric = onChangeTemperatureMetric
        self.currentIndex = dates.firstIndex(of: pagerState.selectedDay) ?? 0
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds = true

        stageView.backgroundColor = .clear
        stageView.clipsToBounds = false
        view.addSubview(stageView)

        panGesture.maximumNumberOfTouches = 1
        panGesture.delegate = self
        view.addGestureRecognizer(panGesture)

        pagerState.onNavigate = { [weak self] date in
            self?.navigate(to: date)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if size != lastLayoutSize {
            lastLayoutSize = size
            relayoutAllPages(preservingCurrentIndex: true)
            if !dates.isEmpty {
                ensurePageMounted(at: currentIndex, animateTransition: false)
                scheduleNeighborPrewarm(around: currentIndex)
            }
        }
    }

    private func signature(for date: Date) -> PageSignature {
        let relevantHistory = (date == cache.data.today || temperatureMetric == .apparent || category == .apparent)
            ? historyRevision : 0
        return PageSignature(
            category: category,
            temperatureMetric: temperatureMetric,
            preferences: preferences,
            historyRevision: relevantHistory
        )
    }

    func applyUpdate(
        dates newDates: [Date],
        category newCategory: ForecastDetailTopic,
        temperatureMetric newTemperatureMetric: ForecastDetailMetric,
        preferences newPreferences: WeatherPreferences,
        historyRevision newHistoryRevision: Int,
        reduceMotion newReduceMotion: Bool,
        isLoadingHistory newIsLoadingHistory: Binding<Bool>,
        onChangeTemperatureMetric newOnChange: @escaping (ForecastDetailMetric) -> Void
    ) {
        let datesChanged = newDates != dates
        let temperatureOnlyChanged = newCategory == category
            && newPreferences == preferences
            && newHistoryRevision == historyRevision
            && newTemperatureMetric != temperatureMetric
        let displayChanged = newCategory != category
            || newTemperatureMetric != temperatureMetric
            || newPreferences != preferences
            || newHistoryRevision != historyRevision

        dates = newDates
        category = newCategory
        temperatureMetric = newTemperatureMetric
        preferences = newPreferences
        historyRevision = newHistoryRevision
        reduceMotion = newReduceMotion
        isLoadingHistory = newIsLoadingHistory
        onChangeTemperatureMetric = newOnChange

        if datesChanged {
            let validSet = Set(newDates)
            for staleDate in hostedPages.keys where !validSet.contains(staleDate) {
                removeHostedPage(for: staleDate)
            }
            if let idx = newDates.firstIndex(of: pagerState.selectedDay) {
                currentIndex = idx
            } else {
                currentIndex = min(currentIndex, max(0, newDates.count - 1))
            }
            if lastLayoutSize.width > 0 {
                relayoutAllPages(preservingCurrentIndex: true)
            }
        }

        if displayChanged, !dates.isEmpty, lastLayoutSize.width > 0 {
            let animateActive = temperatureOnlyChanged && !reduceMotion
            ensurePageMounted(at: currentIndex, animateTransition: animateActive)
            // 이웃 페이지는 현재 페이지의 0.3초 전환 애니메이션이 끝난 뒤 유휴 시점에 동기화한다.
            scheduleNeighborPrewarm(around: currentIndex, delay: animateActive ? 0.32 : 0.0)
        }
    }

    private var baseStageTxForCurrentIndex: CGFloat {
        -CGFloat(currentIndex) * lastLayoutSize.width
    }

    private var currentPresentedRelativeOffset: CGFloat {
        let presentedTx = stageView.layer.presentation()?.transform.m41 ?? stageView.layer.transform.m41
        return presentedTx - baseStageTxForCurrentIndex
    }

    private func setStageRelativeOffset(_ relativeX: CGFloat, animated: Bool = false) {
        let tx = baseStageTxForCurrentIndex + relativeX
        if animated {
            stageView.transform = CGAffineTransform(translationX: tx, y: 0)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stageView.layer.transform = CATransform3DMakeTranslation(tx, 0, 0)
            CATransaction.commit()
        }
    }

    private func relayoutAllPages(preservingCurrentIndex: Bool) {
        let width = lastLayoutSize.width
        let height = lastLayoutSize.height
        guard width > 0, height > 0 else { return }

        cancelSettlingAnimation()
        finalizeActiveJumpIfNeeded(snapToTarget: false)

        let totalWidth = width * CGFloat(max(1, dates.count))
        stageView.transform = .identity
        stageView.frame = CGRect(x: 0, y: 0, width: totalWidth, height: height)
        for (idx, date) in dates.enumerated() {
            if let entry = hostedPages[date] {
                entry.controller.view.isHidden = false
                entry.controller.view.frame = CGRect(x: CGFloat(idx) * width, y: 0, width: width, height: height)
            }
        }
        if preservingCurrentIndex {
            setStageRelativeOffset(0)
        }
    }

    private func touchLRU(_ date: Date) {
        if let idx = lruOrder.firstIndex(of: date) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(date)
    }

    private func ensurePageMounted(at index: Int, animateTransition: Bool) {
        guard dates.indices.contains(index), lastLayoutSize.width > 0, lastLayoutSize.height > 0 else { return }
        let date = dates[index]
        let expectedSignature = signature(for: date)
        let width = lastLayoutSize.width
        let height = lastLayoutSize.height

        if var entry = hostedPages[date] {
            touchLRU(date)
            if entry.signature != expectedSignature {
                let updatedModel = cache.pageModel(for: date, category: category, temperatureMetric: temperatureMetric)
                entry.signature = expectedSignature
                hostedPages[date] = entry
                if animateTransition {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        entry.state.model = updatedModel
                    }
                } else {
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        entry.state.model = updatedModel
                    }
                }
            }
            if activeJump?.targetDate != date {
                let targetFrame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: height)
                if entry.controller.view.frame != targetFrame {
                    entry.controller.view.frame = targetFrame
                }
                if activeJump?.displacedDate != date, entry.controller.view.isHidden {
                    entry.controller.view.isHidden = false
                }
            }
            return
        }

        let signpostID = forecastDetailSignposter.makeSignpostID()
        let signpostState = forecastDetailSignposter.beginInterval("MountPage", id: signpostID)
        defer { forecastDetailSignposter.endInterval("MountPage", signpostState) }

        let model = cache.pageModel(for: date, category: category, temperatureMetric: temperatureMetric)
        let pageState = HostedForecastPageState(model: model)
        let rootView = ForecastHostedPageView(
            locationName: locationName,
            data: cache.data,
            pageState: pageState,
            chartSelection: chartSelection,
            isLoadingHistory: isLoadingHistory,
            onChangeTemperatureMetric: onChangeTemperatureMetric
        )
        let controller = UIHostingController(rootView: rootView)
        controller.view.backgroundColor = .clear
        controller.view.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: height)

        addChild(controller)
        stageView.addSubview(controller.view)
        controller.didMove(toParent: self)

        hostedPages[date] = HostedEntry(controller: controller, state: pageState, signature: expectedSignature)
        touchLRU(date)
        evictExcessPages(protectingIndex: currentIndex)
    }

    private func evictExcessPages(protectingIndex center: Int) {
        guard hostedPages.count > Self.maxCachedPages else { return }
        var protected = Set<Date>()
        for offset in -1...1 {
            let idx = center + offset
            if dates.indices.contains(idx) { protected.insert(dates[idx]) }
        }
        if let jump = activeJump {
            protected.insert(jump.targetDate)
            protected.insert(jump.displacedDate)
        }
        var cursor = 0
        while hostedPages.count > Self.maxCachedPages && cursor < lruOrder.count {
            let candidate = lruOrder[cursor]
            if protected.contains(candidate) {
                cursor += 1
            } else {
                removeHostedPage(for: candidate)
            }
        }
    }

    private func removeHostedPage(for date: Date) {
        if let entry = hostedPages.removeValue(forKey: date) {
            entry.controller.willMove(toParent: nil)
            entry.controller.view.removeFromSuperview()
            entry.controller.removeFromParent()
        }
        if let idx = lruOrder.firstIndex(of: date) {
            lruOrder.remove(at: idx)
        }
    }

    private func scheduleNeighborPrewarm(around center: Int, delay: TimeInterval = 0.0) {
        prewarmToken += 1
        let token = prewarmToken
        let neighbors = [center + 1, center - 1].filter { dates.indices.contains($0) }
        guard !neighbors.isEmpty else { return }

        func step(_ remaining: [Int]) {
            guard let next = remaining.first else { return }
            let work = { [weak self] in
                guard let self, self.prewarmToken == token else { return }
                guard !self.isDraggingHorizontally, self.settlingAnimator == nil, self.activeJump == nil else { return }
                let signpostID = forecastDetailSignposter.makeSignpostID()
                let state = forecastDetailSignposter.beginInterval("PrewarmNeighbor", id: signpostID)
                self.ensurePageMounted(at: next, animateTransition: false)
                forecastDetailSignposter.endInterval("PrewarmNeighbor", state)
                if remaining.count > 1 {
                    DispatchQueue.main.async { step(Array(remaining.dropFirst())) }
                }
            }
            if delay > 0 && remaining.count == neighbors.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            } else {
                DispatchQueue.main.async(execute: work)
            }
        }

        step(neighbors)
    }

    private func cancelSettlingAnimation() {
        settlingGeneration += 1
        if let animator = settlingAnimator {
            animator.stopAnimation(true)
            settlingAnimator = nil
        }
    }

    private func navigate(to targetDate: Date) {
        guard !isDraggingHorizontally, let targetIdx = dates.firstIndex(of: targetDate), lastLayoutSize.width > 0 else { return }
        prewarmToken += 1
        cancelSettlingAnimation()
        finalizeActiveJumpIfNeeded(snapToTarget: false)

        if targetIdx == currentIndex {
            setStageRelativeOffset(0)
            commitSettledIndex(targetIdx)
            return
        }

        let width = lastLayoutSize.width
        let height = lastLayoutSize.height
        ensurePageMounted(at: targetIdx, animateTransition: false)

        if reduceMotion {
            currentIndex = targetIdx
            setStageRelativeOffset(0)
            commitSettledIndex(targetIdx)
            return
        }

        if abs(targetIdx - currentIndex) == 1 {
            let endRelative: CGFloat = targetIdx > currentIndex ? -width : width
            animateSettle(toIndex: targetIdx, endRelativeOffset: endRelative, velocity: 0)
            return
        }

        // 멀리 떨어진 날짜 버튼 탭 시 중간 빈 페이지를 지나치지 않고 인접 슬롯으로 1페이지 슬라이드한 뒤 정착한다.
        let step = targetIdx > currentIndex ? 1 : -1
        let slotIndex = currentIndex + step
        guard dates.indices.contains(slotIndex) else {
            currentIndex = targetIdx
            setStageRelativeOffset(0)
            commitSettledIndex(targetIdx)
            return
        }

        let displacedDate = dates[slotIndex]
        hostedPages[displacedDate]?.controller.view.isHidden = true
        if let targetEntry = hostedPages[targetDate] {
            targetEntry.controller.view.isHidden = false
            targetEntry.controller.view.frame = CGRect(x: CGFloat(slotIndex) * width, y: 0, width: width, height: height)
        }
        activeJump = ActiveJump(targetDate: targetDate, targetIndex: targetIdx, slotIndex: slotIndex, displacedDate: displacedDate)
        let endRelative: CGFloat = step > 0 ? -width : width
        animateSettle(toIndex: targetIdx, endRelativeOffset: endRelative, velocity: 0)
    }

    private func finalizeActiveJumpIfNeeded(snapToTarget: Bool) {
        guard let jump = activeJump else { return }
        activeJump = nil
        let width = lastLayoutSize.width
        let height = lastLayoutSize.height
        if let displaced = hostedPages[jump.displacedDate] {
            displaced.controller.view.isHidden = false
            displaced.controller.view.frame = CGRect(x: CGFloat(jump.slotIndex) * width, y: 0, width: width, height: height)
        }
        if let target = hostedPages[jump.targetDate] {
            target.controller.view.frame = CGRect(x: CGFloat(jump.targetIndex) * width, y: 0, width: width, height: height)
        }
        if snapToTarget, width > 0 {
            currentIndex = jump.targetIndex
            setStageRelativeOffset(0)
            commitSettledIndex(jump.targetIndex)
        }
    }

    private func commitSettledIndex(_ index: Int) {
        guard dates.indices.contains(index) else { return }
        let previous = currentIndex
        currentIndex = index
        let newDate = dates[index]
        if previous != index || pagerState.selectedDay != newDate {
            forecastDetailSignposter.emitEvent("PageSettled")
            chartSelection.clear()
            pagerState.selectedDay = newDate
        }
        evictExcessPages(protectingIndex: index)
        scheduleNeighborPrewarm(around: index)
    }

    // MARK: - Interactive Drag & Core Animation Settling

    func applyInteractiveDrag(translationX: CGFloat) {
        guard lastLayoutSize.width > 0, !dates.isEmpty else { return }
        let width = lastLayoutSize.width

        if !isDraggingHorizontally {
            prewarmToken += 1
            let presentedRel = currentPresentedRelativeOffset
            cancelSettlingAnimation()
            if activeJump != nil {
                finalizeActiveJumpIfNeeded(snapToTarget: false)
            }
            // 정착 도중 재터치 시 현재 화면상 위치가 인접 페이지에 더 가까우면 기준 인덱스를 매끄럽게 재기준화한다.
            let visualTx = baseStageTxForCurrentIndex + presentedRel
            let nearestIndex = max(0, min(dates.count - 1, Int((-visualTx / width).rounded())))
            if nearestIndex != currentIndex {
                currentIndex = nearestIndex
                chartSelection.clear()
                pagerState.selectedDay = dates[nearestIndex]
            }
            dragOriginOffset = visualTx - baseStageTxForCurrentIndex
            isDraggingHorizontally = true
        }

        guard !reduceMotion else { return }
        let rawDistance = dragOriginOffset + translationX
        let hasNeighbor: Bool = rawDistance < 0
            ? (currentIndex + 1 < dates.count)
            : (rawDistance > 0 ? currentIndex > 0 : true)
        let clamped = ForecastDaySwipe.offset(rawDistance, width: width, hasNeighbor: hasNeighbor)

        // 이동 방향의 인접 페이지가 아직 마운트되지 않았다면 첫 프레임에 즉시 준비한다.
        if clamped < -0.5, currentIndex + 1 < dates.count {
            ensurePageMounted(at: currentIndex + 1, animateTransition: false)
        } else if clamped > 0.5, currentIndex - 1 >= 0 {
            ensurePageMounted(at: currentIndex - 1, animateTransition: false)
        }
        setStageRelativeOffset(clamped)
    }

    func finishInteractiveDrag(translationX: CGFloat, velocityX: CGFloat) {
        guard isDraggingHorizontally else { return }
        isDraggingHorizontally = false
        let width = lastLayoutSize.width
        guard width > 0, !dates.isEmpty else { return }

        let predicted = translationX + velocityX * 0.2
        let shouldCommit = ForecastDaySwipe.shouldCommit(distance: translationX, predicted: predicted, width: width)
        var targetIndex = currentIndex
        if shouldCommit {
            if translationX < 0, currentIndex + 1 < dates.count {
                targetIndex = currentIndex + 1
            } else if translationX > 0, currentIndex - 1 >= 0 {
                targetIndex = currentIndex - 1
            }
        }
        let endRelative: CGFloat = targetIndex == currentIndex ? 0 : (targetIndex > currentIndex ? -width : width)
        animateSettle(toIndex: targetIndex, endRelativeOffset: endRelative, velocity: velocityX)
    }

    private func animateSettle(toIndex targetIndex: Int, endRelativeOffset: CGFloat, velocity: CGFloat) {
        let width = lastLayoutSize.width
        guard width > 0, dates.indices.contains(targetIndex) else { return }

        cancelSettlingAnimation()
        let generation = settlingGeneration
        let currentRel = currentPresentedRelativeOffset
        setStageRelativeOffset(currentRel)

        let remaining = endRelativeOffset - currentRel
        if reduceMotion || abs(remaining) < 0.5 {
            if activeJump != nil {
                finalizeActiveJumpIfNeeded(snapToTarget: true)
            } else {
                currentIndex = targetIndex
                setStageRelativeOffset(0)
                commitSettledIndex(targetIndex)
            }
            return
        }

        let curve = ForecastDaySwipe.settling(remaining: remaining, velocity: velocity, width: width)
        let timing = UICubicTimingParameters(
            controlPoint1: CGPoint(x: 1.0 / 3.0, y: curve.controlY),
            controlPoint2: CGPoint(x: 2.0 / 3.0, y: 1.0)
        )
        let animator = UIViewPropertyAnimator(duration: curve.seconds, timingParameters: timing)
        animator.isInterruptible = true
        animator.addAnimations { [weak self] in
            self?.setStageRelativeOffset(endRelativeOffset, animated: true)
        }
        animator.addCompletion { [weak self] position in
            guard let self, self.settlingGeneration == generation else { return }
            self.settlingAnimator = nil
            guard position == .end else { return }
            if self.activeJump != nil {
                self.finalizeActiveJumpIfNeeded(snapToTarget: true)
            } else {
                self.currentIndex = targetIndex
                self.setStageRelativeOffset(0)
                self.commitSettledIndex(targetIndex)
            }
        }
        settlingAnimator = animator
        animator.startAnimation()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let distance = gesture.location(in: view).x - panStartPoint.x
        switch gesture.state {
        case .began, .changed:
            applyInteractiveDrag(translationX: distance)
        case .ended:
            finishInteractiveDrag(translationX: distance, velocityX: gesture.velocity(in: view).x)
        case .cancelled, .failed:
            finishInteractiveDrag(translationX: 0, velocityX: 0)
        default:
            break
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === panGesture else { return true }
        // 차트 플롯 내부에서 시작된 터치는 차트 스크러빙에 양보한다.
        var candidate = touch.view
        while let v = candidate, v !== view {
            if v is ForecastHorizontalPan.Anchor { return false }
            candidate = v.superview
        }
        panStartPoint = touch.location(in: view)
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGesture else { return true }
        let point = panGesture.location(in: view)
        return abs(point.x - panStartPoint.x) > 1.6 * abs(point.y - panStartPoint.y)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === panGesture else { return false }
        guard let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return otherGestureRecognizer === scroll.panGestureRecognizer && scroll.isDescendant(of: view)
    }
}

// MARK: - 페이지 본문 콘텐츠 (LazyVStack으로 화면 밖 차트 지연 생성)

private struct ForecastPageBodyContent: View {
    let locationName: String
    let data: ForecastDetailData
    let model: ForecastDetailPageModel
    let chartSelection: ForecastDetailChartSelection
    @Binding var isLoadingHistory: Bool
    let onChangeTemperatureMetric: (ForecastDetailMetric) -> Void

    private var effectivePrimaryMetric: ForecastDetailMetric? {
        model.category.primaryMetric.map { $0.isTemperature ? model.temperatureMetric : $0 }
    }

    var body: some View {
        let day = model.day
        LazyVStack(alignment: .leading, spacing: 16) {
            if let primary = model.category.primaryMetric {
                if model.showsLocationOutsideCard {
                    locationAndDate(for: day)
                        .padding(.horizontal, 14)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        locationAndDate(for: day)
                        summaryContent(
                            for: day,
                            metric: primary,
                            representative: model.sections.first(where: { $0.sectionMetric == primary })?.representative
                                ?? data.representativeReading(for: primary, on: day, category: model.category, preferences: model.preferences)
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                }
                if day.hasData {
                    ForEach(model.sections, id: \.sectionMetric) { section in
                        metricSection(section, on: day)
                    }
                } else {
                    ContentUnavailableView("날씨 데이터 없음", systemImage: "calendar.badge.exclamationmark",
                                           description: Text("이 날짜에 저장된 관측이나 예보가 없습니다."))
                }
            } else {
                nonChartContent(for: day)
            }
            information(for: day)
            if day.start == data.today, model.category.primaryMetric != nil {
                ForecastHistoryStatus(loading: $isLoadingHistory)
            }
        }
        .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
        .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 28)
    }

    private func locationAndDate(for day: ForecastDetailDay) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(locationName).font(.headline)
                Spacer(minLength: 8)
                Text(WeatherPresentationFormatter.fullDateKST(for: day.start)).font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(locationName).font(.headline)
                Text(WeatherPresentationFormatter.fullDateKST(for: day.start)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func summaryContent(
        for day: ForecastDetailDay,
        metric: ForecastDetailMetric,
        representative reading: ForecastDetailReading?
    ) -> some View {
        let preferences = model.preferences
        let value = reading.flatMap { metric.formattedValueText(in: $0, preferences: preferences) }
        let condition = reading.map { reading in
            let aligned = day.condition(at: reading.date)
            return aligned.representativeSummary != .unknown ? aligned : reading.condition
        } ?? day.representativeCondition
        let iconTime = reading?.date ?? day.start.addingTimeInterval(43_200)

        return VStack(alignment: .leading, spacing: 8) {
            if day.hasData {
                HStack(spacing: 9) {
                    if let value {
                        Text(value)
                            .font(.largeTitle.weight(.medium).monospacedDigit())
                            .accessibilityLabel("\(metric.title) \(value)")
                    }
                    if let condition, model.category == .conditions {
                        WeatherConditionIconView(condition: condition,
                            isDaytime: WeatherSceneTheme.isDaytimeKST(at: iconTime), font: .title2)
                    }
                }
                if let reading {
                    if model.category == .conditions {
                        Text(WeatherPresentationFormatter.conditionText(for: condition)).font(.subheadline)
                        if reading.isObserved, let sky = condition?.skyProvenance, sky.product != .ultraShortNowcast {
                            Text("하늘 상태 \(sky.product.detailTitle)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(timeLabel(for: reading, metric: metric)).font(.subheadline)
                    if value == nil {
                        Text("\(metric.title) 수치 없음").font(.caption).foregroundStyle(.secondary)
                    }
                    if metric == .apparent {
                        if let detail = WeatherPresentationFormatter.apparentTemperatureDetail(
                            reading.apparent, unit: preferences.temperatureUnit
                        ) {
                            Text(detail.caption).font(.caption).foregroundStyle(.secondary)
                        } else if let unavailableReason = WeatherPresentationFormatter.apparentTemperatureUnavailableReason(reading.apparent) {
                            Text(unavailableReason).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if metric == .wind {
                        let direction = day.windDirection(at: reading.date)
                        windSummary(direction?.wind ?? reading.wind)
                        if let direction, direction.isObserved != reading.isObserved {
                            Text("풍향 \(direction.sourceLabel(for: .wind))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if value != nil {
                        let sources = Set(reading.sources(for: metric).map(\.product.detailTitle)).sorted()
                        Text(sources.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                } else if let maximum = day.daily?.maxPrecipitationProbabilityPercent, metric == .probability {
                    Text("\(maximum)%").font(.largeTitle.weight(.medium).monospacedDigit())
                    Text("일별 최대 강수확률 · 예보").font(.subheadline)
                } else if let condition, model.category == .conditions {
                    Text(WeatherPresentationFormatter.conditionText(for: condition) + " · 일별 요약")
                        .font(.subheadline)
                }
            }
            if data.isMock || data.isSaved {
                Text(data.isMock ? "예시 데이터" : "저장된 자료")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func extremaSummary(for section: ForecastDetailMetricSectionModel, on day: ForecastDetailDay) -> some View {
        let metric = section.effectiveMetric
        let preferences = model.preferences
        if metric == .temperature, let daily = day.daily,
           daily.minTemperature != nil || daily.maxTemperature != nil {
            let low = WeatherPresentationFormatter.degreeText(daily.minTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            let high = WeatherPresentationFormatter.degreeText(daily.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            Text("일 최고 \(high) · 최저 \(low)")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if metric == .apparent, let range = section.apparentRange {
            let low = WeatherPresentationFormatter.degreeText(range.minCelsius, unit: preferences.temperatureUnit)
            let high = WeatherPresentationFormatter.degreeText(range.maxCelsius, unit: preferences.temperatureUnit)
            let prefix = range.hasFullDayCoverage ? "일" : "제공 시각 기준"
            Text("\(prefix) 최고 \(high) · 최저 \(low)")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if let low = section.minValue, let high = section.maxValue {
            Text("제공 시각 기준 최고 \(metric.formattedNumericValue(high, preferences: preferences)) · 최저 \(metric.formattedNumericValue(low, preferences: preferences))")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func metricSection(_ section: ForecastDetailMetricSectionModel, on day: ForecastDetailDay) -> some View {
        let sectionMetric = section.sectionMetric
        let metric = section.effectiveMetric
        let preferences = model.preferences
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Text(metric.title).font(.headline).accessibilityAddTraits(.isHeader)
                if metric == .probability, let daily = day.daily {
                    if let maximum = daily.maxPrecipitationProbabilityPercent {
                        LabeledContent("일별 최대 강수확률", value: "\(maximum)%").font(.subheadline)
                    }
                    if section.samples.isEmpty {
                        let halves = [("오전", daily.morning), ("오후", daily.afternoon)].compactMap { label, forecast in
                            forecast?.precipitationProbabilityPercent.map { (label, $0) }
                        }
                        ForEach(halves, id: \.0) { label, probability in
                            LabeledContent(label) {
                                ProgressView(value: Double(probability), total: 100) {
                                    Text("\(probability)%").monospacedDigit()
                                }
                                .tint(.cyan)
                            }
                            .font(.subheadline)
                        }
                    }
                }
                if let high = section.maxValue, metric == .wind || metric == .wave {
                    Text("제공 시각 기준 최대 \(metric.formattedNumericValue(high, preferences: preferences))").font(.subheadline)
                }
                if metric == .humidity, let low = section.minValue, let high = section.maxValue {
                    Text("제공 시각 기준 \(metric.formattedNumericValue(low, preferences: preferences))~\(metric.formattedNumericValue(high, preferences: preferences))").font(.subheadline)
                }
                if metric == .apparent || (metric == .temperature && section.samples.isEmpty) {
                    summaryContent(for: day, metric: metric, representative: section.representative)
                }
                if metric == .apparent {
                    if let apparentRange = section.apparentRange {
                        apparentTemperatureRange(apparentRange)
                    } else {
                        Text(metric.emptyStateMessage(on: day))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else if let chartModel = section.chartModel {
                    let isPrimary = metric == effectivePrimaryMetric
                    ForecastDetailChartSummary(
                        day: day,
                        samples: section.samples,
                        metric: metric,
                        selection: chartSelection,
                        isPrimary: isPrimary,
                        now: data.referenceDate,
                        preferences: preferences,
                        representative: section.representative
                    )
                    ForecastDetailChart(
                        model: chartModel,
                        chartSelection: chartSelection,
                        isPrimary: isPrimary
                    )
                    .equatable()
                    if isPrimary, metric.isTemperature { extremaSummary(for: section, on: day) }
                } else if metric == .temperature, let daily = day.daily,
                          daily.minTemperature != nil || daily.maxTemperature != nil {
                    dailyTemperatureRange(daily)
                } else {
                    Text(metric.emptyStateMessage(on: day))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .id(metric)
            .transition(.opacity)

            if sectionMetric.isTemperature {
                Picker("온도 종류", selection: Binding(
                    get: { model.temperatureMetric },
                    set: { value in
                        if value != model.temperatureMetric {
                            onChangeTemperatureMetric(value)
                        }
                    }
                )) {
                    Text("실제 온도").tag(ForecastDetailMetric.temperature)
                    Text("체감 온도").tag(ForecastDetailMetric.apparent)
                }
                .pickerStyle(.segmented)

                if day.hourly.isEmpty, let daily = day.daily {
                    halfDaySummary(daily)
                }
            }

            if section.hasSupplementalValues {
                ForecastSupplementalDisclosure(metric: metric, day: day, preferences: preferences)
            }
            if model.category == .conditions || sectionMetric.isTemperature {
                Text(metric.explanation).font(.caption).foregroundStyle(.secondary).contentTransition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func dailyTemperatureRange(_ daily: DailyForecast) -> some View {
        temperatureRangeSection(
            title: "일별 기온 예보",
            lowCelsius: daily.minTemperature?.valueCelsius,
            highCelsius: daily.maxTemperature?.valueCelsius,
            overallSpan: data.temperatureSpan,
            footnote: "이 날짜에는 시간별 기온 예보가 제공되지 않습니다."
        )
    }

    private func apparentTemperatureRange(_ range: ApparentTemperatureRangeSummary) -> some View {
        temperatureRangeSection(
            title: range.sectionTitle,
            lowCelsius: range.minCelsius,
            highCelsius: range.maxCelsius,
            overallSpan: model.apparentSpan,
            footnote: range.footnote
        )
    }

    private func temperatureRangeSection(
        title: String,
        lowCelsius: Double?,
        highCelsius: Double?,
        overallSpan: (min: Double, max: Double)?,
        footnote: String
    ) -> some View {
        let unit = model.preferences.temperatureUnit
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text("최저 \(WeatherPresentationFormatter.degreeText(lowCelsius, unit: unit))")
                    if lowCelsius != nil, highCelsius != nil {
                        TemperatureRangeBarView(dayMin: lowCelsius, dayMax: highCelsius, overallSpan: overallSpan)
                            .frame(minWidth: 44, maxHeight: 6)
                            .accessibilityHidden(true)
                    }
                    Text("최고 \(WeatherPresentationFormatter.degreeText(highCelsius, unit: unit))")
                }
                VStack(alignment: .leading) {
                    Text("최저 \(WeatherPresentationFormatter.degreeText(lowCelsius, unit: unit))")
                    Text("최고 \(WeatherPresentationFormatter.degreeText(highCelsius, unit: unit))")
                }
            }
            .font(.callout.monospacedDigit())
            Text(footnote)
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func halfDaySummary(_ daily: DailyForecast) -> some View {
        if let morning = daily.morning { halfDayRow("오전", forecast: morning) }
        if let afternoon = daily.afternoon { halfDayRow("오후", forecast: afternoon) }
    }

    private func halfDayRow(_ title: String, forecast: HalfDayForecast) -> some View {
        let probability = forecast.precipitationProbabilityPercent.map { " · 강수확률 \($0)%" } ?? ""
        return Text("\(title) · \(WeatherPresentationFormatter.conditionText(for: forecast.condition))\(probability)")
            .font(.subheadline)
    }

    private func windSummary(_ wind: WindVector) -> some View {
        HStack(spacing: 12) {
            if let degrees = wind.directionDegrees {
                WindDirectionDial(degrees: degrees, tint: .primary, size: 54)
            }
            VStack(alignment: .leading, spacing: 4) {
                if wind.directionDegrees != nil {
                    Text(WeatherPresentationFormatter.windDirectionSummary(wind)).font(.subheadline)
                }
                if let components = WeatherPresentationFormatter.windVectorComponentSummary(wind, unit: model.preferences.windSpeedUnit) {
                    Text(components).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func nonChartContent(for day: ForecastDetailDay) -> some View {
        if model.category == .lightning {
            Text(WeatherPresentationFormatter.fullDateKST(for: day.start)).font(.headline)
            let rows = day.hourly.filter { $0.condition.lightning?.forecastText != nil }
            if rows.isEmpty {
                ContentUnavailableView("낙뢰 예보 없음", systemImage: model.category.icon,
                                       description: Text("선택한 날짜에 제공된 낙뢰 자료가 없습니다."))
            } else {
                ForEach(rows) { slot in
                    LabeledContent(WeatherPresentationFormatter.clockHMStringKST(for: slot.validAt),
                                   value: slot.condition.lightning?.forecastText ?? "")
                }
            }
        } else if model.category == .outlook, let outlook = data.outlook {
            Text("발표 \(WeatherPresentationFormatter.timestampKST(for: outlook.provenance.issuedAt))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(outlook.summaryText).font(.body)
        } else {
            ContentUnavailableView("자료 미제공", systemImage: model.category.icon,
                                   description: Text(model.category.explanation))
        }
    }

    private func information(for day: ForecastDetailDay) -> some View {
        let provenance = model.provenanceSummary
        return VStack(alignment: .leading, spacing: 8) {
            if model.category != .temperature && model.category != .apparent
                && (model.category.primaryMetric != nil || model.category == .lightning || model.category == .outlook) {
                Text(model.category.explanation).font(.subheadline)
            }
            if model.category.primaryMetric == nil {
                LabeledContent("지역", value: locationName)
            }
            if let names = provenance.sourceNames {
                LabeledContent("출처", value: data.isMock ? "예시 · \(names)" : "기상청 · \(names)")
                if let latest = provenance.latestFetchedAt {
                    LabeledContent("자료 수신", value: WeatherPresentationFormatter.timestampKST(for: latest))
                }
            }
            if model.category.hasDates {
                if let daily = day.daily,
                   model.category == .conditions || model.category == .temperature || model.category == .probability {
                    switch daily.resolution {
                    case .grid5km:
                        LabeledContent("일별 예보 범위", value: "5 km 격자")
                    case .regionalMidTerm:
                        LabeledContent("일별 예보 범위", value: "중기 예보 구역")
                    case .mergedGridAndRegional:
                        LabeledContent("일별 예보 범위", value: "5 km 격자 · 중기 예보 구역")
                    }
                }
                LabeledContent("날씨 스냅샷 생성", value: WeatherPresentationFormatter.timestampKST(for: data.updatedAt))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func timeLabel(for reading: ForecastDetailReading, metric: ForecastDetailMetric) -> String {
        let time = WeatherPresentationFormatter.clockHMStringKST(for: reading.date)
        let pastForecast = !reading.isObserved && reading.date < data.referenceDate ? " · 지난 시각" : ""
        return "\(time) \(reading.sourceLabel(for: metric))\(pastForecast)"
    }
}

/// 접혀 있을 때는 24시간 텍스트 행을 생성하지 않고, 펼칠 때만 지연 계산한다.
private struct ForecastSupplementalDisclosure: View {
    let metric: ForecastDetailMetric
    let day: ForecastDetailDay
    let preferences: WeatherPreferences
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(metric == .wind ? "시간별 풍향·풍속" : "시간별 범위·정성 자료", isExpanded: $isExpanded) {
            if isExpanded {
                let rows = buildRows()
                ForEach(rows, id: \.0) { row in
                    LabeledContent(WeatherPresentationFormatter.clockHMStringKST(for: row.0), value: row.1)
                        .font(.subheadline)
                }
            }
        }
        .font(.subheadline)
    }

    private func buildRows() -> [(Date, String)] {
        day.times.compactMap { time -> (Date, String)? in
            let observed = day.observations[time].map(ForecastDetailReading.observed)
            let forecast = day.forecastReading(at: time, for: metric) {
                metric.formattedValueText(in: $0, preferences: preferences) != nil
            }
            switch metric {
            case .precipitation:
                guard let reading = (observed?.precipitation.isAvailable == true ? observed : forecast),
                      metric.numericValue(in: reading, preferences: preferences) == nil else { return nil }
                return (time, WeatherPresentationFormatter.precipitationText(reading.precipitation) + " · " + reading.sourceLabel(for: metric))
            case .snow:
                guard let forecast, metric.numericValue(in: forecast, preferences: preferences) == nil,
                      let text = metric.formattedValueText(in: forecast, preferences: preferences) else { return nil }
                return (time, text)
            case .wind:
                let speed = observed.flatMap { $0.wind.speed != .unavailable ? $0 : nil }
                    ?? day.forecastReading(at: time, for: .wind) { $0.wind.speed != .unavailable }
                let direction = day.windDirection(at: time)
                let labels = [direction.map { WeatherPresentationFormatter.windDirectionSummary($0.wind) + " (\($0.sourceLabel(for: metric)))" },
                              speed.map { WeatherPresentationFormatter.windSpeedText($0.wind.speed, unit: preferences.windSpeedUnit) + " (\($0.sourceLabel(for: metric)))" }]
                    .compactMap { $0 }
                return labels.isEmpty ? nil : (time, labels.joined(separator: " · "))
            default:
                return nil
            }
        }
    }
}

#if DEBUG
#Preview("바람 상세 · 서울") {
    ForecastDetailPreview()
}

private struct ForecastDetailPreview: View {
    @State private var model = WeatherPreviewFixtures.makeDashboardViewModel()
    @State private var request: ForecastDetailRequest?

    var body: some View {
        Color(uiColor: .systemBackground)
            .sheet(item: $request) { ForecastDetailView(request: $0) }
            .task {
                let location = DomesticLocationCatalog.defaultLocation
                await model.performInitialLoadIfNeeded()
                guard let result = model.weatherResult(for: location) else { return }
                let data = ForecastDetailData(result: result)
                request = ForecastDetailRequest(locationName: location.displayName, initialDay: data.today,
                                                data: data, initialTopic: .wind)
            }
    }
}
#endif

private struct ForecastDetailChartSummary: View {
    let day: ForecastDetailDay
    let samples: [ForecastDetailSample]
    let metric: ForecastDetailMetric
    let selection: ForecastDetailChartSelection
    let isPrimary: Bool
    let now: Date
    let preferences: WeatherPreferences
    let representative: ForecastDetailReading?

    var body: some View {
        let selected = selection.value(for: metric, samples: samples, isPrimary: isPrimary)
        let reading = selected?.nearest.reading ?? representative
        let time = selected?.point.id ?? reading?.date
        let iconTime = reading?.date ?? day.start
        let aligned = day.condition(at: iconTime)
        let condition = aligned.representativeSummary == .unknown ? reading?.condition : aligned
        let value = selected.map { formatted($0) }
            ?? reading.flatMap { metric.formattedValueText(in: $0, preferences: preferences) }
        let source = selected?.sourceLabel(for: metric) ?? reading?.sourceLabel(for: metric)
        let product = reading.map { $0.provenance(for: metric).product.detailTitle }
        let attribution: String? = if selected?.interval != nil {
            if let condition, condition.representativeSummary != .unknown {
                String(localized: "날씨 아이콘 \(WeatherPresentationFormatter.clockHMStringKST(for: iconTime)) 기준")
            } else { nil }
        } else {
            product
        }
        let subtitle = [source, attribution].compactMap { $0 }.joined(separator: " · ")

        VStack(spacing: 4) {
            // Fixed text rows scale with Dynamic Type and keep the chart still while scrubbing.
            Text("오전 12:00")
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let time {
                        Text(WeatherPresentationFormatter.clockHMStringKST(for: time)).lineLimit(1)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("0°")
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay {
                    HStack(spacing: 8) {
                        if let condition, condition.representativeSummary != .unknown {
                            WeatherConditionIconView(condition: condition,
                                isDaytime: WeatherSceneTheme.isDaytimeKST(at: iconTime), font: .title2)
                                .accessibilityLabel(WeatherPresentationFormatter.conditionText(for: condition))
                        }
                        Text(value ?? "—")
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityLabel(value.map { "\(metric.title) \($0)" } ?? String(localized: "수치 없음"))
                    }
                }
                .font(.largeTitle.weight(.medium).monospacedDigit())
                .foregroundStyle(.primary)
            Text("기상 자료\n기준 시각")
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay { Text(subtitle).lineLimit(2).multilineTextAlignment(.center) }
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("forecast-chart-summary-\(metric.rawValue)")
    }

    private func formatted(_ selected: ForecastDetailScrubValue) -> String {
        let value = selected.point.value.formatted(.number.precision(.fractionLength(0...1)))
        return value + (metric.isTemperature ? "°" : metric.unit(in: preferences))
    }
}

// Loading status must not change the vertical origin of the prepared charts.
private struct ForecastHistoryStatus: View {
    @Binding var loading: Bool

    var body: some View {
        if loading {
            ProgressView("오늘의 지난 시간 자료 확인 중")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Fail before recognition so the enclosing vertical scroll view, horizontal pager, and sheet retain their pans.
/// A chart plot uses this anchor so horizontal drags inside the plot scrub time without paging the day.
struct ForecastHorizontalPan: UIViewRepresentable {
    var pageContainsPlot: ((CGPoint) -> Bool)?
    let changed: (CGFloat, CGFloat) -> Void
    var ended: ((CGFloat, CGFloat) -> Void)?
    var cancelled: (() -> Void)?

    func makeUIView(context: Context) -> Anchor {
        Anchor(handler: self)
    }

    func updateUIView(_ view: Anchor, context: Context) { view.handler = self }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView, UIGestureRecognizerDelegate {
        var handler: ForecastHorizontalPan
        private var start = CGPoint.zero
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))

        init(handler: ForecastHorizontalPan) {
            self.handler = handler
            super.init(frame: .zero)
            isUserInteractionEnabled = handler.pageContainsPlot == nil
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard window != nil else { return }
            if handler.pageContainsPlot == nil {
                addGestureRecognizer(pan)
            } else {
                var ancestor = superview
                while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
                ancestor?.addGestureRecognizer(pan)
            }
        }

        func detach() { pan.view?.removeGestureRecognizer(pan) }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            start = touch.location(in: self)
            return bounds.contains(start) && handler.pageContainsPlot?(start) != true
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
            // UIKit may reset translation to zero at recognition, especially on fast flicks.
            let point = pan.location(in: self)
            return abs(point.x - start.x) > 1.6 * abs(point.y - start.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer && (scroll === pan.view || isDescendant(of: scroll))
        }

        @objc private func handlePan() {
            let distance = pan.location(in: self).x - start.x
            switch pan.state {
            case .began, .changed: handler.changed(distance, pan.location(in: self).x)
            case .ended: handler.ended?(distance, pan.velocity(in: self).x)
            case .cancelled, .failed: handler.cancelled?()
            default: break
            }
        }
    }
}
