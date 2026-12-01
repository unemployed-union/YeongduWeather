import CoreLocation
import Foundation

/// WidgetKit이 허용하는 범위(`authorizedForWidgetUpdates`) 내에서 최신 캐시 위치를 확인하는 추상화.
/// 위젯 확장에서는 권한 팝업을 띄우거나 상시 위치 추적을 수행할 수 없으므로, 허용된 경우에만 즉시 사용 가능한 유효 좌표를 격자로 변환한다.
public protocol WidgetLocationSnapshotProviding: Sendable {
    func authorizedRecentLocation(at now: Date) -> CurrentLocationWeatherContext?
}

public struct SystemWidgetLocationSnapshotProvider: WidgetLocationSnapshotProviding {
    public let maximumFixAgeSeconds: TimeInterval

    public init(maximumFixAgeSeconds: TimeInterval = 30 * 60) {
        self.maximumFixAgeSeconds = maximumFixAgeSeconds
    }

    public func authorizedRecentLocation(at now: Date) -> CurrentLocationWeatherContext? {
        let manager = CLLocationManager()
        guard manager.isAuthorizedForWidgetUpdates else {
            return nil
        }
        guard let fix = manager.location,
              fix.horizontalAccuracy >= 0,
              fix.horizontalAccuracy <= 5_000,
              now.timeIntervalSince(fix.timestamp) <= maximumFixAgeSeconds,
              fix.coordinate.latitude.isFinite,
              fix.coordinate.longitude.isFinite,
              DomesticLocationCatalog.isLikelyWithinKoreaBounds(
                  latitude: fix.coordinate.latitude,
                  longitude: fix.coordinate.longitude
              ),
              let grid = try? KMAGridConverter.grid(
                  latitude: fix.coordinate.latitude,
                  longitude: fix.coordinate.longitude
              ) else {
            return nil
        }

        let catalogMatch = DomesticLocationCatalog.nearestCatalogMatch(for: grid)
        let displayName = catalogMatch?.displayName ?? "나의 위치"
        let midTerm = MidTermRegionCatalog.regionCode(forExactGrid: grid) ?? catalogMatch?.midTermRegion
        let location = WeatherLocation(
            id: LocationID(rawValue: "current.widget.location"),
            displayName: displayName,
            administrativeCode: catalogMatch?.administrativeCode,
            grid: grid,
            midTermRegion: midTerm
        )

        return CurrentLocationWeatherContext(
            location: location,
            isReducedAccuracy: manager.accuracyAuthorization == .reducedAccuracy,
            resolvedAt: fix.timestamp
        )
    }
}

/// 조립된 위젯 타임라인 계획 (`Timeline<WeatherWidgetEntry>` 변환 전 순수 모델)
public struct WeatherWidgetTimelinePlan: Equatable, Sendable {
    public let entries: [WeatherWidgetEntry]
    public let suggestedNextReloadAt: Date

    public init(entries: [WeatherWidgetEntry], suggestedNextReloadAt: Date) {
        self.entries = entries
        self.suggestedNextReloadAt = suggestedNextReloadAt
    }
}

/// 앱과 위젯 타임라인 테스트에서 공통 검증 가능한 위젯 타임라인 조립기.
/// - 공유 `SavedLocationsStore(.readOnly)`와 `WeatherSnapshotStore(.readWrite)`를 우선 참조한다.
/// - 캐시가 유효하면 네트워크 호출 없이 재사용하고, 만료되었거나 새로운 기상청 공식 발표 회차가 도래하면 제한 시간 내에 직접 기상청 API를 조회하여 공유 캐시를 갱신한다.
/// - 단일 스냅샷으로부터 향후 최대 6개 정시 슬롯 엔트리를 투영하여 OS 갱신 지연 시에도 시각별 예보가 자연스럽게 전환되게 한다.
public struct WeatherWidgetTimelineAssembler: Sendable {
    /// API 호출량 보호와 발표 시각 기반 갱신을 병행하는 위젯 캐시 정책 (최소 10분 유지, 최대 30분 후 재조회)
    public static let widgetConservativeCachePolicy = WeatherCachePolicy(
        minimumFreshIntervalSeconds: 10 * 60,
        maximumCacheAgeSeconds: 30 * 60,
        partialFailureRetryIntervalSeconds: 10 * 60
    )

    public let repository: WeatherRepository
    public let locationsStore: SavedLocationsStore
    public let preferencesStore: WeatherPreferencesStore
    public let diagnosticsStore: WeatherRefreshDiagnosticsStore
    public let widgetLocationProvider: any WidgetLocationSnapshotProviding
    public let clock: any WeatherClock
    public let networkTimeoutSeconds: TimeInterval
    public let projectedHourCount: Int
    private let hasAPIKey: @Sendable () -> Bool

    public init(
        repository: WeatherRepository,
        locationsStore: SavedLocationsStore,
        preferencesStore: WeatherPreferencesStore = WeatherPreferencesStore(accessMode: .readOnly),
        diagnosticsStore: WeatherRefreshDiagnosticsStore = WeatherRefreshDiagnosticsStore(appGroupIdentifier: nil),
        widgetLocationProvider: any WidgetLocationSnapshotProviding = SystemWidgetLocationSnapshotProvider(),
        clock: any WeatherClock = SystemWeatherClock(),
        networkTimeoutSeconds: TimeInterval = 10.0,
        projectedHourCount: Int = 5,
        hasAPIKey: @escaping @Sendable () -> Bool = { true }
    ) {
        self.repository = repository
        self.locationsStore = locationsStore
        self.preferencesStore = preferencesStore
        self.diagnosticsStore = diagnosticsStore
        self.widgetLocationProvider = widgetLocationProvider
        self.clock = clock
        self.networkTimeoutSeconds = networkTimeoutSeconds
        self.projectedHourCount = max(0, projectedHourCount)
        self.hasAPIKey = hasAPIKey
    }

    public static func makeDefault(
        rootDirectoryURL: URL? = nil,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier,
        clock: any WeatherClock = SystemWeatherClock()
    ) -> WeatherWidgetTimelineAssembler {
        let snapshotStore = WeatherSnapshotStore(
            rootDirectoryURL: rootDirectoryURL,
            appGroupIdentifier: appGroupIdentifier,
            accessMode: .readWrite
        )
        let locationsStore = SavedLocationsStore(
            rootDirectoryURL: rootDirectoryURL,
            appGroupIdentifier: appGroupIdentifier,
            accessMode: .readOnly
        )
        let preferencesStore = WeatherPreferencesStore(
            rootDirectoryURL: rootDirectoryURL,
            appGroupIdentifier: appGroupIdentifier,
            accessMode: .readOnly
        )
        let diagnosticsStore = WeatherRefreshDiagnosticsStore(
            rootDirectoryURL: rootDirectoryURL,
            appGroupIdentifier: appGroupIdentifier
        )

        let upstream = KMAUpstreamClient(
            credentialProvider: KMAKeychainStore(),
            transport: URLSessionKMATransport(session: URLSessionKMATransport.widgetSession)
        )
        let engine = KMAWeatherGatewayEngine(
            upstreamClient: upstream,
            clock: clock
        )
        let client = EmbeddedGatewayWeatherClient(engine: engine)

        let repository = WeatherRepository(
            client: client,
            store: snapshotStore,
            cachePolicy: widgetConservativeCachePolicy,
            clock: clock,
            allowsMockData: false
        )

        return WeatherWidgetTimelineAssembler(
            repository: repository,
            locationsStore: locationsStore,
            preferencesStore: preferencesStore,
            diagnosticsStore: diagnosticsStore,
            clock: clock,
            hasAPIKey: {
                guard let appGroupIdentifier else { return false }
                if KMAWidgetSetup.isConfigured(appGroupIdentifier: appGroupIdentifier) {
                    return true
                }
                return (try? KMAKeychainStore().serviceKey()) != nil
            }
        )
    }

    private func setupEntry(at now: Date) -> WeatherWidgetEntry {
        WeatherWidgetEntry(
            date: now,
            locationTitle: "날씨",
            isCurrentLocation: false,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.location(DomesticLocationCatalog.defaultLocation.id).url,
            contentState: .needsAPIKey
        )
    }

    /// 위젯 갤러리 미리보기 등 빠른 단일 스냅샷이 필요할 때 호출한다.
    public func buildSnapshotEntry(
        for configuration: SelectWeatherLocationIntent,
        isPreview: Bool
    ) async -> WeatherWidgetEntry {
        let now = clock.now
        guard isPreview || hasAPIKey() else { return setupEntry(at: now) }
        let resolved = resolveTargetLocation(for: configuration, at: now)

        switch resolved {
        case .needsLocationAuthorization:
            if isPreview {
                return WeatherWidgetEntry.placeholder(at: now)
            }
            return WeatherWidgetEntry(
                date: now,
                locationTitle: "나의 위치",
                isCurrentLocation: true,
                isReducedAccuracy: false,
                deepLinkURL: WeatherDeepLink.currentLocation.url,
                contentState: .needsLocationAuthorization(message: "탭하여 앱에서 위치 권한을 확인하세요.")
            )

        case .invalidLocation:
            return WeatherWidgetEntry(
                date: now,
                locationTitle: "지역 확인 필요",
                isCurrentLocation: false,
                isReducedAccuracy: false,
                deepLinkURL: WeatherDeepLink.location(DomesticLocationCatalog.defaultLocation.id).url,
                contentState: .unavailable(message: "선택한 지역을 찾을 수 없습니다.")
            )

        case .resolved(let target):
            let unit = preferencesStore.load().temperatureUnit
            if let cached = await repository.cachedWeather(for: target.location.grid) {
                return Self.projectEntry(
                    from: cached.snapshot,
                    at: now,
                    initialEvaluatedAt: now,
                    lastRefreshSucceeded: true,
                    target: target,
                    temperatureUnit: unit
                )
            }

            if isPreview {
                return WeatherWidgetEntry.placeholder(at: now)
            }

            let plan = await buildTimelinePlan(for: configuration)
            return plan.entries.first ?? setupEntry(at: now)
        }
    }

    /// 설정된 위치에 대한 타임라인 엔트리 목록과 다음 재조회 요청 시각(`.after`)을 생성한다.
    public func buildTimelinePlan(for configuration: SelectWeatherLocationIntent) async -> WeatherWidgetTimelinePlan {
        let now = clock.now
        guard hasAPIKey() else {
            return WeatherWidgetTimelinePlan(
                entries: [setupEntry(at: now)],
                suggestedNextReloadAt: now.addingTimeInterval(30 * 60)
            )
        }
        let resolved = resolveTargetLocation(for: configuration, at: now)

        switch resolved {
        case .needsLocationAuthorization:
            let entry = WeatherWidgetEntry(
                date: now,
                locationTitle: "나의 위치",
                isCurrentLocation: true,
                isReducedAccuracy: false,
                deepLinkURL: WeatherDeepLink.currentLocation.url,
                contentState: .needsLocationAuthorization(message: "앱을 열어 현재 위치를 허용하거나 위젯을 길게 눌러 지역을 지정하세요.")
            )
            return WeatherWidgetTimelinePlan(
                entries: [entry],
                suggestedNextReloadAt: now.addingTimeInterval(30 * 60)
            )

        case .invalidLocation:
            let fallbackLoc = DomesticLocationCatalog.defaultLocation
            let entry = WeatherWidgetEntry(
                date: now,
                locationTitle: "지역 재설정 필요",
                isCurrentLocation: false,
                isReducedAccuracy: false,
                deepLinkURL: WeatherDeepLink.location(fallbackLoc.id).url,
                contentState: .unavailable(message: "위젯을 길게 눌러 표시할 지역을 다시 선택해 주세요.")
            )
            return WeatherWidgetTimelinePlan(
                entries: [entry],
                suggestedNextReloadAt: now.addingTimeInterval(60 * 60)
            )

        case .resolved(let target):
            let unit = preferencesStore.load().temperatureUnit
            let loadOutcome = await loadWeatherBounded(for: target.location)

            switch loadOutcome {
            case .success(let loadResult):
                let refreshSucceeded: Bool = {
                    if case .cachedFallbackAfterFailure = loadResult.source { return false }
                    return true
                }()

                // API 호출량 및 OS 타임라인 예산을 고려하여 최소 30분~최대 60분 간격으로 다음 갱신 기회 요청
                let floorReload = now.addingTimeInterval(30 * 60)
                let ceilingReload = now.addingTimeInterval(60 * 60)
                let suggested = min(max(loadResult.nextSuggestedRefreshAt, floorReload), ceilingReload)

                diagnosticsStore.recordWidgetTimelineGenerated(at: clock.now, nextReloadAt: suggested)
                switch loadResult.source {
                case .network:
                    if !loadResult.snapshot.containsMockData {
                        diagnosticsStore.recordAPISuccess(actor: .widgetExtension, at: clock.now)
                    }
                case .cachedFallbackAfterFailure(let serviceError):
                    diagnosticsStore.recordServiceError(serviceError, actor: .widgetExtension, at: clock.now)
                case .memoryCache, .diskCache:
                    break
                }

                let entries = Self.buildProjectedEntries(
                    from: loadResult.snapshot,
                    now: now,
                    projectedHourCount: projectedHourCount,
                    lastRefreshSucceeded: refreshSucceeded,
                    target: target,
                    temperatureUnit: unit
                )

                return WeatherWidgetTimelinePlan(
                    entries: entries,
                    suggestedNextReloadAt: suggested
                )

            case .failure(let error):
                let nextRetry = now.addingTimeInterval(30 * 60)
                diagnosticsStore.recordWidgetTimelineGenerated(at: clock.now, nextReloadAt: nextRetry)
                if let serviceError = error as? WeatherServiceError {
                    diagnosticsStore.recordServiceError(serviceError, actor: .widgetExtension, at: clock.now)
                } else {
                    diagnosticsStore.recordFailure(
                        actor: .widgetExtension,
                        code: "WIDGET_FETCH_ERR",
                        reason: "위젯 날씨 조회 실패",
                        at: clock.now
                    )
                }

                if let cached = await repository.cachedWeather(for: target.location.grid) {
                    let entries = Self.buildProjectedEntries(
                        from: cached.snapshot,
                        now: now,
                        projectedHourCount: projectedHourCount,
                        lastRefreshSucceeded: false,
                        target: target,
                        temperatureUnit: unit
                    )
                    return WeatherWidgetTimelinePlan(
                        entries: entries,
                        suggestedNextReloadAt: nextRetry
                    )
                }

                let errorEntry = WeatherWidgetEntry(
                    date: now,
                    locationTitle: target.displayTitle,
                    isCurrentLocation: target.isCurrentLocation,
                    isReducedAccuracy: target.isReducedAccuracy,
                    deepLinkURL: target.deepLinkURL,
                    temperatureUnit: unit,
                    contentState: .unavailable(message: "날씨 정보를 불러올 수 없습니다.")
                )
                return WeatherWidgetTimelinePlan(
                    entries: [errorEntry],
                    suggestedNextReloadAt: nextRetry
                )
            }
        }
    }

    // MARK: - 위치 해석

    private struct ResolvedWidgetTarget {
        let location: WeatherLocation
        let displayTitle: String
        let isCurrentLocation: Bool
        let isReducedAccuracy: Bool
        let deepLinkURL: URL
    }

    private enum TargetResolution {
        case resolved(ResolvedWidgetTarget)
        case needsLocationAuthorization
        case invalidLocation
    }

    private func resolveTargetLocation(
        for configuration: SelectWeatherLocationIntent,
        at now: Date
    ) -> TargetResolution {
        let savedState = locationsStore.load()

        switch configuration.resolvedTarget {
        case .currentLocation:
            let widgetFix = widgetLocationProvider.authorizedRecentLocation(at: now)
            let appLastKnown = savedState.lastKnownCurrentLocation

            // 위젯 직접 위치와 앱 저장 마지막 위치 중 더 최신 스냅샷을 선택한다.
            let chosen: CurrentLocationWeatherContext? = {
                switch (widgetFix, appLastKnown) {
                case (let w?, let a?):
                    return w.resolvedAt >= a.resolvedAt ? w : a
                case (let w?, nil):
                    return w
                case (nil, let a?):
                    return a
                case (nil, nil):
                    return nil
                }
            }()

            guard let chosen else {
                return .needsLocationAuthorization
            }

            // 앱이 저장해 둔 더 구체적인 역지오코딩 지명이 있고 같은 격자이면 그 지명을 보존한다.
            let nameStyle = preferencesStore.load().currentLocationNameStyle
            let displayTitle: String = {
                if let appLastKnown,
                   appLastKnown.location.grid == chosen.location.grid,
                   (chosen.location.displayName == "나의 위치"
                    || (nameStyle != nil && appLastKnown.administrativeName != nil && chosen.administrativeName == nil)) {
                    return appLastKnown.displayName(for: nameStyle)
                }
                return chosen.displayName(for: nameStyle)
            }()

            return .resolved(ResolvedWidgetTarget(
                location: chosen.location,
                displayTitle: displayTitle,
                isCurrentLocation: true,
                isReducedAccuracy: chosen.isReducedAccuracy,
                deepLinkURL: WeatherDeepLink.currentLocation.url
            ))

        case .designatedLocation(let id):
            if let fav = savedState.favorites.first(where: { $0.id == id }) {
                return .resolved(ResolvedWidgetTarget(
                    location: fav,
                    displayTitle: fav.displayName,
                    isCurrentLocation: false,
                    isReducedAccuracy: false,
                    deepLinkURL: WeatherDeepLink.location(fav.id).url
                ))
            }
            if let catalogLoc = DomesticLocationCatalog.location(for: id) {
                return .resolved(ResolvedWidgetTarget(
                    location: catalogLoc,
                    displayTitle: catalogLoc.displayName,
                    isCurrentLocation: false,
                    isReducedAccuracy: false,
                    deepLinkURL: WeatherDeepLink.location(catalogLoc.id).url
                ))
            }
            return .invalidLocation
        }
    }

    // MARK: - 제한 시간 내 네트워크/캐시 조회

    private func loadWeatherBounded(for location: WeatherLocation) async -> Result<WeatherLoadResult, Error> {
        let repo = repository
        let timeoutNanos = UInt64(max(1.0, networkTimeoutSeconds) * 1_000_000_000)

        return await withTaskGroup(of: Result<WeatherLoadResult, Error>.self) { group in
            group.addTask {
                do {
                    let loaded = try await repo.weather(for: location, forceRefresh: false)
                    return .success(loaded)
                } catch {
                    return .failure(error)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNanos)
                return .failure(WeatherServiceError.timeout)
            }

            let first = await group.next() ?? .failure(WeatherServiceError.timeout)
            group.cancelAll()
            return first
        }
    }

    // MARK: - 시간별 다중 엔트리 투영

    private static func buildProjectedEntries(
        from snapshot: WeatherSnapshot,
        now: Date,
        projectedHourCount: Int,
        lastRefreshSucceeded: Bool,
        target: ResolvedWidgetTarget,
        temperatureUnit: TemperatureUnit
    ) -> [WeatherWidgetEntry] {
        var entryDates: [Date] = [now]

        if projectedHourCount > 0 {
            let comps = KMACalendar.components(for: now)
            if let y = comps.year, let m = comps.month, let d = comps.day, let h = comps.hour,
               let currentHourFloor = KMACalendar.makeDateKST(year: y, month: m, day: d, hour: h, minute: 0) {
                for step in 1...projectedHourCount {
                    let futureHour = KMACalendar.addingHoursKST(step, to: currentHourFloor)
                    // 최소 5분 이상 남은 정시이며 해당 시각 이후 예보 슬롯이 존재할 때만 투영 엔트리를 추가한다.
                    if futureHour.timeIntervalSince(now) >= 5 * 60,
                       snapshot.hourly.contains(where: { $0.validAt >= futureHour }) {
                        entryDates.append(futureHour)
                    }
                }
            }
        }

        return entryDates.map { entryDate in
            projectEntry(
                from: snapshot,
                at: entryDate,
                initialEvaluatedAt: now,
                lastRefreshSucceeded: lastRefreshSucceeded,
                target: target,
                temperatureUnit: temperatureUnit
            )
        }
    }

    private static func projectEntry(
        from snapshot: WeatherSnapshot,
        at entryDate: Date,
        initialEvaluatedAt: Date,
        lastRefreshSucceeded: Bool,
        target: ResolvedWidgetTarget,
        temperatureUnit: TemperatureUnit
    ) -> WeatherWidgetEntry {
        let freshness = WeatherFreshnessPolicy.evaluate(
            snapshot: snapshot,
            at: entryDate,
            lastRefreshSucceeded: lastRefreshSucceeded
        )

        let isFutureProjectedSlot = entryDate.timeIntervalSince(initialEvaluatedAt) >= 15 * 60
        let matchingHourly = freshness.upcomingHourlyForecasts.first

        // 현재 시각 엔트리이고 관측 후 6시간 이내이면 실황 기온을 사용하며,
        // 미래 투영 시각이거나 실황이 6시간을 초과해 숨겨진 경우 해당 시각의 유효 예보 기온을 표시(출처 플래그 설정)한다.
        let resolvedTemperature: Double?
        let isForecastTemp: Bool
        let resolvedCondition: WeatherCondition?

        if !isFutureProjectedSlot, let visibleCurrent = freshness.visibleCurrentConditions,
           let obsTemp = visibleCurrent.temperatureCelsius {
            resolvedTemperature = obsTemp
            isForecastTemp = false
            resolvedCondition = visibleCurrent.condition
        } else if let slot = matchingHourly {
            resolvedTemperature = slot.temperatureCelsius
            isForecastTemp = true
            resolvedCondition = slot.condition
        } else {
            resolvedTemperature = nil
            isForecastTemp = false
            resolvedCondition = freshness.visibleCurrentConditions?.condition
        }

        let entryDayStart = KMACalendar.startOfDayKST(for: entryDate)
        let activeDay = snapshot.daily.first(where: { $0.startOfDayKST == entryDayStart })
            ?? freshness.upcomingDailyForecasts.first

        let precipHeadline = makePrecipitationHeadline(
            visibleCurrent: isFutureProjectedSlot ? nil : freshness.visibleCurrentConditions
        )

        let isStale: Bool = {
            if freshness.showsSavedDataIndicator { return true }
            switch freshness.currentFreshness {
            case .stale, .expiredHidden:
                return !isFutureProjectedSlot
            case .fresh, .missing:
                return false
            }
        }()

        let futureDays = freshness.upcomingDailyForecasts.lazy.filter {
            $0.startOfDayKST > entryDayStart
        }

        let projected = ProjectedWidgetWeather(
            temperatureCelsius: resolvedTemperature,
            isForecastDerivedTemperature: isForecastTemp,
            condition: resolvedCondition,
            highTemperatureCelsius: activeDay?.maxTemperature?.valueCelsius,
            lowTemperatureCelsius: activeDay?.minTemperature?.valueCelsius,
            precipitationHeadline: precipHeadline,
            hourlySlots: Array(freshness.upcomingHourlyForecasts.prefix(6)),
            dailyForecasts: Array(futureDays.prefix(5)),
            isStaleOrSavedData: isStale,
            isMockData: snapshot.containsMockData,
            dataTimestamp: isForecastTemp ? matchingHourly?.validAt : freshness.visibleCurrentConditions?.observedAt,
            currentConditions: isFutureProjectedSlot ? nil : freshness.visibleCurrentConditions,
            todayForecast: activeDay?.startOfDayKST == entryDayStart ? activeDay : nil
        )

        return WeatherWidgetEntry(
            date: entryDate,
            locationTitle: target.displayTitle,
            isCurrentLocation: target.isCurrentLocation,
            isReducedAccuracy: target.isReducedAccuracy,
            deepLinkURL: target.deepLinkURL,
            temperatureUnit: temperatureUnit,
            contentState: .loaded(projected)
        )
    }

    private static func makePrecipitationHeadline(
        visibleCurrent: CurrentConditions?
    ) -> String? {
        if let current = visibleCurrent {
            switch current.hourlyPrecipitation {
            case .none, .unavailable:
                break
            default:
                return "강수 \(WeatherPresentationFormatter.precipitationText(current.hourlyPrecipitation))"
            }
        }

        return nil
    }
}
