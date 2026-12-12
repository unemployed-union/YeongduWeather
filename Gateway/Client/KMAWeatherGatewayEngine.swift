import CryptoKit
import Foundation

/// 기상청 원천 HTTP 전송 추상화
public protocol KMAUpstreamTransport: Sendable {
    var isMockTransport: Bool { get }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionKMATransport: KMAUpstreamTransport {
    private let session: URLSession
    public var isMockTransport: Bool { false }

    public init(session: URLSession = URLSessionKMATransport.directSession) {
        self.session = session
    }

    public static let directSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: NoKMARedirects(), delegateQueue: nil)
    }()

    /// Widget Extension의 짧은 실행 시간 예산에 맞춘 경량 세션
    public static let widgetSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        return URLSession(configuration: configuration, delegate: NoKMARedirects(), delegateQueue: nil)
    }()

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw KMAUpstreamError.decodingFailed("Non-HTTP response")
            }
            return (data, http)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw KMAUpstreamError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                throw KMAUpstreamError.networkUnavailable("KMA transport failed")
            default:
                throw KMAUpstreamError.temporaryUpstreamFailure(
                    code: "URL_\(urlError.errorCode)",
                    message: "KMA transport failed"
                )
            }
        }
    }
}

private final class NoKMARedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct KMAWarningBulletin: Decodable, Sendable, Identifiable {
    let title: FlexibleString
    let tmFc: FlexibleString
    let stnId: FlexibleString?
    let tmSeq: FlexibleString?

    var id: String { "\(stnId?.value ?? "")-\(tmFc.value)-\(tmSeq?.value ?? title.value)" }
}

/// 기상청 공식 공공데이터포털 엔드포인트 클라이언트 (게이트웨이 전용).
/// 임의 URL 중계 없이 허용된 기상청 오퍼레이션만 호출한다.
public struct KMAUpstreamClient: Sendable {
    public static let defaultVillageForecastBaseURL = URL(string: "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0")!
    public static let defaultMidForecastBaseURL = URL(string: "https://apis.data.go.kr/1360000/MidFcstInfoService")!

    public let villageBaseURL: URL
    public let midBaseURL: URL
    public let credentialProvider: any KMACredentialProviding
    public let transport: any KMAUpstreamTransport
    public let pageSize: Int
    public let maxPages: Int

    public init(
        villageBaseURL: URL = KMAUpstreamClient.defaultVillageForecastBaseURL,
        midBaseURL: URL = KMAUpstreamClient.defaultMidForecastBaseURL,
        credentialProvider: any KMACredentialProviding,
        transport: any KMAUpstreamTransport,
        pageSize: Int = 1000,
        maxPages: Int = 6
    ) {
        self.villageBaseURL = villageBaseURL
        self.midBaseURL = midBaseURL
        self.credentialProvider = credentialProvider
        self.transport = transport
        self.pageSize = max(1, pageSize)
        self.maxPages = max(1, maxPages)
    }

    public func fetchNowcast(grid: GridCoordinate, slot: KMABaseSlot) async throws -> [KMANowcastRawItem] {
        let items: [KMANowcastRawItem] = try await fetchAllPages(
            baseURL: villageBaseURL,
            operation: "getUltraSrtNcst",
            extraQuery: [
                ("base_date", slot.baseDate),
                ("base_time", slot.baseTime),
                ("nx", String(grid.nx)),
                ("ny", String(grid.ny)),
            ]
        )
        return try KMAResponseParser.validateAndDeduplicateNowcastItems(items, expectedGrid: grid, expectedSlot: slot)
    }

    public func fetchUltraShortForecast(grid: GridCoordinate, slot: KMABaseSlot) async throws -> [KMAForecastRawItem] {
        let items: [KMAForecastRawItem] = try await fetchAllPages(
            baseURL: villageBaseURL,
            operation: "getUltraSrtFcst",
            extraQuery: [
                ("base_date", slot.baseDate),
                ("base_time", slot.baseTime),
                ("nx", String(grid.nx)),
                ("ny", String(grid.ny)),
            ]
        )
        return try KMAResponseParser.validateAndDeduplicateForecastItems(items, expectedGrid: grid, expectedSlot: slot)
    }

    public func fetchShortTermForecast(grid: GridCoordinate, slot: KMABaseSlot) async throws -> [KMAForecastRawItem] {
        let items: [KMAForecastRawItem] = try await fetchAllPages(
            baseURL: villageBaseURL,
            operation: "getVilageFcst",
            extraQuery: [
                ("base_date", slot.baseDate),
                ("base_time", slot.baseTime),
                ("nx", String(grid.nx)),
                ("ny", String(grid.ny)),
            ]
        )
        return try KMAResponseParser.validateAndDeduplicateForecastItems(items, expectedGrid: grid, expectedSlot: slot)
    }

    public func fetchForecastVersion(fileType: String, baseDateTime: String, fetchedAt: Date) async throws -> KMAForecastVersion {
        let items: [KMAForecastVersionRawItem] = try await fetchAllPages(
            baseURL: villageBaseURL,
            operation: "getFcstVersion",
            extraQuery: [
                ("ftype", fileType),
                ("basedatetime", baseDateTime),
            ]
        )
        guard let first = items.first else {
            throw KMAUpstreamError.noData
        }
        return KMAForecastVersion(fileType: first.filetype, version: first.version, fetchedAt: fetchedAt)
    }

    public func fetchMidLandForecast(regId: String, slot: KMABaseSlot) async throws -> KMAMidLandRawItem {
        let items: [KMAMidLandRawItem] = try await fetchAllPages(
            baseURL: midBaseURL,
            operation: "getMidLandFcst",
            extraQuery: [
                ("regId", regId),
                ("tmFc", slot.tmFcString),
            ]
        )
        guard let first = items.first else {
            throw KMAUpstreamError.noData
        }
        if !first.regId.isEmpty && first.regId != regId {
            throw KMAUpstreamError.metadataMismatch("MidLand regId mismatch")
        }
        return first
    }

    public func fetchMidTemperatureForecast(regId: String, slot: KMABaseSlot) async throws -> KMAMidTemperatureRawItem {
        let items: [KMAMidTemperatureRawItem] = try await fetchAllPages(
            baseURL: midBaseURL,
            operation: "getMidTa",
            extraQuery: [
                ("regId", regId),
                ("tmFc", slot.tmFcString),
            ]
        )
        guard let first = items.first else {
            throw KMAUpstreamError.noData
        }
        if !first.regId.isEmpty && first.regId != regId {
            throw KMAUpstreamError.metadataMismatch("MidTa regId mismatch")
        }
        return first
    }

    public func fetchMidOutlook(stnId: String, slot: KMABaseSlot) async throws -> KMAMidOutlookRawItem {
        let items: [KMAMidOutlookRawItem] = try await fetchAllPages(
            baseURL: midBaseURL,
            operation: "getMidFcst",
            extraQuery: [
                ("stnId", stnId),
                ("tmFc", slot.tmFcString),
            ]
        )
        guard let first = items.first else {
            throw KMAUpstreamError.noData
        }
        return first
    }

    /// 전국의 최근 발표 통보문 목록. 발효 중 특보로 재해석하지 않는다.
    func fetchWarningBulletins(at now: Date) async throws -> [KMAWarningBulletin] {
        let from = KMACalendar.addingDaysKST(-1, to: now)
        let items: [KMAWarningBulletin] = try await fetchAllPages(
            baseURL: URL(string: "https://apis.data.go.kr/1360000/WthrWrnInfoService")!,
            operation: "getWthrWrnList",
            extraQuery: [
                ("fromTmFc", KMACalendar.baseDateString(for: from)),
                ("toTmFc", KMACalendar.baseDateString(for: now)),
            ]
        )
        var seen = Set<String>()
        return items.sorted { $0.tmFc.value > $1.tmFc.value }
            .filter { seen.insert($0.id).inserted }
    }

    // MARK: - 페이지 순회 및 상태 검사

    private func fetchAllPages<Item: Decodable & Sendable>(
        baseURL: URL,
        operation: String,
        extraQuery: [(String, String)]
    ) async throws -> [Item] {
        let rawKey: String
        do {
            rawKey = try credentialProvider.serviceKey()
        } catch let credError as KMACredentialError {
            switch credError {
            case .missingServiceKey, .emptyServiceKey:
                throw KMAUpstreamError.authOrConfigurationFailure(code: "MISSING_KEY", message: "Service key unavailable")
            case .keychainLocked(let status), .keychainFailure(let status):
                throw KMAUpstreamError.temporaryUpstreamFailure(code: "KEYCHAIN_\(status)", message: "Keychain unavailable")
            }
        } catch {
            throw KMAUpstreamError.authOrConfigurationFailure(code: "MISSING_KEY", message: "Service key unavailable")
        }
        let encodedKey = KMAKeyPercentEncoder.encodeOnce(rawKey)

        var accumulated: [Item] = []
        var currentPage = 1
        var expectedTotalCount: Int?

        while currentPage <= maxPages {
            let url = try buildURL(
                baseURL: baseURL,
                operation: operation,
                encodedServiceKey: encodedKey,
                pageNo: currentPage,
                numOfRows: pageSize,
                extraQuery: extraQuery
            )
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 15

            let (data, http) = try await transport.send(request)
            if http.statusCode == 401 || http.statusCode == 403 {
                do {
                    let _: KMAPageResponse<Item> = try KMAResponseParser.parsePage(from: data)
                } catch let error as KMAUpstreamError {
                    if case .authOrConfigurationFailure = error { throw error }
                    if case .rateLimited = error { throw error }
                }
            }
            try validateHTTPStatus(http: http)

            let page: KMAPageResponse<Item> = try KMAResponseParser.parsePage(from: data)
            if expectedTotalCount == nil {
                expectedTotalCount = page.totalCount
            } else if expectedTotalCount != page.totalCount {
                throw KMAUpstreamError.metadataMismatch("Inconsistent totalCount across pages")
            }

            accumulated.append(contentsOf: page.items)

            let total = expectedTotalCount ?? accumulated.count
            if accumulated.count >= total {
                break
            }
            if page.items.isEmpty {
                throw KMAUpstreamError.truncatedPagination(
                    expectedTotal: total,
                    actualCount: accumulated.count
                )
            }
            currentPage += 1
        }

        if let total = expectedTotalCount, accumulated.count < total {
            throw KMAUpstreamError.truncatedPagination(expectedTotal: total, actualCount: accumulated.count)
        }

        return accumulated
    }

    private func validateHTTPStatus(http: HTTPURLResponse) throws {
        switch http.statusCode {
        case 200...299:
            return
        case 429:
            let retryAfter = Self.parseRetryAfterSeconds(from: http)
            throw KMAUpstreamError.rateLimited(retryAfterSeconds: retryAfter)
        case 401, 403:
            throw KMAUpstreamError.authOrConfigurationFailure(code: "HTTP_\(http.statusCode)", message: "Unauthorized")
        case 400, 404:
            throw KMAUpstreamError.unsupportedOrInvalidParameter(code: "HTTP_\(http.statusCode)", message: "Bad request")
        case 500...599:
            throw KMAUpstreamError.temporaryUpstreamFailure(code: "HTTP_\(http.statusCode)", message: "Upstream server error")
        default:
            throw KMAUpstreamError.temporaryUpstreamFailure(code: "HTTP_\(http.statusCode)", message: "Unexpected HTTP status")
        }
    }

    private static let httpDateFormatterLock = NSLock()
    nonisolated(unsafe) private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = KMACalendar.utcTimeZone
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    public static func parseRetryAfterSeconds(from response: HTTPURLResponse, now: Date = Date()) -> Int? {
        let headerValue = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let headerValue, !headerValue.isEmpty else { return nil }
        if let seconds = Int(headerValue), seconds >= 0 {
            return seconds
        }
        let parsedDate = httpDateFormatterLock.withLock {
            httpDateFormatter.date(from: headerValue)
        }
        if let retryDate = parsedDate {
            return max(0, Int(ceil(retryDate.timeIntervalSince(now))))
        }
        return nil
    }

    private func buildURL(
        baseURL: URL,
        operation: String,
        encodedServiceKey: String,
        pageNo: Int,
        numOfRows: Int,
        extraQuery: [(String, String)]
    ) throws -> URL {
        let endpoint = baseURL.appendingPathComponent(operation)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw KMAUpstreamError.unsupportedOrInvalidParameter(code: "INVALID_URL", message: "Invalid endpoint URL")
        }

        var parts = [
            "serviceKey=\(encodedServiceKey)",
            "pageNo=\(pageNo)",
            "numOfRows=\(numOfRows)",
            "dataType=JSON",
        ]

        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        for (name, value) in extraQuery {
            let safeName = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
            let safeVal = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            parts.append("\(safeName)=\(safeVal)")
        }

        components.percentEncodedQuery = parts.joined(separator: "&")
        guard let finalURL = components.url else {
            throw KMAUpstreamError.unsupportedOrInvalidParameter(code: "INVALID_URL", message: "Failed to build query URL")
        }
        return finalURL
    }
}

/// 게이트웨이 엔진: `(상품, 격자/지역코드, 발표회차)` 기준 캐시·진행 중 요청 병합·미등록 1회 직전 회차 되감기·정규화 수행
public actor KMAWeatherGatewayEngine {
    private struct SlotCacheKey: Hashable {
        let product: WeatherProduct
        let targetKey: String
        let baseDate: String
        let baseTime: String
    }

    private struct CachedSlotEntry {
        let expiresAt: Date
        let valueBox: any Sendable
    }

    private let upstreamClient: KMAUpstreamClient
    private let baseTimeCalculator: KMABaseTimeCalculator
    private let clock: any WeatherClock
    private let negativeNoDataCacheTTL: TimeInterval

    private var slotCache: [SlotCacheKey: CachedSlotEntry] = [:]
    private var negativeNoDataUntil: [SlotCacheKey: Date] = [:]
    private var inFlightTasks: [SlotCacheKey: Any] = [:]
    private var inFlightWaiters: [SlotCacheKey: Set<UUID>] = [:]
    private var inFlightCancellers: [SlotCacheKey: @Sendable () -> Void] = [:]

    public init(
        upstreamClient: KMAUpstreamClient,
        baseTimeCalculator: KMABaseTimeCalculator = KMABaseTimeCalculator(),
        clock: any WeatherClock = SystemWeatherClock(),
        negativeNoDataCacheTTL: TimeInterval = 45
    ) {
        self.upstreamClient = upstreamClient
        self.baseTimeCalculator = baseTimeCalculator
        self.clock = clock
        self.negativeNoDataCacheTTL = negativeNoDataCacheTTL
    }

    public func fetchNormalizedWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode? = nil,
        existingSnapshot: WeatherSnapshot? = nil
    ) async -> WeatherGatewayResponse {
        let now = clock.now
        let validatedRegion: MidTermRegionCode? = {
            if let midTermRegion, MidTermRegionCatalog.isApproved(regionCode: midTermRegion) {
                return midTermRegion
            }
            return MidTermRegionCatalog.regionCode(forExactGrid: grid)
        }()

        let reusableExisting: WeatherSnapshot? = {
            guard let existingSnapshot,
                  existingSnapshot.grid == grid,
                  existingSnapshot.containsMockData == upstreamClient.transport.isMockTransport else {
                return nil
            }
            return existingSnapshot
        }()

        let isMidTermFresh = reusableExisting.map {
            Self.hasFreshMidTerm(in: $0, region: validatedRegion, at: now, calculator: baseTimeCalculator)
        } ?? false

        let canRefreshNowcastOnly = reusableExisting.map {
            Self.hasFreshForecastsForNowcastOnlyRefresh(
                in: $0,
                isMidTermFresh: validatedRegion == nil || isMidTermFresh,
                at: now,
                calculator: baseTimeCalculator
            )
        } ?? false

        let gridKey = "\(grid.nx),\(grid.ny)"

        // 초단기예보·단기예보·중기예보가 모두 최신 회차이면 초단기실황 1건만 조회해 불필요한 중복 호출을 방지한다.
        if canRefreshNowcastOnly, let existing = reusableExisting {
            let nowcastOnlyOutcome = await fetchWithSingleRewind(
                product: .ultraShortNowcast,
                targetKey: gridKey,
                at: now,
                ttlSeconds: 15 * 60
            ) { [upstreamClient] slot in
                try await upstreamClient.fetchNowcast(grid: grid, slot: slot)
            }

            let snapshot = KMAWeatherNormalizer.normalizeNowcastOnly(
                nowcastResult: nowcastOnlyOutcome,
                existingSnapshot: existing,
                generatedAt: now
            )
            let etag = Self.computeETag(for: snapshot)
            return WeatherGatewayResponse(
                schemaVersion: WeatherSnapshot.currentSchemaVersion,
                snapshot: snapshot,
                etag: etag
            )
        }

        async let nowcastOutcome = fetchWithSingleRewind(
            product: .ultraShortNowcast,
            targetKey: gridKey,
            at: now,
            ttlSeconds: 15 * 60
        ) { [upstreamClient] slot in
            try await upstreamClient.fetchNowcast(grid: grid, slot: slot)
        }

        async let ultraOutcome = fetchWithSingleRewind(
            product: .ultraShortForecast,
            targetKey: gridKey,
            at: now,
            ttlSeconds: 30 * 60
        ) { [upstreamClient] slot in
            try await upstreamClient.fetchUltraShortForecast(grid: grid, slot: slot)
        }

        async let shortOutcome = fetchWithSingleRewind(
            product: .shortTermForecast,
            targetKey: gridKey,
            at: now,
            ttlSeconds: 2 * 3600
        ) { [upstreamClient] slot in
            try await upstreamClient.fetchShortTermForecast(grid: grid, slot: slot)
        }

        let midLandOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidLandRawItem>, KMAUpstreamError>?
        let midTempOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>?
        let midOutlookOutcome: Result<KMACollectedPayloads.TimedPayload<KMAMidOutlookRawItem>, KMAUpstreamError>?

        if let region = validatedRegion, !isMidTermFresh {
            async let landTask = fetchWithSingleRewind(
                product: .midTermLandForecast,
                targetKey: region.landRegId,
                at: now,
                ttlSeconds: 6 * 3600
            ) { [upstreamClient] slot in
                try await upstreamClient.fetchMidLandForecast(regId: region.landRegId, slot: slot)
            }

            async let tempTask: Result<KMACollectedPayloads.TimedPayload<KMAMidTemperatureRawItem>, KMAUpstreamError>? =
                region.hasTemperatureForecast ? fetchWithSingleRewind(
                    product: .midTermTemperatureForecast,
                    targetKey: region.temperatureRegId,
                    at: now,
                    ttlSeconds: 6 * 3600
                ) { [upstreamClient] slot in
                    try await upstreamClient.fetchMidTemperatureForecast(regId: region.temperatureRegId, slot: slot)
                } : nil

            async let outlookTask = fetchWithSingleRewind(
                product: .midTermOutlook,
                targetKey: region.outlookStationId,
                at: now,
                ttlSeconds: 6 * 3600
            ) { [upstreamClient] slot in
                try await upstreamClient.fetchMidOutlook(stnId: region.outlookStationId, slot: slot)
            }

            midLandOutcome = await landTask
            midTempOutcome = await tempTask
            midOutlookOutcome = await outlookTask
        } else {
            midLandOutcome = nil
            midTempOutcome = nil
            midOutlookOutcome = nil
        }

        let shortResult = await shortOutcome
        let today = KMACalendar.startOfDayKST(for: now)
        let cachedToday = reusableExisting?.daily.first(where: { $0.startOfDayKST == today })
        let shortTermSucceeded: Bool = {
            if case .success = shortResult { return true }
            return false
        }()
        let earlierShortTerm = await fetchMorningExtremaFallbackIfNeeded(
            shortResult: shortResult,
            grid: grid,
            gridKey: gridKey,
            today: today,
            cachedToday: cachedToday,
            at: now
        )

        let collected = await KMACollectedPayloads(
            grid: grid,
            midTermRegion: validatedRegion,
            generatedAt: now,
            nowcast: nowcastOutcome,
            ultraShortForecast: ultraOutcome,
            shortTermForecast: shortResult,
            midLandForecast: midLandOutcome,
            midTemperatureForecast: midTempOutcome,
            midOutlook: midOutlookOutcome
        )

        let normalized = KMAWeatherNormalizer.normalize(
            collected,
            cachedToday: shortTermSucceeded ? cachedToday : nil,
            earlierShortTerm: earlierShortTerm
        )
        let snapshot: WeatherSnapshot
        if isMidTermFresh, let existing = reusableExisting {
            snapshot = KMAWeatherNormalizer.preservingFreshMidTerm(into: normalized, from: existing)
        } else {
            snapshot = normalized
        }
        let etag = Self.computeETag(for: snapshot)
        return WeatherGatewayResponse(
            schemaVersion: WeatherSnapshot.currentSchemaVersion,
            snapshot: snapshot,
            etag: etag
        )
    }

    /// Reads one exact nowcast slot. Rewinding would attach another hour's data to a missing slot.
    func historicalNowcast(grid: GridCoordinate, slot: KMABaseSlot, at now: Date)
        async throws -> CurrentConditions? {
        let result = await fetchSlotCached(slot: slot, targetKey: "\(grid.nx),\(grid.ny)", at: now,
                                           ttlSeconds: 3600) { [upstreamClient] slot in
            try await upstreamClient.fetchNowcast(grid: grid, slot: slot)
        }
        return KMAWeatherNormalizer.historyObservation(from: try result.get())
    }

    func historicalShortForecast(grid: GridCoordinate, day: Date, missingTimes: Set<Date>, at now: Date)
        async -> (forecasts: [HourlyForecast], failure: KMAUpstreamError?) {
        // The last bulletin before midnight normally covers the first hour of the selected day.
        let slot = baseTimeCalculator.latestAvailableSlot(for: .shortTermForecast, at: day.addingTimeInterval(-1))
        let bounds = day..<KMACalendar.addingDaysKST(1, to: day)
        var collected: [HourlyForecast] = []
        var missing = missingTimes
        for bulletin in [slot, baseTimeCalculator.previousSlot(before: slot)] {
            if Task.isCancelled { break }
            let result = await fetchSlotCached(slot: bulletin, targetKey: "\(grid.nx),\(grid.ny)", at: now,
                                               ttlSeconds: 3600) { [upstreamClient] slot in
                try await upstreamClient.fetchShortTermForecast(grid: grid, slot: slot)
            }
            switch result {
            case .failure(.noData): continue
            case .failure(let error): return (collected, error)
            case .success(let payload):
                let forecasts = KMAWeatherNormalizer.historyForecasts(from: payload, within: bounds)
                collected += forecasts
                missing.subtract(forecasts.lazy.filter { $0.condition.sky != nil && $0.precipitationProbabilityPercent != nil }.map(\.validAt))
            }
            if missing.isEmpty { break }
        }
        return (collected, nil)
    }

    private func fetchMorningExtremaFallbackIfNeeded(
        shortResult: Result<KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>, KMAUpstreamError>,
        grid: GridCoordinate,
        gridKey: String,
        today: Date,
        cachedToday: DailyForecast?,
        at now: Date
    ) async -> KMACollectedPayloads.TimedPayload<[KMAForecastRawItem]>? {
        guard case .success(let latest) = shortResult,
              let morningSlot = baseTimeCalculator.availableMorningExtremaSlot(at: now),
              morningSlot.issuedAt < latest.slot.issuedAt,
              KMAWeatherNormalizer.needsEarlierDailyExtrema(latest, cachedToday: cachedToday, on: now) else {
            return nil
        }

        let fallback = await fetchSlotCached(
            slot: morningSlot,
            targetKey: gridKey,
            at: now,
            ttlSeconds: KMACalendar.addingDaysKST(1, to: today).timeIntervalSince(now)
        ) { [upstreamClient] slot in
            try await upstreamClient.fetchShortTermForecast(grid: grid, slot: slot)
        }
        return try? fallback.get()
    }

    private static func hasFreshMidTerm(
        in snapshot: WeatherSnapshot,
        region: MidTermRegionCode?,
        at now: Date,
        calculator: KMABaseTimeCalculator
    ) -> Bool {
        guard let region, snapshot.midTermRegion == region else {
            return false
        }
        let expectedLand = calculator.latestAvailableSlot(for: .midTermLandForecast, at: now).issuedAt
        let expectedTemp = calculator.latestAvailableSlot(for: .midTermTemperatureForecast, at: now).issuedAt
        let expectedOutlook = calculator.latestAvailableSlot(for: .midTermOutlook, at: now).issuedAt

        let allMidProvenances = snapshot.daily.flatMap(\.provenances)
        let latestLand = allMidProvenances.filter { $0.product == .midTermLandForecast }.map(\.issuedAt).max()
        let latestTemp = allMidProvenances.filter { $0.product == .midTermTemperatureForecast }.map(\.issuedAt).max()
        guard latestLand.map({ $0 >= expectedLand }) == true,
              !region.hasTemperatureForecast || latestTemp.map({ $0 >= expectedTemp }) == true else {
            return false
        }

        if let outlookIssued = snapshot.midTermOutlook?.provenance.issuedAt {
            return outlookIssued >= expectedOutlook
        }
        return false
    }

    private static func hasFreshForecastsForNowcastOnlyRefresh(
        in snapshot: WeatherSnapshot,
        isMidTermFresh: Bool,
        at now: Date,
        calculator: KMABaseTimeCalculator
    ) -> Bool {
        guard isMidTermFresh,
              snapshot.sectionStatuses.hourly == .available,
              snapshot.sectionStatuses.daily == .available,
              !snapshot.hourly.isEmpty,
              !snapshot.daily.isEmpty else {
            return false
        }

        let expectedUltra = calculator.latestAvailableSlot(for: .ultraShortForecast, at: now).issuedAt
        let expectedShort = calculator.latestAvailableSlot(for: .shortTermForecast, at: now).issuedAt

        guard let latestUltra = snapshot.hourly
            .filter({ $0.primaryProvenance.product == .ultraShortForecast })
            .map(\.primaryProvenance.issuedAt)
            .max(),
              let latestShort = snapshot.hourly
            .filter({ $0.primaryProvenance.product == .shortTermForecast })
            .map(\.primaryProvenance.issuedAt)
            .max() else {
            return false
        }

        return latestUltra >= expectedUltra && latestShort >= expectedShort
    }

    // MARK: - 회차 선택, 1회 되감기, 슬롯 캐시 및 중복 요청 합치기

    private func fetchWithSingleRewind<Value: Sendable>(
        product: WeatherProduct,
        targetKey: String,
        at referenceDate: Date,
        ttlSeconds: TimeInterval,
        operation: @escaping @Sendable (KMABaseSlot) async throws -> Value
    ) async -> Result<KMACollectedPayloads.TimedPayload<Value>, KMAUpstreamError> {
        let primarySlot = baseTimeCalculator.latestAvailableSlot(for: product, at: referenceDate)
        let primaryAttempt = await fetchSlotCached(
            slot: primarySlot,
            targetKey: targetKey,
            at: referenceDate,
            ttlSeconds: ttlSeconds,
            operation: operation
        )

        switch primaryAttempt {
        case .success(let payload):
            return .success(payload)
        case .failure(let error):
            // 최신 회차 미등록(`NO_DATA`)인 경우에만 직전 회차를 정확히 1회 조회한다.
            // 인증·설정 장애나 호출량 제한(`rateLimited`)에서는 회차를 되감지 않는다.
            guard error.allowsSlotRewind else {
                return .failure(error)
            }
            let fallbackSlot = baseTimeCalculator.previousSlot(before: primarySlot)
            if [.midTermLandForecast, .midTermTemperatureForecast, .midTermOutlook].contains(product),
               referenceDate.timeIntervalSince(fallbackSlot.issuedAt) > 24 * 3600 {
                return .failure(error)
            }
            return await fetchSlotCached(
                slot: fallbackSlot,
                targetKey: targetKey,
                at: referenceDate,
                ttlSeconds: ttlSeconds,
                operation: operation
            )
        }
    }

    private func fetchSlotCached<Value: Sendable>(
        slot: KMABaseSlot,
        targetKey: String,
        at referenceDate: Date,
        ttlSeconds: TimeInterval,
        operation: @escaping @Sendable (KMABaseSlot) async throws -> Value
    ) async -> Result<KMACollectedPayloads.TimedPayload<Value>, KMAUpstreamError> {
        let key = SlotCacheKey(
            product: slot.product,
            targetKey: targetKey,
            baseDate: slot.baseDate,
            baseTime: slot.baseTime
        )

        if let cached = slotCache[key],
           cached.expiresAt > referenceDate,
           let typed = cached.valueBox as? KMACollectedPayloads.TimedPayload<Value> {
            return .success(typed)
        }

        if let noDataExpiry = negativeNoDataUntil[key], noDataExpiry > referenceDate {
            return .failure(.noData)
        }

        if let existingTask = inFlightTasks[key] as? Task<Result<KMACollectedPayloads.TimedPayload<Value>, KMAUpstreamError>, Never> {
            let waiterID = UUID()
            inFlightWaiters[key, default: []].insert(waiterID)
            return await withTaskCancellationHandler {
                let result = await existingTask.value
                removeSlotWaiter(waiterID, for: key)
                return result
            } onCancel: {
                Task { await self.cancelSlotWaiterIfOrphaned(waiterID, for: key) }
            }
        }

        let isMock = upstreamClient.transport.isMockTransport
        let clockRef = clock
        let task = Task<Result<KMACollectedPayloads.TimedPayload<Value>, KMAUpstreamError>, Never> {
            do {
                try Task.checkCancellation()
                let value = try await operation(slot)
                let fetchedAt = clockRef.now
                return .success(KMACollectedPayloads.TimedPayload(
                    slot: slot,
                    fetchedAt: fetchedAt,
                    isMockData: isMock,
                    value: value
                ))
            } catch is CancellationError {
                return .failure(.timeout)
            } catch let kmaError as KMAUpstreamError {
                return .failure(kmaError)
            } catch {
                return .failure(.temporaryUpstreamFailure(code: "UNKNOWN", message: "Unexpected error"))
            }
        }

        let waiterID = UUID()
        inFlightTasks[key] = task
        inFlightWaiters[key] = [waiterID]
        inFlightCancellers[key] = { task.cancel() }

        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { await self.cancelSlotWaiterIfOrphaned(waiterID, for: key) }
        }

        removeSlotWaiter(waiterID, for: key)
        inFlightTasks[key] = nil
        inFlightWaiters[key] = nil
        inFlightCancellers[key] = nil

        switch outcome {
        case .success(let payload):
            negativeNoDataUntil[key] = nil
            slotCache[key] = CachedSlotEntry(
                expiresAt: clock.now.addingTimeInterval(ttlSeconds),
                valueBox: payload
            )
        case .failure(let error):
            // 최신 회차 미등록(`noData`)만 짧게 캐시하고, 인증 실패·취소 등은 정상 자료처럼 캐시하지 않는다.
            if case .noData = error {
                negativeNoDataUntil[key] = clock.now.addingTimeInterval(negativeNoDataCacheTTL)
            }
        }

        return outcome
    }

    private func removeSlotWaiter(_ waiterID: UUID, for key: SlotCacheKey) {
        inFlightWaiters[key]?.remove(waiterID)
    }

    private func cancelSlotWaiterIfOrphaned(_ waiterID: UUID, for key: SlotCacheKey) {
        inFlightWaiters[key]?.remove(waiterID)
        if inFlightWaiters[key]?.isEmpty == true {
            inFlightCancellers[key]?()
            inFlightTasks[key] = nil
            inFlightWaiters[key] = nil
            inFlightCancellers[key] = nil
        }
    }

    private static func computeETag(for snapshot: WeatherSnapshot) -> String? {
        guard let encoded = try? KMAJSONCoding.makeEncoder().encode(snapshot) else {
            return nil
        }
        let digest = SHA256.hash(data: encoded)
        let prefixHex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "\"v\(snapshot.schemaVersion)-\(prefixHex)\""
    }
}

enum KMAPortalAPI: String, CaseIterable, Identifiable, Codable, Sendable {
    case short, mid, warnings

    var id: Self { self }
    var title: String {
        switch self {
        case .short: "단기예보"
        case .mid: "중기예보"
        case .warnings: "기상특보"
        }
    }

    var portalURL: URL {
        let id = switch self {
        case .short: "15084084"
        case .mid: "15059468"
        case .warnings: "15000415"
        }
        return URL(string: "https://www.data.go.kr/data/\(id)/openapi.do")!
    }
}

enum KMAConnectionStatus: String, Codable, Sendable {
    case unset, checking, connected, invalidKey, forbidden, rateLimited, serverError, offline

    var title: String {
        switch self {
        case .unset: "미설정"
        case .checking: "연결 확인 중"
        case .connected: "연결 성공"
        case .invalidKey: "인증 실패"
        case .forbidden: "API 활용 권한 없음"
        case .rateLimited: "호출량 초과"
        case .serverError: "일시적인 서버 오류"
        case .offline: "네트워크 연결 실패"
        }
    }

    init(error: Error) {
        guard let error = error as? KMAUpstreamError else {
            self = .serverError
            return
        }
        switch error {
        case .authOrConfigurationFailure(let code, _):
            self = ["20", "21", "HTTP_403"].contains(code) ? .forbidden : .invalidKey
        case .networkUnavailable, .timeout:
            self = .offline
        case .rateLimited:
            self = .rateLimited
        default:
            self = .serverError
        }
    }
}

struct KMAConnectionReport: Codable, Sendable {
    let checkedAt: Date
    let statuses: [KMAPortalAPI: KMAConnectionStatus]
}

struct KMAConnectionValidator: Sendable {
    let client: KMAUpstreamClient
    var calculator = KMABaseTimeCalculator()

    func check(at now: Date) async -> KMAConnectionReport {
        async let short = checkShort(at: now)
        async let mid = checkMid(at: now)
        async let warnings = checkWarnings(at: now)
        return await KMAConnectionReport(checkedAt: now, statuses: [
            .short: short, .mid: mid, .warnings: warnings,
        ])
    }

    private func checkShort(at now: Date) async -> KMAConnectionStatus {
        let grid = DomesticLocationCatalog.defaultLocation.grid
        let slot = calculator.latestAvailableSlot(for: .shortTermForecast, at: now)
        do {
            let rows: [KMAForecastRawItem]
            do {
                rows = try await client.fetchShortTermForecast(grid: grid, slot: slot)
            } catch KMAUpstreamError.noData {
                rows = try await client.fetchShortTermForecast(grid: grid, slot: calculator.previousSlot(before: slot))
            }
            return rows.isEmpty ? .serverError : .connected
        } catch {
            return KMAConnectionStatus(error: error)
        }
    }

    private func checkMid(at now: Date) async -> KMAConnectionStatus {
        let slot = calculator.latestAvailableSlot(for: .midTermLandForecast, at: now)
        do {
            _ = try await client.fetchMidLandForecast(regId: "11B00000", slot: slot)
            return .connected
        } catch KMAUpstreamError.noData {
            return .connected
        } catch {
            return KMAConnectionStatus(error: error)
        }
    }

    private func checkWarnings(at now: Date) async -> KMAConnectionStatus {
        do {
            _ = try await client.fetchWarningBulletins(at: now)
            return .connected
        } catch KMAUpstreamError.noData {
            return .connected
        } catch {
            return KMAConnectionStatus(error: error)
        }
    }
}
