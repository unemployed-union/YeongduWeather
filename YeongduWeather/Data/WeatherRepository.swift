import Foundation

/// 반환된 날씨 데이터의 공급 경로
public enum WeatherDataSource: Equatable, Sendable {
    case network
    case memoryCache
    case diskCache
    case cachedFallbackAfterFailure(WeatherServiceError)
}

/// 앱 화면 모델과 위젯 타임라인 공급자가 공통 소비하는 조회 결과
public struct WeatherLoadResult: Equatable, Sendable {
    public let snapshot: WeatherSnapshot
    public let freshness: SnapshotFreshnessEvaluation
    public let source: WeatherDataSource
    public let nextSuggestedRefreshAt: Date

    public init(
        snapshot: WeatherSnapshot,
        freshness: SnapshotFreshnessEvaluation,
        source: WeatherDataSource,
        nextSuggestedRefreshAt: Date
    ) {
        self.snapshot = snapshot
        self.freshness = freshness
        self.source = source
        self.nextSuggestedRefreshAt = nextSuggestedRefreshAt
    }
}

/// 앱과 위젯이 공통 사용하는 날씨 저장소 (`actor`).
/// - 메모리 캐시 → 공유 디스크 캐시(`WeatherSnapshotStore`) → 조건부 게이트웨이 네트워크 순으로 동작한다.
/// - 동일 격자(`GridCoordinate`)에 대한 동시 요청을 단일 진행 중 작업으로 합친다.
/// - 호출량 제한(`429` / `Retry-After`) 시 쿨다운 동안 추가 호출을 차단하고 마지막 정상 스냅샷을 반환한다.
/// - 오프라인·일시 장애 시 기존 정상 데이터를 덮어쓰지 않고 유지하며 최신성(`showsSavedDataIndicator`)을 표시한다.
public actor WeatherRepository {
    private let client: any WeatherGatewayFetching
    private let store: WeatherSnapshotStore
    private let cachePolicy: WeatherCachePolicy
    private let baseTimeCalculator: KMABaseTimeCalculator
    private let clock: any WeatherClock
    private let defaultRateLimitCooldownSeconds: TimeInterval
    private let allowsMockData: Bool

    private var memoryCache: [GridCoordinate: StoredWeatherEnvelope] = [:]
    private var inFlightTasks: [GridCoordinate: Task<StoredWeatherEnvelope, Error>] = [:]
    private var inFlightWaiters: [GridCoordinate: Set<UUID>] = [:]
    private var rateLimitCooldownUntil: Date?
    private var lastRateLimitRetryAfterSeconds: Int?
    private var historyCooldownUntil: Date?
    private var historyFlight: (grid: GridCoordinate, day: Date, id: UUID, task: Task<WeatherDayHistory, Never>)?

    public init(
        client: any WeatherGatewayFetching,
        store: WeatherSnapshotStore,
        cachePolicy: WeatherCachePolicy = .standard,
        baseTimeCalculator: KMABaseTimeCalculator = KMABaseTimeCalculator(),
        clock: any WeatherClock = SystemWeatherClock(),
        defaultRateLimitCooldownSeconds: TimeInterval = 60,
        allowsMockData: Bool = true
    ) {
        self.client = client
        self.store = store
        self.cachePolicy = cachePolicy
        self.baseTimeCalculator = baseTimeCalculator
        self.clock = clock
        self.defaultRateLimitCooldownSeconds = defaultRateLimitCooldownSeconds
        self.allowsMockData = allowsMockData
    }

    /// `WeatherLocation` 기준 조회. 같은 `grid`의 지역들은 동일한 캐시·요청을 공유하며 표시 이름은 `WeatherLocation`이 개별 유지한다.
    public func weather(
        for location: WeatherLocation,
        forceRefresh: Bool = false
    ) async throws -> WeatherLoadResult {
        let region = location.administrativeCode.flatMap(MidTermRegionCatalog.regionCode(forAdministrativeCode:))
            ?? location.midTermRegion
            ?? MidTermRegionCatalog.regionCode(for: location.id)
        return try await weather(
            for: location.grid,
            midTermRegion: region,
            forceRefresh: forceRefresh
        )
    }

    /// 격자 기준 조회
    public func weather(
        for grid: GridCoordinate,
        midTermRegion: MidTermRegionCode? = nil,
        forceRefresh: Bool = false
    ) async throws -> WeatherLoadResult {
        let now = clock.now
        let cached = loadCachedEnvelope(for: grid)

        if let cached,
           !cachePolicy.shouldRefresh(
               envelope: cached.envelope,
               at: now,
               forceRefresh: forceRefresh || (midTermRegion != nil && midTermRegion != cached.envelope.snapshot.midTermRegion),
               baseTimeCalculator: baseTimeCalculator
           ) {
            return makeResult(
                envelope: cached.envelope,
                source: cached.source,
                lastRefreshSucceeded: true,
                at: now
            )
        }

        // 호출량 제한 쿨다운 중이면 네트워크 요청을 생략하고 마지막 정상 데이터 반환
        if let cooldownUntil = rateLimitCooldownUntil, cooldownUntil > now {
            let remaining = max(1, Int(ceil(cooldownUntil.timeIntervalSince(now))))
            let limitError = WeatherServiceError.rateLimited(retryAfterSeconds: remaining)
            if let cached {
                return makeResult(
                    envelope: cached.envelope,
                    source: .cachedFallbackAfterFailure(limitError),
                    lastRefreshSucceeded: false,
                    at: now
                )
            }
            throw limitError
        }

        do {
            let updatedEnvelope = try await coalescedNetworkFetch(
                grid: grid,
                midTermRegion: midTermRegion ?? cached?.envelope.snapshot.midTermRegion,
                existingEnvelope: cached?.envelope
            )
            return makeResult(
                envelope: updatedEnvelope,
                source: .network,
                lastRefreshSucceeded: true,
                at: clock.now
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as WeatherServiceError {
            if case .rateLimited(let retryAfter) = error {
                let waitSeconds = TimeInterval(retryAfter ?? Int(defaultRateLimitCooldownSeconds))
                rateLimitCooldownUntil = clock.now.addingTimeInterval(max(1, waitSeconds))
                lastRateLimitRetryAfterSeconds = retryAfter
            }

            if let fallback = loadCachedEnvelope(for: grid) {
                return makeResult(
                    envelope: fallback.envelope,
                    source: .cachedFallbackAfterFailure(error),
                    lastRefreshSucceeded: false,
                    at: clock.now
                )
            }
            throw error
        }
    }

    /// 네트워크 호출 없이 즉시 메모리·공유 디스크의 마지막 정상 스냅샷만 조회한다 (앱 첫 렌더링 및 위젯 즉시 조회용).
    public func cachedWeather(for grid: GridCoordinate) -> WeatherLoadResult? {
        guard let cached = loadCachedEnvelope(for: grid) else {
            return nil
        }
        return makeResult(
            envelope: cached.envelope,
            source: cached.source,
            lastRefreshSucceeded: true,
            at: clock.now
        )
    }

    /// 주어진 지역의 캐시가 최신 정책상 갱신이 필요한지(또는 캐시가 없는지) 확인한다.
    /// 이미 신선한 캐시가 있으면 스와이프 직후 불필요한 `.loading` 상태 전환을 피하는 데 사용한다.
    public func needsRefresh(for location: WeatherLocation) -> Bool {
        let now = clock.now
        guard let cached = loadCachedEnvelope(for: location.grid) else {
            return true
        }
        let region = location.administrativeCode.flatMap(MidTermRegionCatalog.regionCode(forAdministrativeCode:))
            ?? location.midTermRegion
            ?? MidTermRegionCatalog.regionCode(for: location.id)
        let regionMismatch = (region != nil && region != cached.envelope.snapshot.midTermRegion)
        return cachePolicy.shouldRefresh(
            envelope: cached.envelope,
            at: now,
            forceRefresh: regionMismatch,
            baseTimeCalculator: baseTimeCalculator
        )
    }

    /// 특정 격자의 메모리 및 공유 디스크 스냅샷 삭제 (지역·개인정보 정리 시 사용)
    public func removeCachedWeather(for grid: GridCoordinate) {
        if historyFlight?.grid == grid { historyFlight?.task.cancel() }
        memoryCache[grid] = nil
        store.remove(for: grid)
    }

    public func resetRateLimitCooldown() {
        rateLimitCooldownUntil = nil
        lastRateLimitRetryAfterSeconds = nil
        historyCooldownUntil = nil
    }

    func cachedDetailHistory(grid: GridCoordinate, day: Date) -> WeatherDayHistory {
        let today = KMACalendar.startOfDayKST(for: clock.now)
        return today == day ? store.loadHistory(grid: grid, day: day) : WeatherDayHistory(day: day)
    }

    /// Called by a visible detail sheet. At most one history request is sent at a time.
    func refreshDetailHistory(grid: GridCoordinate, day: Date) async -> WeatherDayHistory {
        while let flight = historyFlight {
            let result = await flight.task.value
            if historyFlight?.id == flight.id { historyFlight = nil }
            if flight.grid == grid, flight.day == day { return result }
        }
        let now = clock.now
        guard !Task.isCancelled, day == KMACalendar.startOfDayKST(for: now),
              store.accessMode == .readWrite, let client = client as? EmbeddedGatewayWeatherClient,
              (rateLimitCooldownUntil ?? .distantPast) <= now,
              (historyCooldownUntil ?? .distantPast) <= now else {
            return cachedDetailHistory(grid: grid, day: day)
        }
        let id = UUID()
        let task = Task { await backfillDetailHistory(grid: grid, day: day, at: now, client: client) }
        historyFlight = (grid, day, id, task)
        let result = await task.value
        if historyFlight?.id == id { historyFlight = nil }
        return result
    }

    private func backfillDetailHistory(grid: GridCoordinate, day: Date, at now: Date,
                                       client: EmbeddedGatewayWeatherClient) async -> WeatherDayHistory {
        let snapshot = loadCachedEnvelope(for: grid)?.envelope.snapshot
        guard snapshot?.containsMockData != true else { return WeatherDayHistory(day: day) }
        var additions = WeatherDayHistory(day: day)
        additions.addObservation(snapshot?.current)
        additions.addForecasts(snapshot?.hourly.filter { $0.validAt <= now } ?? [])
        let cached = cachedDetailHistory(grid: grid, day: day)
        let retryAt = now.addingTimeInterval(30 * 60)
        do {
            let latest = baseTimeCalculator.latestAvailableSlot(for: .ultraShortNowcast, at: now)
            var slot = latest
            while slot.issuedAt >= day {
                try Task.checkCancellation()
                let hour = slot.issuedAt
                if additions.observations[hour] == nil, cached.observations[hour] == nil,
                   (cached.unavailableObservationUntil[hour] ?? .distantPast) <= now {
                    do {
                        let observation = try await client.historicalNowcast(grid: grid, slot: slot, at: now)
                        if let observation, !observation.provenance.isMockData {
                            additions.addObservation(observation)
                        } else {
                            additions.unavailableObservationUntil[hour] = retryAt
                        }
                    } catch KMAUpstreamError.noData {
                        additions.unavailableObservationUntil[hour] = retryAt
                    } catch KMAUpstreamError.unsupportedOrInvalidParameter, KMAUpstreamError.metadataMismatch {
                        // Some endpoints can reject historical slots or return a different round.
                        // Preserve known hours and still try the independent past forecast.
                        additions.unavailableObservationUntil[hour] = retryAt
                        break
                    }
                }
                slot = baseTimeCalculator.previousSlot(before: slot)
            }

            let forecastHours = Set((cached.forecasts + additions.forecasts).compactMap { forecast -> Date? in
                guard forecast.condition.sky != nil, forecast.precipitationProbabilityPercent != nil else { return nil }
                return forecast.validAt
            })
            let missingTimes = Set((0..<24).lazy.map { KMACalendar.addingHoursKST($0, to: day) }
                .filter { $0 <= now && !forecastHours.contains($0) })
            if !missingTimes.isEmpty, (cached.forecastCheckedAt ?? .distantPast).addingTimeInterval(3600) <= now {
                try Task.checkCancellation()
                let result = await client.historicalShortForecast(grid: grid, day: day, missingTimes: missingTimes, at: now)
                additions.addForecasts(result.forecasts)
                if let failure = result.failure { throw failure }
                additions.forecastCheckedAt = now
            }
        } catch KMAUpstreamError.rateLimited(let retryAfter) {
            let until = clock.now.addingTimeInterval(retryAfter.map(Double.init) ?? defaultRateLimitCooldownSeconds)
            if until > (rateLimitCooldownUntil ?? .distantPast) {
                lastRateLimitRetryAfterSeconds = retryAfter
                rateLimitCooldownUntil = until
            }
        } catch {
            if !Task.isCancelled { historyCooldownUntil = clock.now.addingTimeInterval(60) }
        }

        guard !Task.isCancelled, day == KMACalendar.startOfDayKST(for: clock.now) else { return cached }
        let merge: (inout WeatherDayHistory) -> Void = { history in
            history.addForecasts(additions.forecasts)
            additions.observations.values.forEach { history.addObservation($0) }
            for (hour, until) in additions.unavailableObservationUntil where history.observations[hour] == nil {
                history.unavailableObservationUntil[hour] = until
            }
            history.forecastCheckedAt = additions.forecastCheckedAt ?? history.forecastCheckedAt
        }
        if let updated = try? store.updateHistory(grid: grid, day: day, merge) { return updated }
        var fallback = cached
        merge(&fallback)
        return fallback
    }

    public func pruneDiskSnapshots() {
        store.prune(referenceDate: clock.now)
    }

    // MARK: - 내부 캐시 및 진행 중 요청 통합

    private func loadCachedEnvelope(for grid: GridCoordinate) -> (envelope: StoredWeatherEnvelope, source: WeatherDataSource)? {
        if let inMemory = memoryCache[grid] {
            // 다른 프로세스(백그라운드 작업·Widget Extension·메인 앱)가 공유 디스크 캐시를 더 최신으로 갱신했는지 확인한다.
            if let diskModifiedAt = store.fileModificationDate(for: grid),
               diskModifiedAt > inMemory.savedAt,
               let onDisk = store.load(for: grid),
               (allowsMockData || !onDisk.snapshot.containsMockData),
               onDisk.savedAt > inMemory.savedAt {
                memoryCache[grid] = onDisk
                return (onDisk, .diskCache)
            }
            return (inMemory, .memoryCache)
        }
        if let onDisk = store.load(for: grid), allowsMockData || !onDisk.snapshot.containsMockData {
            memoryCache[grid] = onDisk
            return (onDisk, .diskCache)
        }
        return nil
    }

    private func coalescedNetworkFetch(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        existingEnvelope: StoredWeatherEnvelope?
    ) async throws -> StoredWeatherEnvelope {
        if let activeTask = inFlightTasks[grid] {
            let waiterID = UUID()
            inFlightWaiters[grid, default: []].insert(waiterID)
            return try await withTaskCancellationHandler {
                do {
                    let result = try await activeTask.value
                    inFlightWaiters[grid]?.remove(waiterID)
                    return result
                } catch {
                    inFlightWaiters[grid]?.remove(waiterID)
                    throw error
                }
            } onCancel: {
                Task { await self.cancelGridFetchIfOrphaned(waiterID, for: grid) }
            }
        }

        let clientRef = client
        let storeRef = store
        let clockRef = clock
        let etag = existingEnvelope?.etag
        let existingSnapshot = existingEnvelope?.snapshot
        let permitsMock = allowsMockData

        // 진행 중인 격자 요청을 모든 호출자가 취소(예: 백그라운드 만료·위젯 타임아웃)한 경우에만 기저 네트워크 작업을 취소한다.
        let task = Task<StoredWeatherEnvelope, Error> {
            try Task.checkCancellation()
            let outcome = try await clientRef.fetchWeather(
                grid: grid,
                midTermRegion: midTermRegion,
                ifNoneMatch: etag,
                existingSnapshot: existingSnapshot
            )
            try Task.checkCancellation()
            let fetchedAt = clockRef.now

            switch outcome {
            case .notModified:
                guard let existingEnvelope else {
                    throw WeatherServiceError.invalidResponse("Received 304 without local cache")
                }
                let refreshed = StoredWeatherEnvelope(
                    schemaVersion: existingEnvelope.schemaVersion,
                    savedAt: fetchedAt,
                    etag: existingEnvelope.etag,
                    snapshot: existingEnvelope.snapshot
                )
                return (try? storeRef.save(refreshed)) ?? refreshed

            case .updated(let gatewayResponse):
                guard permitsMock || !gatewayResponse.snapshot.containsMockData else {
                    throw WeatherServiceError.invalidResponse("Mock response is unavailable in live mode")
                }
                let incoming = StoredWeatherEnvelope(
                    schemaVersion: gatewayResponse.schemaVersion,
                    savedAt: fetchedAt,
                    etag: gatewayResponse.etag,
                    snapshot: gatewayResponse.snapshot
                )
                return (try? storeRef.save(incoming, preservingDetailHistory: true)) ?? incoming
            }
        }

        let waiterID = UUID()
        inFlightTasks[grid] = task
        inFlightWaiters[grid] = [waiterID]
        do {
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                Task { await self.cancelGridFetchIfOrphaned(waiterID, for: grid) }
            }
            inFlightWaiters[grid]?.remove(waiterID)
            inFlightTasks[grid] = nil
            inFlightWaiters[grid] = nil
            memoryCache[grid] = result
            return result
        } catch {
            inFlightWaiters[grid]?.remove(waiterID)
            inFlightTasks[grid] = nil
            inFlightWaiters[grid] = nil
            throw error
        }
    }

    private func cancelGridFetchIfOrphaned(_ waiterID: UUID, for grid: GridCoordinate) {
        inFlightWaiters[grid]?.remove(waiterID)
        if inFlightWaiters[grid]?.isEmpty == true {
            inFlightTasks[grid]?.cancel()
            inFlightTasks[grid] = nil
            inFlightWaiters[grid] = nil
        }
    }

    private func makeResult(
        envelope: StoredWeatherEnvelope,
        source: WeatherDataSource,
        lastRefreshSucceeded: Bool,
        at referenceDate: Date
    ) -> WeatherLoadResult {
        let expectedIssued: [WeatherProduct: Date] = [
            .ultraShortNowcast: baseTimeCalculator.latestAvailableSlot(for: .ultraShortNowcast, at: referenceDate).issuedAt,
            .ultraShortForecast: baseTimeCalculator.latestAvailableSlot(for: .ultraShortForecast, at: referenceDate).issuedAt,
            .shortTermForecast: baseTimeCalculator.latestAvailableSlot(for: .shortTermForecast, at: referenceDate).issuedAt,
        ]

        let freshness = WeatherFreshnessPolicy.evaluate(
            snapshot: envelope.snapshot,
            at: referenceDate,
            lastRefreshSucceeded: lastRefreshSucceeded,
            expectedLatestIssuedAtByProduct: expectedIssued
        )

        let nextRefresh = cachePolicy.nextSuggestedRefreshDate(
            after: referenceDate,
            baseTimeCalculator: baseTimeCalculator
        )

        return WeatherLoadResult(
            snapshot: envelope.snapshot,
            freshness: freshness,
            source: source,
            nextSuggestedRefreshAt: nextRefresh
        )
    }
}

/// 앱·프리뷰의 날씨 공급 경로. 위젯은 앱의 공유 캐시를 읽는다.
public enum WeatherServiceConfiguration: Sendable, Equatable {
    case publicGateway(baseURL: URL)
    case directKMA
    case mockFixtures
}

public enum WeatherServiceFactory {
    public static func makeRepository(
        configuration: WeatherServiceConfiguration = .directKMA,
        accessMode: WeatherSnapshotStore.AccessMode,
        rootDirectoryURL: URL? = nil,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier,
        clock: any WeatherClock = SystemWeatherClock()
    ) -> WeatherRepository {
        let store = WeatherSnapshotStore(
            rootDirectoryURL: rootDirectoryURL,
            appGroupIdentifier: appGroupIdentifier,
            accessMode: accessMode
        )

        let client: any WeatherGatewayFetching
        switch configuration {
        case .publicGateway(let baseURL):
            client = GatewayHTTPWeatherClient(gatewayBaseURL: baseURL)
        case .directKMA:
            let upstream = KMAUpstreamClient(
                credentialProvider: KMAKeychainStore(),
                transport: URLSessionKMATransport()
            )
            client = EmbeddedGatewayWeatherClient(engine: KMAWeatherGatewayEngine(upstreamClient: upstream, clock: clock))
        case .mockFixtures:
            let upstream = KMAUpstreamClient(
                credentialProvider: MockKMACredentialProvider(),
                transport: KMAMockUpstreamTransport()
            )
            let engine = KMAWeatherGatewayEngine(
                upstreamClient: upstream,
                clock: clock
            )
            client = EmbeddedGatewayWeatherClient(engine: engine)
        }

        return WeatherRepository(
            client: client,
            store: store,
            clock: clock,
            allowsMockData: configuration == .mockFixtures
        )
    }
}
