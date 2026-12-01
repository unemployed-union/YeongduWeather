import Foundation
import Observation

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

/// 앱의 지역 목록·선택 페이지·현재 위치·날씨 스냅샷 상태를 조율하는 화면 모델 (`ARCHITECTURE.md` 준수)
@MainActor
@Observable
public final class WeatherAppViewModel {
    private let repository: WeatherRepository
    private let locationsStore: SavedLocationsStore
    private let preferencesStore: WeatherPreferencesStore
    private let diagnosticsStore: WeatherRefreshDiagnosticsStore
    private let locationProvider: any CurrentLocationProviding
    private let widgetReloader: any WidgetReloadNotifying
    public let clock: any WeatherClock

    public private(set) var favorites: [WeatherLocation]
    public private(set) var preferences: WeatherPreferences
    private var suppressSelectionAutoRefresh = false
    public var selectedPage: WeatherPageSelection {
        didSet {
            if oldValue != selectedPage {
                persistLocationsState()
                if !suppressSelectionAutoRefresh {
                    Task { await refreshPage(selectedPage, forceRefresh: false) }
                }
            }
        }
    }
    public private(set) var isCurrentLocationPageEnabled: Bool
    public private(set) var currentLocationContext: CurrentLocationWeatherContext?
    public private(set) var permissionState: LocationPermissionState
    public var isLocationsSheetPresented: Bool = false
    var dashboardDetailRequest: ForecastDetailRequest?
    private var widgetRouteID: UUID?

    public private(set) var pagePhases: [WeatherPageSelection: PageWeatherLoadPhase] = [:]
    private var gridWeatherCache: [GridCoordinate: WeatherLoadResult] = [:]
    private var hasPerformedInitialLoad = false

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
        guard preferences.temperatureUnit != unit else { return }
        preferences.temperatureUnit = unit
        _ = try? preferencesStore.save(preferences)
        widgetReloader.notifyWeatherWidgetsNeedsReload()
    }

    public func updateWindSpeedUnit(_ unit: WindSpeedUnit) {
        guard preferences.windSpeedUnit != unit else { return }
        preferences.windSpeedUnit = unit
        _ = try? preferencesStore.save(preferences)
        widgetReloader.notifyWeatherWidgetsNeedsReload()
    }

    public func updateCurrentLocationNameStyle(_ style: CurrentLocationNameStyle) {
        guard preferences.currentLocationNameStyle != style else { return }
        preferences.currentLocationNameStyle = style
        _ = try? preferencesStore.save(preferences)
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
        let page: WeatherPageSelection

        switch deepLink {
        case .currentLocation:
            page = .currentLocation
            await activateAndSelectCurrentLocation()

        case .location(let id):
            if !favorites.contains(where: { $0.id == id }) {
                // 위젯 지역도 기존 국내 카탈로그 검증을 거친다.
                guard let approvedLocation = DomesticLocationCatalog.location(for: id) else { return }
                favorites.append(approvedLocation)
                persistLocationsState()
            }

            page = .saved(id)
            suppressSelectionAutoRefresh = true
            selectedPage = page
            suppressSelectionAutoRefresh = false
            await refreshPage(page, forceRefresh: false)
        }

        guard widgetRouteID == routeID, selectedPage == page,
              let rawMetric = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "metric" })?.value,
              let metric = LockScreenWeatherMetric(rawValue: rawMetric),
              let location = location(for: page),
              let result = phase(for: page).weatherResult else { return }

        let topic: ForecastDetailTopic
        switch metric {
        case .conditions: return
        case .hourly, .daily: topic = .conditions
        case .temperature: topic = .temperature
        case .apparent: topic = .apparent
        case .probability: topic = .probability
        case .humidity: topic = .humidity
        case .wind: topic = .wind
        }
        let data = ForecastDetailData(result: result)
        guard data.supports(topic, preferences: preferences) else { return }
        let title = page == .currentLocation
            ? currentLocationContext?.displayName(for: preferences.currentLocationNameStyle) ?? location.displayName
            : DomesticLocationCatalog.shortDisplayName(for: location)
        dashboardDetailRequest = ForecastDetailRequest(locationName: title, initialDay: data.today, data: data, initialTopic: topic)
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
                pagePhases[.saved(favorite.id)] = .loaded(shared)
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
                let fallback = pagePhases[.currentLocation]?.weatherResult
                    ?? currentLocationContext.flatMap { gridWeatherCache[$0.location.grid] }
                let err: CurrentLocationError = (permissionState == .restricted) ? .permissionRestricted : .permissionDenied
                pagePhases[.currentLocation] = .locationError(err, fallback: fallback)

            case .authorized:
                let becameNewlyAuthorized = (previousPermission != .authorized)
                let wasInLocationError: Bool = {
                    if case .locationError = pagePhases[.currentLocation] { return true }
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
        permissionState = locationProvider.permissionState
    }

    // MARK: - 페이지별 날씨 조회

    public func phase(for page: WeatherPageSelection) -> PageWeatherLoadPhase {
        pagePhases[page] ?? .idle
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
        if let phaseResult = pagePhases[.saved(location.id)]?.weatherResult {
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
        pagePhases[.currentLocation] = nil
        if selectedPage == .currentLocation, let first = favorites.first {
            selectedPage = .saved(first.id)
        }
        normalizeIfEmptyAndPersist()
    }

    public func fetchPreviewWeather(for location: WeatherLocation) async throws -> WeatherLoadResult {
        let result = try await repository.weather(for: location, forceRefresh: false)
        gridWeatherCache[location.grid] = result
        return result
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
            pagePhases[.saved(removed.id)] = nil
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

    private func preloadCachedSnapshots() async {
        if let currentCtx = currentLocationContext,
           let cached = await repository.cachedWeather(for: currentCtx.location.grid) {
            gridWeatherCache[currentCtx.location.grid] = cached
            if isCurrentLocationPageEnabled {
                pagePhases[.currentLocation] = .loaded(cached)
            }
        }

        for fav in favorites {
            if let cached = await repository.cachedWeather(for: fav.grid) {
                gridWeatherCache[fav.grid] = cached
                pagePhases[.saved(fav.id)] = .loaded(cached)
            }
        }
    }

    private func refreshSavedLocation(_ location: WeatherLocation, forceRefresh: Bool) async {
        let key: WeatherPageSelection = .saved(location.id)
        let previous = pagePhases[key]?.weatherResult ?? gridWeatherCache[location.grid]
        pagePhases[key] = .loading(existing: previous)

        do {
            let result = try await repository.weather(for: location, forceRefresh: forceRefresh)
            gridWeatherCache[location.grid] = result
            pagePhases[key] = .loaded(result)
            recordAppLoadDiagnostics(result)
            if result.source == .network {
                widgetReloader.notifyWeatherWidgetsNeedsReload()
            }
        } catch is CancellationError {
            if let previous {
                pagePhases[key] = .loaded(previous)
            }
        } catch let error as WeatherServiceError {
            diagnosticsStore.recordServiceError(error, actor: .app, at: clock.now)
            if let previous {
                pagePhases[key] = .loaded(previous)
            } else {
                pagePhases[key] = .weatherError(error)
            }
        } catch {
            if let previous {
                pagePhases[key] = .loaded(previous)
            } else {
                pagePhases[key] = .weatherError(.temporaryServerFailure(statusCode: nil))
            }
        }
    }

    private func refreshCurrentLocation(
        forceRefresh: Bool,
        userInitiatedPermissionPrompt: Bool
    ) async {
        syncPermissionState()
        let fallbackResult: WeatherLoadResult? = {
            if let ctx = currentLocationContext {
                return pagePhases[.currentLocation]?.weatherResult ?? gridWeatherCache[ctx.location.grid]
            }
            return nil
        }()

        // 최초/자동 갱신 시 아직 권한 미결정 상태면 팝업을 띄우지 않고 안내 상태로 둔다.
        if permissionState == .notDetermined && !userInitiatedPermissionPrompt {
            pagePhases[.currentLocation] = .idle
            return
        }

        pagePhases[.currentLocation] = .loading(existing: fallbackResult)

        do {
            let resolved = try await locationProvider.requestCurrentLocation()
            syncPermissionState()
            if let previous = currentLocationContext, resolved.administrativeName == nil,
               previous.location.grid == resolved.location.grid {
                currentLocationContext = CurrentLocationWeatherContext(
                    location: WeatherLocation(
                        id: resolved.location.id, displayName: previous.location.displayName,
                        administrativeCode: resolved.location.administrativeCode, grid: resolved.location.grid,
                        midTermRegion: resolved.location.midTermRegion
                    ),
                    isReducedAccuracy: resolved.isReducedAccuracy,
                    resolvedAt: resolved.resolvedAt, administrativeName: previous.administrativeName
                )
            } else {
                currentLocationContext = resolved
            }
            persistLocationsState()

            let weather = try await repository.weather(
                for: resolved.location,
                forceRefresh: forceRefresh
            )
            gridWeatherCache[resolved.location.grid] = weather
            pagePhases[.currentLocation] = .loaded(weather)
            recordAppLoadDiagnostics(weather)
            widgetReloader.notifyWeatherWidgetsNeedsReload()
        } catch is CancellationError {
            if let fallbackResult {
                pagePhases[.currentLocation] = .loaded(fallbackResult)
            }
        } catch let locError as CurrentLocationError {
            syncPermissionState()
            var effectiveFallback = fallbackResult
            // 새 GPS 좌표를 즉시 얻지 못했더라도 권한이 허용되어 있고 마지막 정상 위치가 있으면 해당 격자의 기상 데이터를 갱신한다.
            if permissionState == .authorized,
               let lastKnown = currentLocationContext,
               Self.canFallbackToLastKnownLocation(on: locError),
               let refreshed = try? await repository.weather(for: lastKnown.location, forceRefresh: forceRefresh) {
                gridWeatherCache[lastKnown.location.grid] = refreshed
                effectiveFallback = refreshed
                recordAppLoadDiagnostics(refreshed)
                if refreshed.source == .network {
                    widgetReloader.notifyWeatherWidgetsNeedsReload()
                }
            }
            pagePhases[.currentLocation] = .locationError(locError, fallback: effectiveFallback)
        } catch let serviceError as WeatherServiceError {
            diagnosticsStore.recordServiceError(serviceError, actor: .app, at: clock.now)
            if let fallbackResult {
                pagePhases[.currentLocation] = .loaded(fallbackResult)
            } else {
                pagePhases[.currentLocation] = .weatherError(serviceError)
            }
        } catch {
            pagePhases[.currentLocation] = .locationError(.invalidFix, fallback: fallbackResult)
        }
    }

    private func recordAppLoadDiagnostics(_ result: WeatherLoadResult) {
        switch result.source {
        case .network:
            if !result.snapshot.containsMockData {
                diagnosticsStore.recordAPISuccess(actor: .app, at: clock.now)
            }
        case .cachedFallbackAfterFailure(let error):
            diagnosticsStore.recordServiceError(error, actor: .app, at: clock.now)
        case .memoryCache, .diskCache:
            break
        }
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
        let normalized = SavedLocationsStore.normalized(SavedLocationsState(
            favorites: favorites,
            selectedPage: selectedPage,
            isCurrentLocationPageEnabled: isCurrentLocationPageEnabled,
            lastKnownCurrentLocation: currentLocationContext
        ))
        self.favorites = normalized.favorites
        self.isCurrentLocationPageEnabled = normalized.isCurrentLocationPageEnabled
        if self.selectedPage != normalized.selectedPage {
            self.selectedPage = normalized.selectedPage
        }
        persistLocationsState()
    }

    private func persistLocationsState() {
        let state = SavedLocationsState(
            favorites: favorites,
            selectedPage: selectedPage,
            isCurrentLocationPageEnabled: isCurrentLocationPageEnabled,
            lastKnownCurrentLocation: currentLocationContext
        )
        _ = try? locationsStore.save(state)
        widgetReloader.notifyWeatherWidgetsNeedsReload()
    }
}
