import Foundation
import Observation
import OSLog

/// 개별 페이지의 날씨 로딩 상태
public enum PageWeatherLoadPhase: Equatable, Sendable {
    case idle
    case loading(existing: WeatherLoadResult?)
    case loaded(WeatherLoadResult)
    case locationError(CurrentLocationError, fallback: WeatherLoadResult?)
    case weatherError(WeatherServiceError)

    public var weatherResult: WeatherLoadResult? {
        switch self {
        case .idle, .weatherError:
            return nil
        case .loading(let existing):
            return existing
        case .loaded(let result):
            return result
        case .locationError(_, let fallback):
            return fallback
        }
    }

    public var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

/// 페이지별 관찰 범위를 격리하기 위한 경량 `@Observable` 컨테이너.
/// 한 지역의 로딩/갱신 상태가 바뀌어도 다른 지역 페이지의 SwiftUI `body`를 무효화하지 않는다.
@MainActor
@Observable
private final class PagePhaseBox {
    var phase: PageWeatherLoadPhase

    init(_ phase: PageWeatherLoadPhase = .idle) {
        self.phase = phase
    }
}

/// 앱의 지역 목록·선택 페이지·현재 위치·날씨 스냅샷 상태를 조율하는 화면 모델 (`ARCHITECTURE.md` 준수)
@MainActor
@Observable
public final class WeatherAppViewModel {
    private static let signposter = OSSignposter(
        subsystem: "com.yeongdu.YeongduWeather",
        category: "DashboardPerformance"
    )
    private static let selectionRefreshDebounceDuration: Duration = .milliseconds(180)
    private static let selectionPersistDebounceDuration: Duration = .milliseconds(350)
    private static let currentLocationReuseInterval: TimeInterval = 5 * 60

    let repository: WeatherRepository
    private let locationsStore: SavedLocationsStore
    private let preferencesStore: WeatherPreferencesStore
    private let diagnosticsStore: WeatherRefreshDiagnosticsStore
    private let locationProvider: any CurrentLocationProviding
    private let widgetReloader: any WidgetReloadNotifying
    public let clock: any WeatherClock

    public private(set) var favorites: [WeatherLocation]
    public private(set) var preferences: WeatherPreferences
    @ObservationIgnored private var suppressSelectionAutoRefresh = false
    public var selectedPage: WeatherPageSelection {
        didSet {
            if oldValue != selectedPage {
                Self.signposter.emitEvent("SelectedPageChanged")
                scheduleSelectedPagePersistence()
                if !suppressSelectionAutoRefresh {
                    scheduleSelectionAutoRefresh(for: selectedPage)
                }
            }
        }
    }
    public private(set) var isCurrentLocationPageEnabled: Bool
    public private(set) var currentLocationContext: CurrentLocationWeatherContext?
    public private(set) var permissionState: LocationPermissionState
    public var isLocationsSheetPresented: Bool = false
    var dashboardDetailRequest: ForecastDetailRequest?
    @ObservationIgnored private var widgetRouteID: UUID?

    @ObservationIgnored private var pagePhaseBoxes: [WeatherPageSelection: PagePhaseBox] = [:]
    @ObservationIgnored private var gridWeatherCache: [GridCoordinate: WeatherLoadResult] = [:]
    @ObservationIgnored private var hasPerformedInitialLoad = false
    @ObservationIgnored private var selectionRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var selectionPersistTask: Task<Void, Never>?
    @ObservationIgnored private var hasPendingSelectionPersistence = false

    public var pagePhases: [WeatherPageSelection: PageWeatherLoadPhase] {
        pagePhaseBoxes.mapValues(\.phase)
    }

    public init(
        repository: WeatherRepository,
        locationsStore: SavedLocationsStore,
        preferencesStore: WeatherPreferencesStore = WeatherPreferencesStore(accessMode: .readWrite),
        diagnosticsStore: WeatherRefreshDiagnosticsStore = WeatherRefreshDiagnosticsStore(appGroupIdentifier: nil),
        locationProvider: any CurrentLocationProviding,
        widgetReloader: (any WidgetReloadNotifying)? = nil,
        clock: any WeatherClock = SystemWeatherClock()
    ) {
        self.repository = repository
        self.locationsStore = locationsStore
        self.preferencesStore = preferencesStore
        self.diagnosticsStore = diagnosticsStore
        self.locationProvider = locationProvider
        self.widgetReloader = widgetReloader ?? SystemWidgetReloadNotifier()
        self.clock = clock

        let restored = locationsStore.load()
        self.favorites = restored.favorites
        self.selectedPage = restored.selectedPage
        self.isCurrentLocationPageEnabled = restored.isCurrentLocationPageEnabled
        self.currentLocationContext = restored.lastKnownCurrentLocation
        self.permissionState = locationProvider.permissionState
        self.preferences = preferencesStore.load()
    }

    public func updateTemperatureUnit(_ unit: TemperatureUnit) {
        updatePreferences { current in
            guard current.temperatureUnit != unit else { return false }
            current.temperatureUnit = unit
            return true
        }
    }

    public func updateWindSpeedUnit(_ unit: WindSpeedUnit) {
        updatePreferences { current in
            guard current.windSpeedUnit != unit else { return false }
            current.windSpeedUnit = unit
            return true
        }
    }

    public func updateCurrentLocationNameStyle(_ style: CurrentLocationNameStyle) {
        updatePreferences { current in
            guard current.currentLocationNameStyle != style else { return false }
            current.currentLocationNameStyle = style
            return true
        }
    }

    private func updatePreferences(_ mutate: (inout WeatherPreferences) -> Bool) {
        var updated = preferences
        guard mutate(&updated) else { return }
        preferences = updated
        _ = try? preferencesStore.save(updated)
        widgetReloader.notifyWeatherWidgetsNeedsReload()
    }

    public func clearCachedSnapshotsAndReload() async {
        gridWeatherCache.removeAll()
        for fav in favorites {
            await repository.removeCachedWeather(for: fav.grid)
        }
        if let currentGrid = currentLocationContext?.location.grid {
            await repository.removeCachedWeather(for: currentGrid)
        }
        await refreshPage(selectedPage, forceRefresh: true)
        widgetReloader.notifyWeatherWidgetsNeedsReload()
    }

    /// 위젯 딥 링크(`yeongduweather://weather?...`) 수신 시 카탈로그 검증 후 해당 지역 화면으로 이동한다.
    public func handleDeepLink(_ url: URL) async {
        guard let deepLink = WeatherDeepLink(url: url) else {
            return
        }
        let routeID = UUID()
        widgetRouteID = routeID
        dashboardDetailRequest = nil
        isLocationsSheetPresented = false

        guard let page = await navigateToDeepLinkTarget(deepLink) else {
            return
        }
        presentDeepLinkDetailIfRequested(from: url, for: page, routeID: routeID)
    }

    private func navigateToDeepLinkTarget(_ deepLink: WeatherDeepLink) async -> WeatherPageSelection? {
        switch deepLink {
        case .currentLocation:
            await activateAndSelectCurrentLocation()
            return .currentLocation

        case .location(let id):
            if !favorites.contains(where: { $0.id == id }) {
                // 위젯 지역도 기존 국내 카탈로그 검증을 거친다.
                guard let approvedLocation = DomesticLocationCatalog.location(for: id) else { return nil }
                favorites.append(approvedLocation)
                persistLocationsState()
            }

            let page: WeatherPageSelection = .saved(id)
            suppressSelectionAutoRefresh = true
            selectedPage = page
            suppressSelectionAutoRefresh = false
            await refreshPage(page, forceRefresh: false)
            return page
        }
    }

    private func presentDeepLinkDetailIfRequested(
        from url: URL,
        for page: WeatherPageSelection,
        routeID: UUID
    ) {
        guard widgetRouteID == routeID,
              selectedPage == page,
              let metric = WeatherDeepLink.requestedMetric(from: url),
              let topic = ForecastDetailTopic(deepLinkMetric: metric),
              let resolvedLocation = location(for: page),
              let result = phase(for: page).weatherResult else {
            return
        }

        let detailData = ForecastDetailData(result: result, referenceDate: clock.now)
        guard detailData.supports(topic, preferences: preferences) else { return }
        let title = page == .currentLocation
            ? currentLocationContext?.displayName(for: preferences.currentLocationNameStyle) ?? resolvedLocation.displayName
            : DomesticLocationCatalog.shortDisplayName(for: resolvedLocation)
        dashboardDetailRequest = ForecastDetailRequest(
            locationName: title,
            initialDay: detailData.today,
            data: detailData,
            initialTopic: topic
        )
    }

    /// 현재 위치 페이지(활성 시) + 즐겨찾기 순서대로 구성된 전체 페이지 목록
    public var orderedPages: [WeatherPageSelection] {
        var pages: [WeatherPageSelection] = []
        if isCurrentLocationPageEnabled {
            pages.append(.currentLocation)
        }
        pages.append(contentsOf: favorites.map { .saved($0.id) })
        return pages
    }

    /// 최초 진입 로드.
    /// 권한이 아직 결정되지 않은 경우(`.notDetermined`) 자동으로 권한 팝업을 띄우지 않는다 (`PROJECT_SPEC.md`).
    public func performInitialLoadIfNeeded() async {
        guard !hasPerformedInitialLoad else { return }
        hasPerformedInitialLoad = true
        syncPermissionState()

        // 저장된 캐시를 먼저 즉시 채운 뒤 선택 페이지부터 네트워크/게이트웨이 갱신
        await preloadCachedSnapshots()
        await refreshPage(selectedPage, forceRefresh: false)

        // 동일 격자를 공유하는 즐겨찾기는 1회만 조회하고 나머지는 메모리 캐시를 즉시 재사용
        var processedGrids = Set<GridCoordinate>()
        if let selectedLoc = location(for: selectedPage) {
            processedGrids.insert(selectedLoc.grid)
        }

        for favorite in favorites where .saved(favorite.id) != selectedPage {
            if processedGrids.contains(favorite.grid), let shared = gridWeatherCache[favorite.grid] {
                setPhase(.loaded(shared), for: .saved(favorite.id))
            } else {
                processedGrids.insert(favorite.grid)
                await refreshSavedLocation(favorite, forceRefresh: false)
            }
        }
    }

    public func handleSceneBecameActive() async {
        let previousPermission = permissionState
        syncPermissionState()
        guard hasPerformedInitialLoad else { return }

        if isCurrentLocationPageEnabled {
            switch permissionState {
            case .denied, .restricted:
                let fallback = currentPhaseSnapshot(for: .currentLocation).weatherResult
                    ?? currentLocationContext.flatMap { gridWeatherCache[$0.location.grid] }
                let err: CurrentLocationError = (permissionState == .restricted) ? .permissionRestricted : .permissionDenied
                setPhase(.locationError(err, fallback: fallback), for: .currentLocation)

            case .authorized:
                let becameNewlyAuthorized = (previousPermission != .authorized)
                let wasInLocationError: Bool = {
                    if case .locationError = currentPhaseSnapshot(for: .currentLocation) { return true }
                    return false
                }()
                if becameNewlyAuthorized || wasInLocationError || selectedPage == .currentLocation {
                    await refreshCurrentLocation(forceRefresh: false, userInitiatedPermissionPrompt: false)
                }

            case .notDetermined:
                break
            }
        }

        if selectedPage != .currentLocation {
            await refreshPage(selectedPage, forceRefresh: false)
        }
    }

    public func syncPermissionState() {
        locationProvider.refreshPermissionState()
        let latest = locationProvider.permissionState
        if permissionState != latest {
            permissionState = latest
        }
    }

    // MARK: - 페이지별 날씨 조회

    public func phase(for page: WeatherPageSelection) -> PageWeatherLoadPhase {
        phaseBox(for: page).phase
    }

    public func location(for page: WeatherPageSelection) -> WeatherLocation? {
        switch page {
        case .currentLocation:
            return currentLocationContext?.location
        case .saved(let id):
            return favorites.first(where: { $0.id == id })
        }
    }

    public func weatherResult(for location: WeatherLocation) -> WeatherLoadResult? {
        if let phaseResult = phase(for: .saved(location.id)).weatherResult {
            return phaseResult
        }
        return gridWeatherCache[location.grid]
    }

    public func refreshPage(_ page: WeatherPageSelection, forceRefresh: Bool) async {
        switch page {
        case .currentLocation:
            await refreshCurrentLocation(forceRefresh: forceRefresh, userInitiatedPermissionPrompt: false)
        case .saved(let id):
            guard let loc = favorites.first(where: { $0.id == id }) else { return }
            await refreshSavedLocation(loc, forceRefresh: forceRefresh)
        }
    }

    /// 사용자가 명시적으로 '나의 위치'를 선택·요청했을 때 호출한다.
    public func activateAndSelectCurrentLocation() async {
        if !isCurrentLocationPageEnabled {
            isCurrentLocationPageEnabled = true
            persistLocationsState()
        }
        suppressSelectionAutoRefresh = true
        selectedPage = .currentLocation
        suppressSelectionAutoRefresh = false
        await refreshCurrentLocation(forceRefresh: false, userInitiatedPermissionPrompt: true)
    }

    public func disableCurrentLocationPage() {
        guard isCurrentLocationPageEnabled else { return }
        isCurrentLocationPageEnabled = false
        removePhase(for: .currentLocation)
        if selectedPage == .currentLocation, let first = favorites.first {
            suppressSelectionAutoRefresh = true
            selectedPage = .saved(first.id)
            suppressSelectionAutoRefresh = false
        }
        normalizeIfEmptyAndPersist()
    }

    public func fetchPreviewWeather(for location: WeatherLocation) async throws -> WeatherLoadResult {
        let result = try await repository.weather(for: location, forceRefresh: false)
        gridWeatherCache[location.grid] = result
        return result
    }

    /// 지연 예약된 선택 페이지 저장이 있으면 즉시 디스크에 반영한다 (백그라운드 전환/종료 대비).
    public func flushPendingSelectionPersistence() {
        selectionPersistTask?.cancel()
        selectionPersistTask = nil
        guard hasPendingSelectionPersistence else { return }
        hasPendingSelectionPersistence = false
        persistLocationsState(reloadWidgets: false)
    }

    // MARK: - 즐겨찾기 추가·삭제·재정렬

    public func isFavorite(_ id: LocationID) -> Bool {
        favorites.contains(where: { $0.id == id })
    }

    public func addFavorite(_ location: WeatherLocation, selectImmediately: Bool = true) {
        if !isFavorite(location.id) {
            favorites.append(location)
        }
        if selectImmediately {
            suppressSelectionAutoRefresh = true
            selectedPage = .saved(location.id)
            suppressSelectionAutoRefresh = false
        }
        persistLocationsState()
        Task { await refreshSavedLocation(location, forceRefresh: false) }
    }

    public func removeFavorites(atOffsets offsets: IndexSet) {
        let removedLocations = offsets.map { favorites[$0] }
        for index in offsets.sorted(by: >) {
            favorites.remove(at: index)
        }
        for removed in removedLocations {
            removePhase(for: .saved(removed.id))
            cleanupOrphanedGridCacheIfNeeded(for: removed.grid)
        }
        normalizeIfEmptyAndPersist()
    }

    public func removeFavorite(id: LocationID) {
        guard let idx = favorites.firstIndex(where: { $0.id == id }) else { return }
        removeFavorites(atOffsets: IndexSet(integer: idx))
    }

    public func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !source.isEmpty else { return }
        let moving = source.map { favorites[$0] }
        var remaining = favorites
        for index in source.sorted(by: >) {
            remaining.remove(at: index)
        }
        let adjustedDestination = destination - source.filter { $0 < destination }.count
        let clamped = min(max(0, adjustedDestination), remaining.count)
        remaining.insert(contentsOf: moving, at: clamped)
        favorites = remaining
        persistLocationsState()
    }

    // MARK: - 내부 구현

    private func phaseBox(for page: WeatherPageSelection) -> PagePhaseBox {
        if let existing = pagePhaseBoxes[page] {
            return existing
        }
        let box = PagePhaseBox()
        pagePhaseBoxes[page] = box
        return box
    }

    private func currentPhaseSnapshot(for page: WeatherPageSelection) -> PageWeatherLoadPhase {
        pagePhaseBoxes[page]?.phase ?? .idle
    }

    private func setPhase(_ newPhase: PageWeatherLoadPhase, for page: WeatherPageSelection) {
        let box = phaseBox(for: page)
        if box.phase != newPhase {
            box.phase = newPhase
        }
    }

    private func removePhase(for page: WeatherPageSelection) {
        pagePhaseBoxes[page] = nil
    }

    private func scheduleSelectionAutoRefresh(for page: WeatherPageSelection) {
        selectionRefreshTask?.cancel()
        selectionRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: Self.selectionRefreshDebounceDuration)
            guard !Task.isCancelled, let self, self.selectedPage == page else { return }
            await self.refreshPage(page, forceRefresh: false)
        }
    }

    private func scheduleSelectedPagePersistence() {
        hasPendingSelectionPersistence = true
        selectionPersistTask?.cancel()
        selectionPersistTask = Task { [weak self] in
            try? await Task.sleep(for: Self.selectionPersistDebounceDuration)
            guard !Task.isCancelled, let self else { return }
            let state = self.makeSavedLocationsState()
            let store = self.locationsStore
            self.hasPendingSelectionPersistence = false
            await Task.detached(priority: .utility) {
                _ = try? store.save(state)
            }.value
        }
    }

    private func preloadCachedSnapshots() async {
        if let currentCtx = currentLocationContext,
           let cached = await repository.cachedWeather(for: currentCtx.location.grid) {
            gridWeatherCache[currentCtx.location.grid] = cached
            if isCurrentLocationPageEnabled {
                setPhase(.loaded(cached), for: .currentLocation)
            }
        }

        for fav in favorites {
            if let cached = await repository.cachedWeather(for: fav.grid) {
                gridWeatherCache[fav.grid] = cached
                setPhase(.loaded(cached), for: .saved(fav.id))
            }
        }
    }

    private func refreshSavedLocation(_ location: WeatherLocation, forceRefresh: Bool) async {
        let signpostState = Self.signposter.beginInterval("RefreshSavedLocation")
        defer { Self.signposter.endInterval("RefreshSavedLocation", signpostState) }

        let key: WeatherPageSelection = .saved(location.id)
        let currentPhase = currentPhaseSnapshot(for: key)
        let previous = currentPhase.weatherResult ?? gridWeatherCache[location.grid]

        // 스와이프 자동 조회 시 캐시가 신선하면 `.loading` 전환 없이 즉시 유지/반영한다.
        if !forceRefresh, let previous, !(await repository.needsRefresh(for: location)) {
            if case .loaded = currentPhase {
                return
            }
            setPhase(.loaded(previous), for: key)
            return
        }

        // 표시할 기존 날씨 데이터가 없거나 사용자가 명시적으로 강제 새로고침한 경우에만 `.loading`을 노출한다.
        if forceRefresh || previous == nil {
            setPhase(.loading(existing: previous), for: key)
        }

        do {
            let result = try await repository.weather(for: location, forceRefresh: forceRefresh)
            gridWeatherCache[location.grid] = result
            setPhase(.loaded(result), for: key)
            recordAppLoadDiagnostics(result)
            if result.source == .network {
                widgetReloader.notifyWeatherWidgetsNeedsReload()
            }
        } catch is CancellationError {
            if let previous {
                setPhase(.loaded(previous), for: key)
            }
        } catch let error as WeatherServiceError {
            diagnosticsStore.recordServiceError(error, actor: .app, at: clock.now)
            if let previous {
                setPhase(.loaded(previous), for: key)
            } else {
                setPhase(.weatherError(error), for: key)
            }
        } catch {
            if let previous {
                setPhase(.loaded(previous), for: key)
            } else {
                setPhase(.weatherError(.temporaryServerFailure(statusCode: nil)), for: key)
            }
        }
    }

    private func refreshCurrentLocation(
        forceRefresh: Bool,
        userInitiatedPermissionPrompt: Bool
    ) async {
        let signpostState = Self.signposter.beginInterval("RefreshCurrentLocation")
        defer { Self.signposter.endInterval("RefreshCurrentLocation", signpostState) }

        syncPermissionState()
        let currentPhase = currentPhaseSnapshot(for: .currentLocation)
        let fallbackResult = currentLocationContext.flatMap {
            currentPhase.weatherResult ?? gridWeatherCache[$0.location.grid]
        }

        // 최초/자동 갱신 시 아직 권한 미결정 상태면 팝업을 띄우지 않고 안내 상태로 둔다.
        if permissionState == .notDetermined && !userInitiatedPermissionPrompt {
            setPhase(.idle, for: .currentLocation)
            return
        }

        let isCurrentlyLoaded: Bool = {
            if case .loaded = currentPhase { return true }
            return false
        }()

        if await tryReuseRecentCurrentLocation(
            isCurrentlyLoaded: isCurrentlyLoaded,
            fallbackResult: fallbackResult,
            forceRefresh: forceRefresh,
            userInitiatedPermissionPrompt: userInitiatedPermissionPrompt
        ) {
            return
        }

        if forceRefresh || fallbackResult == nil || !isCurrentlyLoaded {
            setPhase(.loading(existing: fallbackResult), for: .currentLocation)
        }

        do {
            let resolved = try await locationProvider.requestCurrentLocation()
            syncPermissionState()
            let (nextContext, locationChanged) = Self.mergedCurrentLocationContext(
                resolved: resolved,
                preserving: currentLocationContext
            )
            currentLocationContext = nextContext
            if locationChanged {
                persistLocationsState(reloadWidgets: false)
            }

            let weather = try await repository.weather(
                for: nextContext.location,
                forceRefresh: forceRefresh
            )
            gridWeatherCache[nextContext.location.grid] = weather
            setPhase(.loaded(weather), for: .currentLocation)
            recordAppLoadDiagnostics(weather)
            if locationChanged || weather.source == .network {
                widgetReloader.notifyWeatherWidgetsNeedsReload()
            }
        } catch is CancellationError {
            if let fallbackResult {
                setPhase(.loaded(fallbackResult), for: .currentLocation)
            }
        } catch let locError as CurrentLocationError {
            syncPermissionState()
            let effectiveFallback = await recoverWeatherFromLastKnownLocation(
                on: locError,
                fallbackResult: fallbackResult,
                forceRefresh: forceRefresh
            )
            setPhase(.locationError(locError, fallback: effectiveFallback), for: .currentLocation)
        } catch let serviceError as WeatherServiceError {
            diagnosticsStore.recordServiceError(serviceError, actor: .app, at: clock.now)
            if let fallbackResult {
                setPhase(.loaded(fallbackResult), for: .currentLocation)
            } else {
                setPhase(.weatherError(serviceError), for: .currentLocation)
            }
        } catch {
            setPhase(.locationError(.invalidFix, fallback: fallbackResult), for: .currentLocation)
        }
    }

    /// 최근 5분 내 확인된 현재 위치가 유효하면 GPS/역지오코딩 재호출 없이 기존 위치를 재사용한다.
    private func tryReuseRecentCurrentLocation(
        isCurrentlyLoaded: Bool,
        fallbackResult: WeatherLoadResult?,
        forceRefresh: Bool,
        userInitiatedPermissionPrompt: Bool
    ) async -> Bool {
        guard !forceRefresh,
              !userInitiatedPermissionPrompt,
              permissionState == .authorized,
              isCurrentlyLoaded,
              let ctx = currentLocationContext,
              let fallbackResult,
              abs(clock.now.timeIntervalSince(ctx.resolvedAt)) < Self.currentLocationReuseInterval else {
            return false
        }

        if !(await repository.needsRefresh(for: ctx.location)) {
            return true
        }

        do {
            let weather = try await repository.weather(for: ctx.location, forceRefresh: false)
            gridWeatherCache[ctx.location.grid] = weather
            setPhase(.loaded(weather), for: .currentLocation)
            recordAppLoadDiagnostics(weather)
            if weather.source == .network {
                widgetReloader.notifyWeatherWidgetsNeedsReload()
            }
        } catch is CancellationError {
            setPhase(.loaded(fallbackResult), for: .currentLocation)
        } catch let serviceError as WeatherServiceError {
            diagnosticsStore.recordServiceError(serviceError, actor: .app, at: clock.now)
            setPhase(.loaded(fallbackResult), for: .currentLocation)
        } catch {
            setPhase(.loaded(fallbackResult), for: .currentLocation)
        }
        return true
    }

    private static func mergedCurrentLocationContext(
        resolved: CurrentLocationWeatherContext,
        preserving previous: CurrentLocationWeatherContext?
    ) -> (context: CurrentLocationWeatherContext, didChange: Bool) {
        let nextContext: CurrentLocationWeatherContext
        if let previous,
           resolved.administrativeName == nil,
           previous.location.grid == resolved.location.grid {
            nextContext = CurrentLocationWeatherContext(
                location: WeatherLocation(
                    id: resolved.location.id,
                    displayName: previous.location.displayName,
                    administrativeCode: resolved.location.administrativeCode,
                    grid: resolved.location.grid,
                    midTermRegion: resolved.location.midTermRegion
                ),
                isReducedAccuracy: resolved.isReducedAccuracy,
                resolvedAt: resolved.resolvedAt,
                administrativeName: previous.administrativeName,
                coordinate: resolved.coordinate
            )
        } else {
            nextContext = resolved
        }

        let didChange = previous?.location != nextContext.location
            || previous?.administrativeName != nextContext.administrativeName
            || previous?.isReducedAccuracy != nextContext.isReducedAccuracy
        return (nextContext, didChange)
    }

    /// 새 GPS 좌표를 즉시 얻지 못했더라도 권한이 허용되어 있고 마지막 정상 위치가 있으면 해당 격자의 기상 데이터를 갱신한다.
    private func recoverWeatherFromLastKnownLocation(
        on locError: CurrentLocationError,
        fallbackResult: WeatherLoadResult?,
        forceRefresh: Bool
    ) async -> WeatherLoadResult? {
        guard permissionState == .authorized,
              let lastKnown = currentLocationContext,
              Self.canFallbackToLastKnownLocation(on: locError),
              let refreshed = try? await repository.weather(for: lastKnown.location, forceRefresh: forceRefresh) else {
            return fallbackResult
        }
        gridWeatherCache[lastKnown.location.grid] = refreshed
        recordAppLoadDiagnostics(refreshed)
        if refreshed.source == .network {
            widgetReloader.notifyWeatherWidgetsNeedsReload()
        }
        return refreshed
    }

    private func recordAppLoadDiagnostics(_ result: WeatherLoadResult) {
        diagnosticsStore.recordLoadResult(result, actor: .app, at: clock.now)
    }

    private static func canFallbackToLastKnownLocation(on error: CurrentLocationError) -> Bool {
        switch error {
        case .timeout, .invalidFix, .underlyingFailure:
            return true
        case .permissionDenied, .permissionRestricted, .locationServicesDisabled, .outsideSupportedKoreaRegion:
            return false
        }
    }

    private func cleanupOrphanedGridCacheIfNeeded(for grid: GridCoordinate) {
        let stillReferencedByFavorite = favorites.contains(where: { $0.grid == grid })
        let stillReferencedByCurrent = isCurrentLocationPageEnabled && currentLocationContext?.location.grid == grid
        guard !stillReferencedByFavorite && !stillReferencedByCurrent else { return }

        gridWeatherCache[grid] = nil
        Task { await repository.removeCachedWeather(for: grid) }
    }

    private func normalizeIfEmptyAndPersist() {
        let normalized = SavedLocationsStore.normalized(makeSavedLocationsState())
        self.favorites = normalized.favorites
        self.isCurrentLocationPageEnabled = normalized.isCurrentLocationPageEnabled
        if self.selectedPage != normalized.selectedPage {
            suppressSelectionAutoRefresh = true
            self.selectedPage = normalized.selectedPage
            suppressSelectionAutoRefresh = false
        }
        persistLocationsState()
    }

    private func makeSavedLocationsState() -> SavedLocationsState {
        SavedLocationsState(
            favorites: favorites,
            selectedPage: selectedPage,
            isCurrentLocationPageEnabled: isCurrentLocationPageEnabled,
            lastKnownCurrentLocation: currentLocationContext
        )
    }

    private func persistLocationsState(reloadWidgets: Bool = true) {
        selectionPersistTask?.cancel()
        selectionPersistTask = nil
        hasPendingSelectionPersistence = false
        _ = try? locationsStore.save(makeSavedLocationsState())
        if reloadWidgets {
            widgetReloader.notifyWeatherWidgetsNeedsReload()
        }
    }
}
