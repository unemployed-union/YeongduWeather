import BackgroundTasks
import Foundation
import Security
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
        #expect(plan.entries.first?.locationTitle == "부산")
        #expect(plan.entries.first?.deepLinkURL == WeatherDeepLink.location(busan.id).url)
        #expect(plan.entries.first?.projectedWeather?.isForecastDerivedTemperature == false)
        let today = KMACalendar.startOfDayKST(for: now)
        let entry = try #require(plan.entries.first)
        let rain = entry.forLockScreen(.probability, windSpeedUnit: .metersPerSecond)
        let wind = entry.forLockScreen(.wind, windSpeedUnit: .knots)
        #expect(rain.lockScreenMetric == .probability)
        #expect(wind.lockScreenMetric == .wind)
        #expect(wind.locationTitle == "부산")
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

    @Test("백그라운드 작업 예약: 앱 번들 Info.plist 일치, 기존 대기 요청 보존(earliestBeginDate 지연 방지) 및 notPermitted 오류 진단 기록")
    func backgroundSchedulePreservesPendingAndRecordsNotPermittedError() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let testBundleURL = Bundle(for: MutableTestClock.self).bundleURL
        let builtAppInfoPlistURL = testBundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("YeongduWeather.app/Info.plist")
        let appInfo = try #require(NSDictionary(contentsOf: builtAppInfoPlistURL) as? [String: Any])
        let bgModes = appInfo["UIBackgroundModes"] as? [String] ?? []
        #expect(bgModes.contains("fetch"))
        let permittedIDs = appInfo["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
        #expect(permittedIDs.contains(WeatherBackgroundRefreshManager.taskIdentifier))

        let diagnostics = WeatherRefreshDiagnosticsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil)
        let t0 = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 1, hour: 9, minute: 0))
        let scheduler = SpyBackgroundTaskScheduler()

        // 1. 최초 백그라운드 전환: t0 + 45분으로 예약 제출
        let firstOK = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
            after: t0,
            preserveExistingRequest: true,
            scheduler: scheduler,
            diagnosticsStore: diagnostics
        )
        #expect(firstOK == true)
        #expect(scheduler.submitCount == 1)
        let expectedEarliest = t0.addingTimeInterval(45 * 60)
        #expect(diagnostics.load().lastBackgroundScheduleSucceeded == true)
        #expect(diagnostics.load().nextRequestedBackgroundRefreshAt == expectedEarliest)

        // 2. 15분 뒤 다시 백그라운드 전환: 이미 대기 중인 요청이 있으므로 재제출하지 않고 기존 earliestBeginDate 유지
        let t1 = t0.addingTimeInterval(15 * 60)
        let secondOK = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
            after: t1,
            preserveExistingRequest: true,
            scheduler: scheduler,
            diagnosticsStore: diagnostics
        )
        #expect(secondOK == true)
        #expect(scheduler.submitCount == 1)
        #expect(diagnostics.load().nextRequestedBackgroundRefreshAt == expectedEarliest)

        // 3. 백그라운드 작업 실행 직후 다음 주기 예약(preserveExistingRequest: false): 새 시각으로 갱신 제출
        let thirdOK = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
            after: t1,
            preserveExistingRequest: false,
            scheduler: scheduler,
            diagnosticsStore: diagnostics
        )
        #expect(thirdOK == true)
        #expect(scheduler.submitCount == 2)
        #expect(diagnostics.load().nextRequestedBackgroundRefreshAt == t1.addingTimeInterval(45 * 60))

        // 4. BGTaskScheduler.Error.notPermitted 발생 시 크래시 없이 실패 코드 기록
        let notPermittedError = NSError(
            domain: BGTaskScheduler.errorDomain,
            code: BGTaskScheduler.Error.Code.notPermitted.rawValue
        )
        scheduler.setForcedError(notPermittedError)
        let failed = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
            after: t1,
            preserveExistingRequest: false,
            scheduler: scheduler,
            diagnosticsStore: diagnostics
        )
        #expect(failed == false)
        let recorded = diagnostics.load()
        #expect(recorded.lastBackgroundScheduleSucceeded == false)
        #expect(recorded.lastBackgroundScheduleErrorCode == "BGTask_notPermitted")
        #expect(recorded.lastFailure?.code == "BGTask_notPermitted")
    }

    @Test("중기 권한이 없거나 기온 제공 지점이 없는 경우 지원되는 일별 예보만 반환한다")
    func optionalMidTermRequestsKeepShortTermWeather() async throws {
        let now = try #require(KMACalendar.parseKST(dateString: "20261201", timeString: "2020"))
        let calculator = KMABaseTimeCalculator()
        let locations = [("정읍시", true, true), ("옹진군", false, false)]
        for (query, denyMidTerm, expectsTemperatureRequest) in locations {
            let location = try #require(DomesticLocationCatalog.search(query: query).first)
            let transport = CountingLiveSimulatingKMATransport(deniesMidTerm: denyMidTerm)
            let engine = KMAWeatherGatewayEngine(
                upstreamClient: KMAUpstreamClient(credentialProvider: MockKMACredentialProvider(), transport: transport),
                baseTimeCalculator: calculator, clock: FixedWeatherClock(now: now)
            )
            let response = await engine.fetchNormalizedWeather(grid: location.grid, midTermRegion: location.midTermRegion)
            #expect(response.snapshot.current != nil)
            #expect(response.snapshot.daily.first?.minTemperature?.source == .shortTermDailyExtrema)
            #expect(response.snapshot.daily.first?.maxTemperature?.source == .shortTermDailyExtrema)
            #expect(await transport.operations.contains("getMidTa") == expectsTemperatureRequest)
            let midDays = response.snapshot.daily.filter { day in
                day.provenances.contains { $0.product == .midTermLandForecast }
            }
            #expect(midDays.isEmpty == denyMidTerm)
            #expect(midDays.last?.minTemperature == nil)
            #expect(midDays.last?.maxTemperature == nil)
        }
    }

    @Test("위젯 독립 KMA 갱신·공유 캐시 반영·초단기실황 선택적 재호출·프로세스 간 캐시 동기화 및 진단 분리 검증")
    func widgetIndependentRefreshSelectiveFetchAndCrossProcessSync() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let seoul = DomesticLocationCatalog.defaultLocation
        let t0 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 9, minute: 50))
        let transport = CountingLiveSimulatingKMATransport()
        let diagnostics = WeatherRefreshDiagnosticsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil)
        let locationsStore = SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite)
        try locationsStore.save(SavedLocationsState(favorites: [seoul], selectedPage: .saved(seoul.id)))

        // 1. 09:50 KST 첫 조회에서는 기본 상품들에 더해 누락된 당일 최저기온을 02시 단기예보에서 조회한다.
        let appClock = MutableTestClock(now: t0)
        let appEngine = KMAWeatherGatewayEngine(
            upstreamClient: KMAUpstreamClient(credentialProvider: MockKMACredentialProvider(), transport: transport),
            clock: appClock
        )
        let appRepo = WeatherRepository(
            client: EmbeddedGatewayWeatherClient(engine: appEngine),
            store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite),
            clock: appClock,
            allowsMockData: false
        )
        let initialAppLoad = try await appRepo.weather(for: seoul, forceRefresh: false)
        #expect(initialAppLoad.source == .network)
        #expect(await transport.operations.count == 7)
        #expect(await transport.shortTermBaseTimes.sorted() == ["0200", "0800"])
        #expect(initialAppLoad.snapshot.daily.first?.minTemperature?.provenance.issuedAt == KMACalendar.parseKST(dateString: "20261127", timeString: "0200"))
        diagnostics.recordAPISuccess(actor: .app, at: t0)

        // 2. 10:20 KST(30분 경과, 10:00 초단기실황만 새로 발표되고 초단기예보 09:30·단기 08:00·전날 중기 18:00은 그대로인 시점):
        // 콜드 실행된 Widget Extension이 독립적으로 KMA를 조회하되, 중기·단기·초단기예보 중복 호출 없이 getUltraSrtNcst 1건만 호출해 공유 캐시를 갱신한다.
        await transport.reset()
        let t1 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 10, minute: 20))
        let widgetClock = FixedWeatherClock(now: t1)
        let widgetEngine = KMAWeatherGatewayEngine(
            upstreamClient: KMAUpstreamClient(credentialProvider: MockKMACredentialProvider(), transport: transport),
            clock: widgetClock
        )
        let widgetRepo = WeatherRepository(
            client: EmbeddedGatewayWeatherClient(engine: widgetEngine),
            store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite),
            cachePolicy: WeatherWidgetTimelineAssembler.widgetConservativeCachePolicy,
            clock: widgetClock,
            allowsMockData: false
        )
        let widgetAssembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            diagnosticsStore: diagnostics,
            widgetLocationProvider: StubWidgetLocationProvider(context: nil),
            clock: widgetClock
        )

        let intent = SelectWeatherLocationIntent(location: WidgetLocationOptionEntity(weatherLocation: seoul, isFavorite: true))
        let widgetPlan = await widgetAssembler.buildTimelinePlan(for: intent)
        #expect(await transport.operations == ["getUltraSrtNcst"])
        #expect(widgetPlan.entries.first?.projectedWeather?.dataTimestamp == KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 10, minute: 0))
        #expect(widgetPlan.entries.first?.projectedWeather?.condition?.sky != nil)
        #expect(widgetPlan.entries.first?.projectedWeather?.dailyForecasts.count == 5)
        #expect(diagnostics.load().lastAPISuccessActor == .widgetExtension)
        #expect(diagnostics.load().lastWidgetAPISuccessAt == t1)
        #expect(diagnostics.load().lastWidgetTimelineGeneratedAt == t1)

        // 3. 2분 뒤(10:22 KST) 또 다른 위젯이 타임라인을 생성할 때:
        // 신선한 캐시를 재사용하므로 API 호출은 0회이며, 단순 Timeline 생성 시각만 갱신되고 lastAPISuccessAt은 덮어쓰지 않는다.
        await transport.reset()
        let t2 = t1.addingTimeInterval(2 * 60)
        let secondWidgetAssembler = WeatherWidgetTimelineAssembler(
            repository: WeatherRepository(
                client: EmbeddedGatewayWeatherClient(engine: KMAWeatherGatewayEngine(
                    upstreamClient: KMAUpstreamClient(credentialProvider: MockKMACredentialProvider(), transport: transport),
                    clock: FixedWeatherClock(now: t2)
                )),
                store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite),
                cachePolicy: WeatherWidgetTimelineAssembler.widgetConservativeCachePolicy,
                clock: FixedWeatherClock(now: t2),
                allowsMockData: false
            ),
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            diagnosticsStore: diagnostics,
            widgetLocationProvider: StubWidgetLocationProvider(context: nil),
            clock: FixedWeatherClock(now: t2)
        )
        _ = await secondWidgetAssembler.buildTimelinePlan(for: intent)
        #expect(await transport.operations.isEmpty)
        #expect(diagnostics.load().lastWidgetTimelineGeneratedAt == t2)
        #expect(diagnostics.load().lastAPISuccessAt == t1)

        // 4. 메모리에 이전(09:50) 캐시를 들고 있던 메인 앱(appRepo)이 10:23 KST에 깨어났을 때:
        // 위젯이 갱신한 최신 디스크 스냅샷(10:20 저장본)을 감지해 중복 네트워크 호출 없이 즉시 최신 데이터를 반환한다.
        appClock.now = t1.addingTimeInterval(3 * 60)
        let resumedAppLoad = try await appRepo.weather(for: seoul, forceRefresh: false)
        #expect(await transport.operations.isEmpty)
        #expect(resumedAppLoad.source == .diskCache)
        #expect(resumedAppLoad.snapshot.current?.observedAt == KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 10, minute: 0))

        // 5. 이후 백그라운드 작업이 실행되어도 이전 위젯 API 성공 기록(lastWidgetAPISuccessAt)은 보존된다.
        appClock.now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 11, minute: 15))
        let bgRefreshed = await WeatherBackgroundRefreshManager.performRefresh(
            repository: appRepo,
            locationsStore: locationsStore,
            diagnosticsStore: diagnostics,
            clock: appClock
        )
        #expect(bgRefreshed == true)
        let finalDiag = diagnostics.load()
        #expect(finalDiag.lastAPISuccessActor == .backgroundTask)
        #expect(finalDiag.lastBackgroundTaskAPISuccessAt == appClock.now)
        #expect(finalDiag.lastWidgetAPISuccessAt == t1)
    }

    @Test("기기 잠금 상태 인증키 접근 제한(errSecInteractionNotAllowed) 시 마지막 정상 데이터 보존 및 Keychain 접근성 마이그레이션 검증")
    func lockedKeychainPreservesCachedWeatherAndAccessibilityMigration() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let seoul = DomesticLocationCatalog.defaultLocation
        let t0 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 9, minute: 20))
        let liveTransport = CountingLiveSimulatingKMATransport()
        let initialEngine = KMAWeatherGatewayEngine(
            upstreamClient: KMAUpstreamClient(credentialProvider: MockKMACredentialProvider(), transport: liveTransport),
            clock: FixedWeatherClock(now: t0)
        )
        let initialSnap = await initialEngine.fetchNormalizedWeather(grid: seoul.grid, midTermRegion: seoul.midTermRegion).snapshot
        let store = WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite)
        try store.save(StoredWeatherEnvelope(savedAt: t0, etag: "\"s0\"", snapshot: initialSnap))

        // 45분 경과 후 재부팅 직후 최초 잠금 해제 전 상태(errSecInteractionNotAllowed = -25308) 시뮬레이션
        let tLocked = t0.addingTimeInterval(45 * 60)
        let diagnostics = WeatherRefreshDiagnosticsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil)
        let lockedClient = EmbeddedGatewayWeatherClient(
            engine: KMAWeatherGatewayEngine(
                upstreamClient: KMAUpstreamClient(
                    credentialProvider: LockedCredentialStub(),
                    transport: liveTransport
                ),
                clock: FixedWeatherClock(now: tLocked)
            )
        )
        let widgetRepo = WeatherRepository(
            client: lockedClient,
            store: store,
            cachePolicy: WeatherWidgetTimelineAssembler.widgetConservativeCachePolicy,
            clock: FixedWeatherClock(now: tLocked),
            allowsMockData: false
        )
        let assembler = WeatherWidgetTimelineAssembler(
            repository: widgetRepo,
            locationsStore: SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readOnly),
            diagnosticsStore: diagnostics,
            widgetLocationProvider: StubWidgetLocationProvider(context: nil),
            clock: FixedWeatherClock(now: tLocked)
        )
        let plan = await assembler.buildTimelinePlan(
            for: SelectWeatherLocationIntent(location: WidgetLocationOptionEntity(weatherLocation: seoul))
        )
        // 인증키 미등록으로 오인하지 않고 마지막 정상 캐시를 반환한다.
        #expect(plan.entries.first?.projectedWeather?.temperatureCelsius != nil)
        #expect(plan.entries.first?.projectedWeather?.isStaleOrSavedData == true)

        // 테스트 격리 서비스명으로 WhenUnlocked 항목 생성 후 AfterFirstUnlockThisDeviceOnly 안전 마이그레이션 확인
        let testService = "xyz.yeongdu.yeongduweather.tests.\(UUID().uuidString)"
        let testKeychain = KMAKeychainStore(service: testService)
        defer { try? testKeychain.delete() }

        let legacyItem: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: testService,
            kSecAttrAccount as String: "public-data-portal",
            kSecAttrSynchronizable as String: false,
            kSecValueData as String: Data("TEST_MIGRATION_SAMPLE_KEY_12345".utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let addStatus = SecItemAdd(legacyItem as CFDictionary, nil)
        if addStatus == errSecSuccess {
            #expect(testKeychain.migrateAccessibilityIfNeeded() == true)
            #expect(try testKeychain.serviceKey() == "TEST_MIGRATION_SAMPLE_KEY_12345")
            // 이미 마이그레이션된 항목은 재호출 시 변경하지 않는다.
            #expect(testKeychain.migrateAccessibilityIfNeeded() == false)
        }
    }

    @Test("백그라운드 작업 진입점: 키 미등록 시 재예약 중단, 잠금 시 재예약 및 진단 기록, 정상 키 시 갱신 수행")
    func backgroundTaskEntryPointKeychainPolicies() async throws {
        let sharedDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: sharedDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 2, hour: 14, minute: 0))
        let seoul = try #require(MidTermRegionCatalog.location(for: "kr.seoul"))
        let locStore = SavedLocationsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite)
        _ = try locStore.save(SavedLocationsState(
            favorites: [seoul],
            selectedPage: .saved(seoul.id),
            isCurrentLocationPageEnabled: false,
            lastKnownCurrentLocation: nil
        ))

        let diagnostics = WeatherRefreshDiagnosticsStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil)
        let scheduler = SpyBackgroundTaskScheduler()
        let liveSimTransport = CountingLiveSimulatingKMATransport()
        let engine = KMAWeatherGatewayEngine(
            upstreamClient: KMAUpstreamClient(credentialProvider: MockKMACredentialProvider(), transport: liveSimTransport),
            clock: FixedWeatherClock(now: now)
        )
        let repo = WeatherRepository(
            client: EmbeddedGatewayWeatherClient(engine: engine),
            store: WeatherSnapshotStore(rootDirectoryURL: sharedDir, appGroupIdentifier: nil, accessMode: .readWrite),
            clock: FixedWeatherClock(now: now),
            allowsMockData: false
        )

        struct MissingCredentialStub: KMACredentialProviding {
            func serviceKey() throws -> String {
                throw KMACredentialError.missingServiceKey
            }
        }

        // 1. 키 미등록 -> 재예약도 하지 않고 종료
        let missingRefreshed = await WeatherBackgroundRefreshManager.handleAppRefreshTask(
            repository: repo,
            locationsStore: locStore,
            credentialProvider: MissingCredentialStub(),
            scheduler: scheduler,
            diagnosticsStore: diagnostics,
            clock: FixedWeatherClock(now: now)
        )
        #expect(missingRefreshed == false)
        #expect(scheduler.submitCount == 0)

        // 2. 키체인 잠금 -> 다음 백그라운드 갱신을 재예약하고 잠금 진단 코드 기록
        let lockedRefreshed = await WeatherBackgroundRefreshManager.handleAppRefreshTask(
            repository: repo,
            locationsStore: locStore,
            credentialProvider: LockedCredentialStub(),
            scheduler: scheduler,
            diagnosticsStore: diagnostics,
            clock: FixedWeatherClock(now: now)
        )
        #expect(lockedRefreshed == false)
        #expect(scheduler.submitCount == 1)
        let expectedLockedCode = KMACredentialError.keychainLocked(status: errSecInteractionNotAllowed).diagnosticCode
        #expect(diagnostics.load().lastFailure?.code == expectedLockedCode)

        // 3. 정상 키 -> 재예약 + 실제 격자 날씨 갱신 수행
        let validRefreshed = await WeatherBackgroundRefreshManager.handleAppRefreshTask(
            repository: repo,
            locationsStore: locStore,
            credentialProvider: MockKMACredentialProvider(),
            scheduler: scheduler,
            diagnosticsStore: diagnostics,
            clock: FixedWeatherClock(now: now)
        )
        #expect(validRefreshed == true)
        #expect(scheduler.submitCount == 2)
        #expect(diagnostics.load().lastBackgroundTaskAPISuccessAt == now)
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

private struct LockedCredentialStub: KMACredentialProviding {
    func serviceKey() throws -> String {
        throw KMACredentialError.keychainLocked(status: errSecInteractionNotAllowed)
    }
}

private final class MutableTestClock: WeatherClock, @unchecked Sendable {
    var now: Date
    init(now: Date) { self.now = now }
}

private final class SpyBackgroundTaskScheduler: BackgroundTaskScheduling, @unchecked Sendable {
    private let lock = NSLock()
    private var pendingEarliestByID: [String: Date?] = [:]
    private var forcedError: Error?
    private(set) var submitCount: Int = 0

    func setForcedError(_ error: Error?) {
        lock.withLock { forcedError = error }
    }

    func pendingRefreshState(for identifier: String) async -> PendingBackgroundRefreshState {
        lock.withLock {
            guard let entry = pendingEarliestByID[identifier] else {
                return .none
            }
            return .pending(earliestBeginDate: entry)
        }
    }

    func submitRefresh(identifier: String, earliestBeginDate: Date) throws {
        try lock.withLock {
            if let forcedError {
                throw forcedError
            }
            submitCount += 1
            pendingEarliestByID[identifier] = earliestBeginDate
        }
    }
}

private actor CountingLiveSimulatingKMATransport: KMAUpstreamTransport {
    nonisolated let isMockTransport: Bool = false
    private let mock = KMAMockUpstreamTransport()
    private let deniesMidTerm: Bool
    private(set) var operations: [String] = []
    private(set) var shortTermBaseTimes: [String] = []

    init(deniesMidTerm: Bool = false) {
        self.deniesMidTerm = deniesMidTerm
    }

    func reset() {
        operations.removeAll()
        shortTermBaseTimes.removeAll()
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let url = request.url {
            operations.append(url.lastPathComponent)
            if url.lastPathComponent == "getVilageFcst",
               let baseTime = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "base_time" })?.value {
                shortTermBaseTimes.append(baseTime)
            }
        }
        if deniesMidTerm, request.url?.lastPathComponent.hasPrefix("getMid") == true {
            throw KMAUpstreamError.authOrConfigurationFailure(code: "20", message: "SERVICE_ACCESS_DENIED")
        }
        return try await mock.send(request)
    }
}
