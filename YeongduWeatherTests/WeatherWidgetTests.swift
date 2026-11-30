import Foundation
import Testing

@Suite("WidgetKit 타임라인·App Intents·공유 캐시·딥 링크 테스트")
struct WeatherWidgetTests {
    private func makeTempDirectory() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("YeongduWeatherWidgetTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("키 미등록 위젯은 위치 권한 확인보다 먼저 앱 설정을 안내한다")
    func productionWidgetRequiresSetup() async {
        let assembler = WeatherWidgetTimelineAssembler.makeDefault(appGroupIdentifier: nil)
        let intent = SelectWeatherLocationIntent()
        let plan = await assembler.buildTimelinePlan(for: intent)
        #expect(plan.entries.first?.contentState == .needsAPIKey)
        let snapshot = await assembler.buildSnapshotEntry(for: intent, isPreview: false)
        #expect(snapshot.contentState == .needsAPIKey)
        #expect(snapshot.forLockScreen(.wind, windSpeedUnit: .knots).contentState == .needsAPIKey)
        #expect(snapshot.forLockScreen(.wind, windSpeedUnit: .knots).deepLinkURL == snapshot.deepLinkURL)
        let preview = await assembler.buildSnapshotEntry(for: intent, isPreview: true)
        #expect(preview.projectedWeather?.isMockData == true)
    }

    @Test("딥 링크 URL 생성·파싱 및 잘못된 스킴·빈 ID 거부 검증")
    func deepLinkRoundTripAndValidation() {
        let currentURL = WeatherDeepLink.currentLocation.url
        #expect(WeatherDeepLink(url: currentURL) == .currentLocation)

        let busanURL = WeatherDeepLink.location("kr.busan.haeundae").url
        #expect(WeatherDeepLink(url: busanURL) == .location("kr.busan.haeundae"))

        let wrongScheme = URL(string: "https://weather?target=current")!
        #expect(WeatherDeepLink(url: wrongScheme) == nil)

        let missingID = URL(string: "yeongduweather://weather?target=location&id=")!
        #expect(WeatherDeepLink(url: missingID) == nil)
    }

    @Test("App Intents 위치 쿼리: 기본값 '나의 위치' 및 국내 지역 문자열 검색 동작 검증")
    func widgetLocationEntityQuerySearch() async throws {
        let query = WidgetLocationEntityQuery()
        let defaultOption = await query.defaultResult()
        #expect(defaultOption?.id == WidgetLocationOptionEntity.currentLocationID)

        let matched = try await query.entities(matching: "해운대")
        #expect(matched.contains(where: { $0.id == "kr.busan.haeundae" }))

        let currentMatched = try await query.entities(matching: "나의 위치")
        #expect(currentMatched.first?.id == WidgetLocationOptionEntity.currentLocationID)
    }

    @Test("공유 App Group 캐시 적중 시 네트워크 호출 없이 6개 정시 슬롯을 투영하고 30~60분 후 갱신을 예약한다")
    func sharedCacheHitZeroNetworkCallsAndHourlyProjection() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 9, minute: 20))
        let busan = try #require(MidTermRegionCatalog.location(for: "kr.busan"))
        let sampleSnapshot = try await makeMockSnapshot(for: busan, at: now)

        // 앱이 App Group에 스냅샷과 즐겨찾기 목록을 먼저 저장한 상황 재현
        let appSnapshotStore = WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite)
        try appSnapshotStore.save(StoredWeatherEnvelope(savedAt: now, etag: "\"app-etag\"", snapshot: sampleSnapshot))

        let appLocationsStore = SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite)
        try appLocationsStore.save(SavedLocationsState(
            favorites: [busan],
            selectedPage: .saved(busan.id)
        ))

        // 위젯은 읽기 전용 스토어와 네트워크 카운터 클라이언트로 타임라인 조립
        let countingClient = CountingWidgetGatewayClient(result: .failure(.networkUnavailable))
        let widgetRepo = WeatherRepository(
            client: countingClient,
            store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            cachePolicy: WeatherWidgetTimelineAssembler.widgetConservativeCachePolicy,
            clock: FixedWeatherClock(now: now)
        )
        let assembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            widgetLocationProvider: StubWidgetLocationProvider(context: nil),
            clock: FixedWeatherClock(now: now),
            projectedHourCount: 5
        )

        let intent = SelectWeatherLocationIntent(location: WidgetLocationOptionEntity(weatherLocation: busan, isFavorite: true))
        let plan = await assembler.buildTimelinePlan(for: intent)

        // 공유 캐시가 신선하므로 위젯 자체 네트워크 호출은 0회여야 한다
        #expect(await countingClient.callCount == 0)
        // 현재 시각 + 향후 5개 정시(10시~14시) 총 6개 타임라인 엔트리 생성
        #expect(plan.entries.count == 6)
        #expect(plan.entries.first?.locationTitle == busan.displayName)
        #expect(plan.entries.first?.deepLinkURL == WeatherDeepLink.location(busan.id).url)
        #expect(plan.entries.first?.projectedWeather?.isForecastDerivedTemperature == false)
        let today = KMACalendar.startOfDayKST(for: now)
        let entry = try #require(plan.entries.first)
        let rain = entry.forLockScreen(.probability, windSpeedUnit: .metersPerSecond)
        let wind = entry.forLockScreen(.wind, windSpeedUnit: .knots)
        #expect(rain.lockScreenMetric == .probability)
        #expect(wind.lockScreenMetric == .wind)
        #expect(wind.windSpeedUnit == .knots)
        #expect(WeatherDeepLink(url: wind.deepLinkURL) == .location(busan.id))
        #expect(wind.deepLinkURL.absoluteString.contains("metric=wind"))
        #expect(WeatherDeepLink(url: rain.deepLinkURL) == .location(busan.id))
        #expect(entry.lockScreenMetric == nil)
        #expect(entry.projectedWeather?.todayForecast?.startOfDayKST == today)
        #expect(entry.projectedWeather?.currentConditions != nil)
        let expectedDays = (1...5).map { KMACalendar.addingDaysKST($0, to: today) }
        #expect(plan.entries.first?.projectedWeather?.dailyForecasts.map(\.startOfDayKST) == expectedDays)
        // 미래 정시 슬롯 엔트리는 해당 정시의 예보 기온으로 전환된다
        #expect(plan.entries.last?.projectedWeather?.isForecastDerivedTemperature == true)
        #expect(plan.entries.last?.projectedWeather?.currentConditions == nil)

        let reloadLeadSeconds = plan.suggestedNextReloadAt.timeIntervalSince(now)
        #expect(reloadLeadSeconds >= 30 * 60 && reloadLeadSeconds <= 60 * 60)
    }

    @Test("캐시 만료 후 오프라인 실패 시 마지막 정상 데이터를 유지하고 실황 6시간 초과 시 예보 기온으로 안전 전환한다")
    func offlineFallbackAndExpiredNowcastTransition() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let tSaved = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 8, minute: 15))
        let seoul = DomesticLocationCatalog.defaultLocation
        let savedSnapshot = try await makeMockSnapshot(for: seoul, at: tSaved)

        let appStore = WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite)
        try appStore.save(StoredWeatherEnvelope(savedAt: tSaved, etag: "\"e1\"", snapshot: savedSnapshot))

        // 7시간 경과(15:15 KST): 실황(08:00 관측)은 6시간을 초과했으나 향후 시간별 예보 슬롯은 아직 유효함
        let tLater = tSaved.addingTimeInterval(7 * 3600)
        let offlineClient = CountingWidgetGatewayClient(result: .failure(.networkUnavailable))
        let widgetRepo = WeatherRepository(
            client: offlineClient,
            store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            cachePolicy: WeatherWidgetTimelineAssembler.widgetConservativeCachePolicy,
            clock: FixedWeatherClock(now: tLater)
        )
        let assembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            widgetLocationProvider: StubWidgetLocationProvider(context: nil),
            clock: FixedWeatherClock(now: tLater)
        )

        let intent = SelectWeatherLocationIntent(location: WidgetLocationOptionEntity(weatherLocation: seoul))
        let plan = await assembler.buildTimelinePlan(for: intent)

        #expect(await offlineClient.callCount == 1)
        let firstWeather = try #require(plan.entries.first?.projectedWeather)
        // 6시간 지난 실황 기온을 그대로 노출하지 않고 현재 시각의 유효 예보 기온으로 대체하며 저장됨 표시를 켠다
        #expect(firstWeather.isForecastDerivedTemperature == true)
        #expect(firstWeather.isStaleOrSavedData == true)
        #expect(firstWeather.temperatureCelsius != nil)
    }

    @Test("나의 위치 위젯: 권한 미확인 시 안내 상태를 반환하고, 위젯 위치 허용 시 최신 위치를 사용한다")
    func currentLocationWidgetAuthorizationAndResolution() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 10, minute: 20))
        let jeju = try #require(MidTermRegionCatalog.location(for: "kr.jeju"))
        let jejuSnapshot = try await makeMockSnapshot(for: jeju, at: now)

        let client = CountingWidgetGatewayClient(
            result: .success(.updated(WeatherGatewayResponse(snapshot: jejuSnapshot, etag: "\"jeju\"")))
        )
        let widgetRepo = WeatherRepository(
            client: client,
            store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            cachePolicy: WeatherWidgetTimelineAssembler.widgetConservativeCachePolicy,
            clock: FixedWeatherClock(now: now)
        )

        // 1. 권한 미허용 + 앱 저장 위치 없음 -> needsLocationAuthorization
        let unauthAssembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            widgetLocationProvider: StubWidgetLocationProvider(context: nil),
            clock: FixedWeatherClock(now: now)
        )
        let unauthPlan = await unauthAssembler.buildTimelinePlan(for: SelectWeatherLocationIntent())
        if case .needsLocationAuthorization = unauthPlan.entries.first?.contentState {} else {
            Issue.record("Expected needsLocationAuthorization when no location is available")
        }
        #expect(unauthPlan.entries.first?.deepLinkURL == WeatherDeepLink.currentLocation.url)

        // 2. 위젯 위치 권한 허용 시 제주 격자 조회 성공
        let authAssembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            widgetLocationProvider: StubWidgetLocationProvider(
                context: CurrentLocationWeatherContext(location: jeju, isReducedAccuracy: false, resolvedAt: now)
            ),
            clock: FixedWeatherClock(now: now)
        )
        let authPlan = await authAssembler.buildTimelinePlan(for: SelectWeatherLocationIntent())
        #expect(authPlan.entries.first?.isCurrentLocation == true)
        #expect(authPlan.entries.first?.locationTitle == jeju.displayName)
        #expect(authPlan.entries.first?.projectedWeather != nil)

        let administrativeName = try #require(CurrentLocationAdministrativeName(
            administrativeArea: "제주특별자치도", locality: "제주시", subLocality: "아라동"
        ))
        _ = try SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil).save(.init(
            favorites: [jeju], selectedPage: .currentLocation, isCurrentLocationPageEnabled: true,
            lastKnownCurrentLocation: .init(location: jeju, isReducedAccuracy: false,
                resolvedAt: now, administrativeName: administrativeName)
        ))
        let preferences = WeatherPreferencesStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil)
        _ = try preferences.save(WeatherPreferences(currentLocationNameStyle: .neighborhood))
        let namedAssembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            preferencesStore: WeatherPreferencesStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            widgetLocationProvider: StubWidgetLocationProvider(context: .init(location: jeju, isReducedAccuracy: false, resolvedAt: now)),
            clock: FixedWeatherClock(now: now)
        )
        let namedPlan = await namedAssembler.buildTimelinePlan(for: SelectWeatherLocationIntent())
        #expect(namedPlan.entries.first?.locationTitle == "아라동")
    }

    @Test("앱에서 날씨 갱신·즐겨찾기 변경 시 위젯 리로드가 요청되고 위젯 딥 링크는 카탈로그 대조 후 이동한다")
    @MainActor
    func appTriggersWidgetReloadAndValidatesDeepLinks() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 11, minute: 0))
        let clock = FixedWeatherClock(now: now)
        let repo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: clock
        )
        let store = SavedLocationsStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readWrite)
        let reloadSpy = SpyWidgetReloadNotifier()
        let locStub = StubAppCurrentLocationProvider()

        let vm = WeatherAppViewModel(
            repository: repo,
            locationsStore: store,
            locationProvider: locStub,
            widgetReloader: reloadSpy,
            clock: clock
        )

        await vm.performInitialLoadIfNeeded()
        #expect(reloadSpy.reloadCount >= 1)

        let countBeforeDeepLink = reloadSpy.reloadCount
        // 카탈로그에 등록된 유효 지역(강릉) 딥 링크 -> 해당 지역 페이지로 이동
        await vm.handleDeepLink(WeatherDeepLink.location("kr.gangwon.gangneung").url)
        #expect(vm.selectedPage == .saved("kr.gangwon.gangneung"))
        #expect(reloadSpy.reloadCount > countBeforeDeepLink)

        await vm.handleDeepLink(URL(string: "yeongduweather://weather?target=location&id=kr.gangwon.gangneung&metric=wind")!)
        #expect(vm.dashboardDetailRequest?.initialTopic == .wind)
        #expect(vm.dashboardDetailRequest?.initialDay == KMACalendar.startOfDayKST(for: now))

        await vm.handleDeepLink(URL(string: "yeongduweather://weather?target=location&id=kr.gangwon.gangneung&metric=unsupported")!)
        #expect(vm.dashboardDetailRequest == nil)

        // 카탈로그에 없는 임의 조작 ID 딥 링크 -> 무시하고 기존 선택 유지
        await vm.handleDeepLink(URL(string: "yeongduweather://weather?target=location&id=invalid.forged.999")!)
        #expect(vm.selectedPage == .saved("kr.gangwon.gangneung"))
        #expect(vm.favorites.contains(where: { $0.id == "invalid.forged.999" }) == false)
    }

    private func makeMockSnapshot(for location: WeatherLocation, at now: Date) async throws -> WeatherSnapshot {
        let upstream = KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(),
            transport: KMAMockUpstreamTransport()
        )
        let engine = KMAWeatherGatewayEngine(
            upstreamClient: upstream,
            clock: FixedWeatherClock(now: now)
        )
        return await engine.fetchNormalizedWeather(
            grid: location.grid,
            midTermRegion: location.midTermRegion
        ).snapshot
    }

    @Test("잠금 화면 현재 날씨 직사각형 위젯용 포맷·음수 두 자릿수·결측·딥 링크 회귀 검증")
    func rectangularCurrentWeatherFormattingAndDeepLinkRegression() throws {
        let dayDate = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 13, minute: 30))
        let base = WeatherWidgetEntry.placeholder(at: dayDate)

        // 잠금 화면 선택형 위젯에서 현재 날씨(.conditions) 선택 시 기존 지역 딥 링크를 그대로 유지한다.
        let conditionsEntry = base.forLockScreen(.conditions, windSpeedUnit: .metersPerSecond)
        #expect(conditionsEntry.lockScreenMetric == .conditions)
        #expect(conditionsEntry.deepLinkURL == base.deepLinkURL)
        #expect(WeatherDeepLink(url: conditionsEntry.deepLinkURL) == .location("kr.seoul"))

        // 영하 두 자릿수 기온 및 '비 또는 눈' 상태 문자열 검증
        let sleetCondition = WeatherCondition(sky: .overcast, precipitation: .rainSnow)
        #expect(WeatherPresentationFormatter.degreeText(-12.2, unit: .celsius) == "-12°")
        #expect(WeatherPresentationFormatter.conditionText(for: sleetCondition) == "비 또는 눈")
        let negativeHighLow = "최고:\(WeatherPresentationFormatter.degreeText(-10.0, unit: .celsius)) 최저:\(WeatherPresentationFormatter.degreeText(-18.0, unit: .celsius))"
        #expect(negativeHighLow == "최고:-10° 최저:-18°")

        // 긴 한국어 기상 상태 및 일부 기상 데이터(최저기온) 결측 시 임의 값 생성 없이 '--' 표시 검증
        let stormCondition = WeatherCondition(
            sky: .partlyCloudy,
            precipitation: .rain,
            lightning: .strikes(kiloamperesPerSquareKm: 1.5)
        )
        #expect(WeatherPresentationFormatter.conditionText(for: stormCondition) == "구름많고 비 · 낙뢰")
        let partialHighLow = "최고:\(WeatherPresentationFormatter.degreeText(17.0, unit: .celsius)) 최저:\(WeatherPresentationFormatter.degreeText(nil, unit: .celsius))"
        #expect(partialHighLow == "최고:17° 최저:--")
    }
}

private struct StubWidgetLocationProvider: WidgetLocationSnapshotProviding {
    let context: CurrentLocationWeatherContext?
    func authorizedRecentLocation(at now: Date) -> CurrentLocationWeatherContext? {
        context
    }
}

private actor CountingWidgetGatewayClient: WeatherGatewayFetching {
    let result: Result<WeatherFetchOutcome, WeatherServiceError>
    private(set) var callCount: Int = 0

    init(result: Result<WeatherFetchOutcome, WeatherServiceError>) {
        self.result = result
    }

    func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?
    ) async throws -> WeatherFetchOutcome {
        callCount += 1
        return try result.get()
    }
}

@MainActor
private final class SpyWidgetReloadNotifier: WidgetReloadNotifying {
    private(set) var reloadCount: Int = 0
    func notifyWeatherWidgetsNeedsReload() {
        reloadCount += 1
    }
}

@MainActor
private final class StubAppCurrentLocationProvider: CurrentLocationProviding {
    var permissionState: LocationPermissionState = .notDetermined
    var isReducedAccuracy: Bool = false
    func refreshPermissionState() {}
    func requestCurrentLocation() async throws -> CurrentLocationWeatherContext {
        throw CurrentLocationError.permissionDenied
    }
}
