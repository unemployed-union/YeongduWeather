import Foundation
import Testing

@Suite("중복 요청 방지·재시도·호출량 제한·오프라인 폴백 및 캐시 신선도 테스트")
struct WeatherRepositoryAndCacheTests {
    private func makeTempDirectory() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("YeongduWeatherTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("오후 첫 상세 진입에서 자정 이후 실황과 전날 예보를 복원하고 결측·출처를 유지한다")
    func detailHistoryBackfillsAndReusesExactSlots() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let now = try #require(KMACalendar.parseKST(dateString: "20261212", timeString: "1454"))
        let day = KMACalendar.startOfDayKST(for: now)
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let store = WeatherSnapshotStore(rootDirectoryURL: tempDir)
        let transport = DetailHistoryTestTransport()
        let clock = MutableWeatherClock(now: now)
        let engine = KMAWeatherGatewayEngine(upstreamClient: KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(), transport: transport), clock: clock)
        let client = EmbeddedGatewayWeatherClient(engine: engine)
        let repository = WeatherRepository(client: client, store: store, clock: clock, allowsMockData: false)
        let result = try await repository.weather(for: grid, forceRefresh: true)
        let cold = await transport.takeCalls()
        #expect(cold.filter { $0.operation == "getUltraSrtNcst" }.map(\.time) == ["1400"])
        #expect(cold.filter { ["getUltraSrtNcst", "getUltraSrtFcst", "getVilageFcst"].contains($0.operation) }
            .allSatisfy { $0.date == "20261212" })
        #expect(store.loadHistory(grid: grid, day: day).observations.count == 1)
        let data = ForecastDetailData(result: result)
        let preferences = WeatherPreferences()
        let firstTime = data.day(at: day).samples(for: .temperature, preferences: preferences).first?.id
        #expect(firstTime == day.addingTimeInterval(14 * 3600))

        async let first = repository.refreshDetailHistory(grid: grid, day: day)
        async let joined = repository.refreshDetailHistory(grid: grid, day: day)
        let (history, simultaneous) = await (first, joined)
        #expect(history == simultaneous)
        let calls = await transport.takeCalls()
        #expect(calls.filter { $0.operation == "getUltraSrtNcst" }.map(\.time) == (0...13).reversed().map { String(format: "%02d00", $0) })
        #expect(calls.filter { $0.operation == "getVilageFcst" } == [.init(operation: "getVilageFcst", date: "20261211", time: "2300")])
        #expect(history.observations.count == 13)
        #expect(history.observations[day]?.condition.sky == nil)

        let restored = data.day(at: day, history: history)
        let temperature = restored.samples(for: .temperature, preferences: preferences)
        #expect(temperature.count == 24)
        #expect(temperature.prefix(8).allSatisfy { $0.reading.isObserved })
        #expect(temperature[8...9].allSatisfy { !$0.reading.isObserved })
        #expect(temperature[14].reading.isObserved && !temperature[15].reading.isObserved)
        #expect(restored.apparentTemperatureRange?.hasFullDayCoverage == true)
        #expect(restored.condition(at: day).sky == .clear)
        #expect(restored.condition(at: day).skyProvenance?.product == .shortTermForecast)
        #expect(restored.windDirection(at: day)?.wind.directionDegrees == 315)
        #expect(restored.samples(for: .precipitation, preferences: preferences).first?.value == 0)
        #expect(restored.samples(for: .humidity, preferences: preferences).first?.reading.isObserved == true)
        let probability = restored.samples(for: .probability, preferences: preferences)
        #expect(probability.count == 24 && probability.allSatisfy { !$0.reading.isObserved })
        #expect(ForecastDetailSeries.make(from: temperature, now: now).contains { $0.isPastForecast })
        #expect(restored.chartTimeDomain(samples: temperature, now: now).upperBound == KMACalendar.addingHoursKST(23, to: day))

        let reopened = WeatherRepository(client: client, store: store, clock: clock, allowsMockData: false)
        #expect(await reopened.cachedDetailHistory(grid: grid, day: day) == history)
        _ = await reopened.refreshDetailHistory(grid: grid, day: day)
        #expect(await transport.takeCalls().isEmpty)

        clock.advance(seconds: 22 * 60)
        let next = await reopened.refreshDetailHistory(grid: grid, day: day)
        #expect(next.observations[KMACalendar.addingHoursKST(15, to: day)] != nil)
        #expect(await transport.takeCalls().filter { $0.operation == "getUltraSrtNcst" }.map(\.time) == ["1500"])

        _ = try await reopened.weather(for: grid, forceRefresh: true)
        #expect(store.load(for: grid)?.snapshot.current?.observedAt == KMACalendar.addingHoursKST(15, to: day))
        #expect(store.loadHistory(grid: grid, day: day).observations[day] != nil)
        _ = await transport.takeCalls()

        clock.advance(seconds: 9 * 3600)
        let tomorrow = KMACalendar.addingDaysKST(1, to: day)
        #expect(await reopened.cachedDetailHistory(grid: grid, day: day).observations.isEmpty)
        _ = await reopened.refreshDetailHistory(grid: grid, day: tomorrow)
        #expect(await transport.takeCalls().filter { $0.operation == "getUltraSrtNcst" } == [
            .init(operation: "getUltraSrtNcst", date: "20261213", time: "0000")
        ])
    }

    @Test("상세 실황 오류는 추가 호출을 중단하며 기존 자료와 다른 격자의 캐시를 보존한다", arguments: [
        KMAUpstreamError.networkUnavailable("offline"), .authOrConfigurationFailure(code: "30", message: "invalid"),
        .rateLimited(retryAfterSeconds: 60)
    ])
    func detailHistoryStopsAfterFailure(error: KMAUpstreamError) async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let now = try #require(KMACalendar.parseKST(dateString: "20261212", timeString: "1454"))
        let day = KMACalendar.startOfDayKST(for: now)
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let other = try GridCoordinate.validated(nx: 98, ny: 76)
        let store = WeatherSnapshotStore(rootDirectoryURL: tempDir)
        let transport = DetailHistoryTestTransport()
        let clock = FixedWeatherClock(now: now)
        let engine = KMAWeatherGatewayEngine(upstreamClient: KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(), transport: transport), clock: clock)
        let repository = WeatherRepository(client: EmbeddedGatewayWeatherClient(engine: engine), store: store, clock: clock)
        _ = try await repository.weather(for: grid, forceRefresh: true)
        _ = await transport.takeCalls()
        await transport.failOldObservations(with: error)
        let history = await repository.refreshDetailHistory(grid: grid, day: day)
        #expect(history.observations.count == 1)
        #expect(await transport.takeCalls().map(\.time) == ["1300"])
        #expect(await repository.cachedDetailHistory(grid: other, day: day).observations.isEmpty)
        _ = await repository.refreshDetailHistory(grid: grid, day: day)
        #expect(await transport.takeCalls().isEmpty)
    }

    @Test("동일 격자에 대한 동시 다중 요청은 단일 네트워크 호출로 합쳐진다")
    func concurrentSameGridRequestsDeduplicated() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 12, minute: 15))
        let seoul = try #require(MidTermRegionCatalog.location(for: "kr.seoul"))
        let jongno = try #require(MidTermRegionCatalog.location(for: "kr.seoul.jongno"))
        #expect(seoul.grid == jongno.grid)

        let sampleSnapshot = try await makeSampleSnapshot(grid: seoul.grid, at: now)
        let fakeClient = ControlledGatewayClient(
            delayNanoseconds: 80_000_000,
            outcomes: [.success(.updated(WeatherGatewayResponse(snapshot: sampleSnapshot, etag: "\"etag-1\"")))]
        )

        let repo = WeatherRepository(
            client: fakeClient,
            store: WeatherSnapshotStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readWrite),
            clock: FixedWeatherClock(now: now)
        )

        async let r1 = repo.weather(for: seoul, forceRefresh: true)
        async let r2 = repo.weather(for: jongno, forceRefresh: true)
        async let r3 = repo.weather(for: seoul.grid, forceRefresh: true)

        let results = try await [r1, r2, r3]
        #expect(results.count == 3)
        #expect(await fakeClient.callCount == 1)
    }

    @Test("일시적 서버 오류(503)는 제한적 재시도로 복구하며, 오프라인(networkUnavailable)은 즉시 실패 처리한다")
    func retryTransientErrorsOnly() async throws {
        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 12, minute: 15))
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let sampleSnapshot = try await makeSampleSnapshot(grid: grid, at: now)
        let responseBody = try KMAJSONCoding.makeEncoder().encode(
            WeatherGatewayResponse(snapshot: sampleSnapshot, etag: "\"v1-ok\"")
        )

        let transport = SequencedGatewayHTTPTransport(steps: [
            .http(status: 503, headers: [:], body: Data()),
            .http(status: 502, headers: [:], body: Data()),
            .http(status: 200, headers: ["ETag": "\"v1-ok\""], body: responseBody),
        ])

        let retryCounter = SleepCallCounter()
        let retryPolicy = WeatherRetryPolicy(
            maxRetryCount: 2,
            baseDelaySeconds: 0.25,
            maxDelaySeconds: 2.0,
            jitterProvider: { 1.0 },
            sleepHandler: { delay in await retryCounter.record(delay) }
        )

        let client = GatewayHTTPWeatherClient(
            gatewayBaseURL: URL(string: "https://weather-gateway.example.com")!,
            transport: transport,
            retryPolicy: retryPolicy
        )

        let outcome = try await client.fetchWeather(grid: grid, midTermRegion: nil, ifNoneMatch: nil)
        if case .updated(let gw) = outcome {
            #expect(gw.etag == "\"v1-ok\"")
        } else {
            Issue.record("Expected updated gateway response after transient retries")
        }
        #expect(await transport.callCount == 3)
        #expect(await retryCounter.delays == [0.25, 0.5])

        // 오프라인 오류는 재시도하지 않고 1회 후 즉시 반환
        let offlineTransport = SequencedGatewayHTTPTransport(steps: [
            .error(.networkUnavailable),
            .http(status: 200, headers: [:], body: responseBody),
        ])
        let offlineClient = GatewayHTTPWeatherClient(
            gatewayBaseURL: URL(string: "https://weather-gateway.example.com")!,
            transport: offlineTransport,
            retryPolicy: retryPolicy
        )
        await #expect(throws: WeatherServiceError.networkUnavailable) {
            _ = try await offlineClient.fetchWeather(grid: grid, midTermRegion: nil, ifNoneMatch: nil)
        }
        #expect(await offlineTransport.callCount == 1)
    }

    @Test("429 호출량 제한 및 오프라인 전환 시 마지막 정상 데이터를 유지하고 저장 자료 표시를 활성화한다")
    func rateLimitCooldownAndOfflineFallbackPreserveLastGoodData() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let t0 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 12, minute: 15))
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let goodSnapshot = try await makeSampleSnapshot(grid: grid, at: t0)

        let mutableClock = MutableWeatherClock(now: t0)
        let fakeClient = ControlledGatewayClient(
            delayNanoseconds: 0,
            outcomes: [
                .success(.updated(WeatherGatewayResponse(snapshot: goodSnapshot, etag: "\"e1\""))),
                .failure(.rateLimited(retryAfterSeconds: 120)),
                .failure(.networkUnavailable),
            ]
        )

        let store = WeatherSnapshotStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readWrite)
        let repo = WeatherRepository(
            client: fakeClient,
            store: store,
            clock: mutableClock
        )

        // 1차 성공 저장
        let first = try await repo.weather(for: grid)
        #expect(first.source == .network)
        #expect(first.freshness.showsSavedDataIndicator == false)

        // 40분 경과 -> 재검증 시 429 발생 -> 마지막 정상 데이터 보존 및 쿨다운 진입
        mutableClock.advance(seconds: 40 * 60)
        let rateLimitedFallback = try await repo.weather(for: grid, forceRefresh: true)
        #expect(rateLimitedFallback.snapshot == goodSnapshot)
        #expect(rateLimitedFallback.source == .cachedFallbackAfterFailure(.rateLimited(retryAfterSeconds: 120)))
        #expect(rateLimitedFallback.freshness.showsSavedDataIndicator == true)
        #expect(await fakeClient.callCount == 2)

        // 쿨다운 만료 전(30초 경과) 재요청 시 네트워크를 호출하지 않고 즉시 캐시 폴백 반환
        mutableClock.advance(seconds: 30)
        let duringCooldown = try await repo.weather(for: grid, forceRefresh: true)
        #expect(duringCooldown.snapshot == goodSnapshot)
        #expect(await fakeClient.callCount == 2)

        // 쿨다운 경과 후 오프라인 발생 -> 여전히 마지막 정상 데이터 보존
        mutableClock.advance(seconds: 150)
        let offlineFallback = try await repo.weather(for: grid, forceRefresh: true)
        #expect(offlineFallback.snapshot == goodSnapshot)
        #expect(offlineFallback.source == .cachedFallbackAfterFailure(.networkUnavailable))
        #expect(offlineFallback.freshness.showsSavedDataIndicator == true)
        #expect(await fakeClient.callCount == 3)

        // 위젯 읽기 전용 저장소에서도 같은 스냅샷을 읽고 쓰기는 차단됨
        let widgetStore = WeatherSnapshotStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readOnly)
        #expect(widgetStore.load(for: grid)?.snapshot == goodSnapshot)
        widgetStore.remove(for: grid)
        #expect(widgetStore.load(for: grid) != nil)
    }

    @Test("신선도 정책: 실황 90분 초과 시 오래된 자료 표시, 6시간 초과 시 현재값 숨김, 지난 시간별 슬롯 제외")
    func freshnessPolicyThresholdsAndExpiredSlotFiltering() async throws {
        let baseNow = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 12, minute: 15))
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)
        let snapshot = try await makeSampleSnapshot(grid: grid, at: baseNow)
        let observedAt = try #require(snapshot.current?.observedAt) // 12:00 KST

        // 1. 관측 후 30분: fresh
        let eval30m = WeatherFreshnessPolicy.evaluate(
            snapshot: snapshot,
            at: observedAt.addingTimeInterval(30 * 60),
            lastRefreshSucceeded: true
        )
        if case .fresh = eval30m.currentFreshness {} else {
            Issue.record("Expected fresh within 90m")
        }
        #expect(eval30m.visibleCurrentConditions != nil)

        // 2. 관측 후 2시간(120분): stale 이지만 값은 시각과 함께 노출
        let eval2h = WeatherFreshnessPolicy.evaluate(
            snapshot: snapshot,
            at: observedAt.addingTimeInterval(120 * 60),
            lastRefreshSucceeded: true
        )
        if case .stale = eval2h.currentFreshness {} else {
            Issue.record("Expected stale between 90m and 6h")
        }
        #expect(eval2h.visibleCurrentConditions != nil)

        // 3. 관측 후 6시간 1분: expiredHidden 및 visibleCurrentConditions == nil (현재값 숨김)
        let evalOver6h = WeatherFreshnessPolicy.evaluate(
            snapshot: snapshot,
            at: observedAt.addingTimeInterval(6 * 3600 + 60),
            lastRefreshSucceeded: false
        )
        if case .expiredHidden = evalOver6h.currentFreshness {} else {
            Issue.record("Expected expiredHidden over 6h")
        }
        #expect(evalOver6h.visibleCurrentConditions == nil)
        #expect(evalOver6h.showsSavedDataIndicator == true)
        #expect(evalOver6h.upcomingHourlyForecasts.allSatisfy { $0.validAt >= evalOver6h.evaluatedAt })
    }

    @Test("공유 저장소 스키마 불일치 복구, 오래된 응답 역전 방지 및 Mock 팩토리 구분 검증")
    func storeMonotonicProtectionSchemaRecoveryAndMockFlag() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tNewer = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 15, minute: 15))
        let tOlder = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 13, minute: 15))
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)

        let newerSnap = try await makeSampleSnapshot(grid: grid, at: tNewer)
        let olderSnap = try await makeSampleSnapshot(grid: grid, at: tOlder)

        let store = WeatherSnapshotStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readWrite)
        try store.save(StoredWeatherEnvelope(savedAt: tNewer, etag: "\"new\"", snapshot: newerSnap))
        // 뒤늦게 도착한 이전 시각 응답을 저장해도 실황 관측 시각이 역전되지 않는다
        let merged = try store.save(StoredWeatherEnvelope(savedAt: tOlder, etag: "\"old\"", snapshot: olderSnap))
        #expect(merged.snapshot.current?.observedAt == newerSnap.current?.observedAt)

        // 스키마 버전 불일치 파일은 크래시 없이 캐시 미스(nil)로 복구
        let mismatched = StoredWeatherEnvelope(schemaVersion: 999, savedAt: tNewer, etag: nil, snapshot: newerSnap)
        let rawData = try KMAJSONCoding.makeEncoder().encode(mismatched)
        try rawData.write(to: store.fileURL(for: grid), options: .atomic)
        #expect(store.load(for: grid) == nil)

        // 기본 Mock 팩토리는 API 키 없이 동작하며 Mock 데이터임을 명시한다
        let mockRepo = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: tempDir,
            appGroupIdentifier: nil,
            clock: FixedWeatherClock(now: tNewer)
        )
        let seoul = try #require(MidTermRegionCatalog.location(for: "kr.seoul"))
        let mockLoaded = try await mockRepo.weather(for: seoul)
        #expect(mockLoaded.snapshot.containsMockData == true)
        #expect(mockLoaded.snapshot.current != nil)
        #expect(mockLoaded.snapshot.hourly.isEmpty == false)
        #expect(mockLoaded.snapshot.daily.count >= 7)

        let liveRepo = WeatherRepository(
            client: ControlledGatewayClient(delayNanoseconds: 0, outcomes: []),
            store: store,
            clock: FixedWeatherClock(now: tNewer),
            allowsMockData: false
        )
        #expect(await liveRepo.cachedWeather(for: grid) == nil)
        let realEnvelope = StoredWeatherEnvelope(
            savedAt: tOlder,
            etag: nil,
            snapshot: WeatherSnapshot(
                grid: grid, midTermRegion: nil, generatedAt: tOlder, current: nil,
                hourly: [], daily: [], midTermOutlook: nil,
                sectionStatuses: mockLoaded.snapshot.sectionStatuses
            )
        )
        let saved = try store.save(realEnvelope)
        #expect(!saved.snapshot.containsMockData)
        #expect(saved.snapshot.hourly.isEmpty)
    }

    @Test("동시 save·prune 실행 시 경합이나 파일 손상 없이 최신 스냅샷을 안전하게 유지한다")
    func concurrentSaveAndPruneSafety() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = WeatherSnapshotStore(rootDirectoryURL: tempDir, appGroupIdentifier: nil, accessMode: .readWrite)
        let now = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 2, hour: 12, minute: 0))
        let baseGrid = try #require(GridCoordinate(nx: 60, ny: 127))
        let baseSnapshot = try await makeSampleSnapshot(grid: baseGrid, at: now)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for idx in 0..<18 {
                let grid = try #require(GridCoordinate(nx: 55 + (idx % 12), ny: 120 + (idx % 6)))
                let snap = WeatherSnapshot(
                    grid: grid,
                    midTermRegion: baseSnapshot.midTermRegion,
                    generatedAt: now.addingTimeInterval(TimeInterval(idx)),
                    current: baseSnapshot.current,
                    hourly: baseSnapshot.hourly,
                    daily: baseSnapshot.daily,
                    midTermOutlook: baseSnapshot.midTermOutlook,
                    sectionStatuses: baseSnapshot.sectionStatuses
                )
                group.addTask {
                    _ = try store.save(StoredWeatherEnvelope(savedAt: now, snapshot: snap))
                    store.prune(maxAgeSeconds: 7 * 86_400, maxSnapshotCount: 6, referenceDate: now)
                }
            }
            try await group.waitForAll()
        }

        let remainingFiles = try FileManager.default.contentsOfDirectory(
            at: store.directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "json" }
        #expect(!remainingFiles.isEmpty)
        #expect(remainingFiles.count <= 6)
    }

    private func makeSampleSnapshot(grid: GridCoordinate, at now: Date) async throws -> WeatherSnapshot {
        let upstream = KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(),
            transport: KMAMockUpstreamTransport()
        )
        let engine = KMAWeatherGatewayEngine(
            upstreamClient: upstream,
            clock: FixedWeatherClock(now: now)
        )
        return await engine.fetchNormalizedWeather(
            grid: grid,
            midTermRegion: MidTermRegionCatalog.regionCode(forExactGrid: grid)
        ).snapshot
    }
}

// MARK: - 테스트 보조 더블

private actor DetailHistoryTestTransport: KMAUpstreamTransport {
    struct Call: Equatable {
        let operation: String
        let date: String
        let time: String
    }

    nonisolated let isMockTransport = false
    private let fixture = KMAMockUpstreamTransport()
    private var calls: [Call] = []
    private var failure: KMAUpstreamError?

    func takeCalls() -> [Call] {
        defer { calls.removeAll() }
        return calls
    }

    func failOldObservations(with error: KMAUpstreamError) { failure = error }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let operation = url.lastPathComponent
        let date = query.first { $0.name == "base_date" }?.value ?? ""
        let time = query.first { $0.name == "base_time" }?.value ?? ""
        calls.append(Call(operation: operation, date: date, time: time))
        if operation == "getUltraSrtNcst" {
            if let failure, time < "1400" { throw failure }
            if ["0800", "0900"].contains(time) { throw KMAUpstreamError.noData }
        }
        return try await fixture.send(request)
    }
}

private final class MutableWeatherClock: WeatherClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(now: Date) {
        self.current = now
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

private actor ControlledGatewayClient: WeatherGatewayFetching {
    private let delayNanoseconds: UInt64
    private var outcomes: [Result<WeatherFetchOutcome, WeatherServiceError>]
    private(set) var callCount: Int = 0

    init(
        delayNanoseconds: UInt64,
        outcomes: [Result<WeatherFetchOutcome, WeatherServiceError>]
    ) {
        self.delayNanoseconds = delayNanoseconds
        self.outcomes = outcomes
    }

    func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?
    ) async throws -> WeatherFetchOutcome {
        callCount += 1
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        let next = outcomes.isEmpty ? .failure(.noData) : outcomes.removeFirst()
        return try next.get()
    }
}

private actor SequencedGatewayHTTPTransport: GatewayHTTPTransport {
    enum Step: Sendable {
        case http(status: Int, headers: [String: String], body: Data)
        case error(WeatherServiceError)
    }

    private var steps: [Step]
    private(set) var callCount: Int = 0

    init(steps: [Step]) {
        self.steps = steps
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        callCount += 1
        let step = steps.removeFirst()
        switch step {
        case .error(let err):
            throw err
        case .http(let status, let headers, let body):
            let http = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            return (body, http)
        }
    }
}

private actor SleepCallCounter {
    private(set) var delays: [TimeInterval] = []
    func record(_ delay: TimeInterval) {
        delays.append(delay)
    }
}
