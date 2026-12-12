import Foundation

/// 앱·위젯 데이터 서비스 계층 오류 타입
public enum WeatherServiceError: Error, Equatable, Sendable {
    case networkUnavailable
    case timeout
    case rateLimited(retryAfterSeconds: Int?)
    case authOrConfigurationFailure
    case unsupportedGrid(GridCoordinate)
    case noData
    case temporaryServerFailure(statusCode: Int?)
    case invalidResponse(String)

    public var isTransientRetryable: Bool {
        switch self {
        case .timeout, .temporaryServerFailure:
            return true
        case .networkUnavailable, .rateLimited, .authOrConfigurationFailure,
             .unsupportedGrid, .noData, .invalidResponse:
            return false
        }
    }

    public var failureKind: WeatherFailureKind {
        switch self {
        case .networkUnavailable:
            return .networkUnavailable
        case .timeout:
            return .timeout
        case .rateLimited(let retryAfter):
            return .rateLimited(retryAfterSeconds: retryAfter)
        case .authOrConfigurationFailure:
            return .authOrConfigurationFailure
        case .unsupportedGrid:
            return .unsupportedGrid
        case .noData:
            return .noData
        case .temporaryServerFailure:
            return .temporaryUpstreamFailure
        case .invalidResponse:
            return .invalidResponse
        }
    }
}

/// 조건부 요청(`If-None-Match`)을 포함한 게이트웨이 조회 결과
public enum WeatherFetchOutcome: Sendable, Equatable {
    case updated(WeatherGatewayResponse)
    case notModified
}

/// 게이트웨이 조회 추상화 (공개 HTTPS 게이트웨이 및 로컬/Mock 게이트웨이 공통)
public protocol WeatherGatewayFetching: Sendable {
    func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?
    ) async throws -> WeatherFetchOutcome

    func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?,
        existingSnapshot: WeatherSnapshot?
    ) async throws -> WeatherFetchOutcome
}

public extension WeatherGatewayFetching {
    func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?,
        existingSnapshot: WeatherSnapshot?
    ) async throws -> WeatherFetchOutcome {
        try await fetchWeather(
            grid: grid,
            midTermRegion: midTermRegion,
            ifNoneMatch: etag
        )
    }
}

/// 일시적 오류에 대한 제한적 지수 백오프 + 지터 재시도 정책
public struct WeatherRetryPolicy: Sendable {
    public let maxRetryCount: Int
    public let baseDelaySeconds: TimeInterval
    public let maxDelaySeconds: TimeInterval
    public let jitterProvider: @Sendable () -> Double
    public let sleepHandler: @Sendable (TimeInterval) async throws -> Void

    public init(
        maxRetryCount: Int = 2,
        baseDelaySeconds: TimeInterval = 0.5,
        maxDelaySeconds: TimeInterval = 4.0,
        jitterProvider: @escaping @Sendable () -> Double = { Double.random(in: 0.85...1.15) },
        sleepHandler: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            let nanos = UInt64(max(0, seconds) * 1_000_000_000)
            try await Task.sleep(nanoseconds: nanos)
        }
    ) {
        self.maxRetryCount = max(0, maxRetryCount)
        self.baseDelaySeconds = max(0, baseDelaySeconds)
        self.maxDelaySeconds = max(baseDelaySeconds, maxDelaySeconds)
        self.jitterProvider = jitterProvider
        self.sleepHandler = sleepHandler
    }

    public static let standard = WeatherRetryPolicy()

    public func delaySeconds(forRetryAttempt retryIndex: Int) -> TimeInterval {
        let exp = pow(2.0, Double(max(0, retryIndex))) * baseDelaySeconds
        let bounded = min(exp, maxDelaySeconds)
        return bounded * max(0.1, jitterProvider())
    }
}

/// 클라이언트용 HTTPS 전송 추상화
public protocol GatewayHTTPTransport: Sendable {
    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionGatewayHTTPTransport: GatewayHTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw WeatherServiceError.invalidResponse("Non-HTTP gateway response")
            }
            return (data, http)
        } catch let error as WeatherServiceError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError {
            switch urlError.code {
            case .cancelled:
                throw CancellationError()
            case .timedOut:
                throw WeatherServiceError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed:
                throw WeatherServiceError.networkUnavailable
            default:
                throw WeatherServiceError.temporaryServerFailure(statusCode: nil)
            }
        } catch {
            throw WeatherServiceError.temporaryServerFailure(statusCode: nil)
        }
    }
}

/// 외부 배포형 게이트웨이 서버(`GET /v1/weather?nx=…&ny=…`) 연동 옵션을 위한 HTTP 클라이언트.
/// 기본 프로덕션 경로(`.directKMA`)는 `EmbeddedGatewayWeatherClient`를 사용하며,
/// 향후 별도 서버형 게이트웨이를 연결할 때만 이 클라이언트를 사용한다(클라이언트 내부에 서비스 키 미포함).
public struct GatewayHTTPWeatherClient: WeatherGatewayFetching {
    public let gatewayBaseURL: URL
    public let transport: any GatewayHTTPTransport
    public let retryPolicy: WeatherRetryPolicy
    public let requestTimeoutSeconds: TimeInterval

    public init(
        gatewayBaseURL: URL,
        transport: any GatewayHTTPTransport = URLSessionGatewayHTTPTransport(),
        retryPolicy: WeatherRetryPolicy = .standard,
        requestTimeoutSeconds: TimeInterval = 12
    ) {
        self.gatewayBaseURL = gatewayBaseURL
        self.transport = transport
        self.retryPolicy = retryPolicy
        self.requestTimeoutSeconds = requestTimeoutSeconds
    }

    public func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?
    ) async throws -> WeatherFetchOutcome {
        let request = try makeRequest(grid: grid, midTermRegion: midTermRegion, etag: etag)

        var attempt = 0
        while true {
            try Task.checkCancellation()
            do {
                return try await executeOnce(request: request, expectedGrid: grid)
            } catch is CancellationError {
                throw CancellationError()
            } catch let serviceError as WeatherServiceError {
                if serviceError.isTransientRetryable && attempt < retryPolicy.maxRetryCount {
                    let wait = retryPolicy.delaySeconds(forRetryAttempt: attempt)
                    attempt += 1
                    try await retryPolicy.sleepHandler(wait)
                    continue
                }
                throw serviceError
            }
        }
    }

    private func makeRequest(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        etag: String?
    ) throws -> URLRequest {
        let endpoint = gatewayBaseURL.appendingPathComponent("v1").appendingPathComponent("weather")
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw WeatherServiceError.authOrConfigurationFailure
        }

        // 공개 배포 게이트웨이는 HTTPS만 허용 (로컬호스트 테스트 예외)
        if let scheme = components.scheme?.lowercased(), scheme != "https" {
            let host = components.host?.lowercased() ?? ""
            if host != "localhost" && host != "127.0.0.1" {
                throw WeatherServiceError.authOrConfigurationFailure
            }
        }

        var queryItems = [
            URLQueryItem(name: "nx", value: String(grid.nx)),
            URLQueryItem(name: "ny", value: String(grid.ny)),
        ]

        if let midTermRegion, MidTermRegionCatalog.isApproved(regionCode: midTermRegion) {
            queryItems.append(URLQueryItem(name: "landRegId", value: midTermRegion.landRegId))
            queryItems.append(URLQueryItem(name: "taRegId", value: midTermRegion.temperatureRegId))
            queryItems.append(URLQueryItem(name: "stnId", value: midTermRegion.outlookStationId))
        }

        components.queryItems = queryItems
        guard let url = components.url else {
            throw WeatherServiceError.authOrConfigurationFailure
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = requestTimeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        return request
    }

    private func executeOnce(request: URLRequest, expectedGrid: GridCoordinate) async throws -> WeatherFetchOutcome {
        let (data, http) = try await transport.perform(request)

        switch http.statusCode {
        case 304:
            return .notModified
        case 200:
            break
        case 429:
            let retryAfter = KMAUpstreamClient.parseRetryAfterSeconds(from: http)
            throw WeatherServiceError.rateLimited(retryAfterSeconds: retryAfter)
        case 401, 403:
            throw WeatherServiceError.authOrConfigurationFailure
        case 404, 422:
            throw WeatherServiceError.unsupportedGrid(expectedGrid)
        case 400:
            throw WeatherServiceError.invalidResponse("Bad gateway request")
        case 500...599:
            throw WeatherServiceError.temporaryServerFailure(statusCode: http.statusCode)
        default:
            throw WeatherServiceError.temporaryServerFailure(statusCode: http.statusCode)
        }

        let decoded: WeatherGatewayResponse
        do {
            decoded = try KMAJSONCoding.makeDecoder().decode(WeatherGatewayResponse.self, from: data)
        } catch {
            throw WeatherServiceError.invalidResponse("Gateway JSON decode failed")
        }

        guard decoded.schemaVersion == WeatherSnapshot.currentSchemaVersion,
              decoded.snapshot.schemaVersion == WeatherSnapshot.currentSchemaVersion else {
            throw WeatherServiceError.invalidResponse("Incompatible gateway schemaVersion")
        }
        guard decoded.snapshot.grid == expectedGrid else {
            throw WeatherServiceError.invalidResponse("Gateway grid mismatch")
        }

        let headerETag = http.value(forHTTPHeaderField: "ETag")
        let responseWithETag = WeatherGatewayResponse(
            schemaVersion: decoded.schemaVersion,
            snapshot: decoded.snapshot,
            etag: headerETag ?? decoded.etag
        )
        return .updated(responseWithETag)
    }
}

/// 기기 내장 `KMAWeatherGatewayEngine`을 직접 구동하는 기본 프로덕션(및 Mock 픽스처) 어댑터.
/// 앱과 위젯 모두 동일한 정규화·병합·부분 갱신(`existingSnapshot`) 파이프라인을 실행한다.
public struct EmbeddedGatewayWeatherClient: WeatherGatewayFetching {
    private let engine: KMAWeatherGatewayEngine

    public init(engine: KMAWeatherGatewayEngine) {
        self.engine = engine
    }

    func historicalNowcast(grid: GridCoordinate, slot: KMABaseSlot, at now: Date) async throws -> CurrentConditions? {
        try await engine.historicalNowcast(grid: grid, slot: slot, at: now)
    }

    func historicalShortForecast(grid: GridCoordinate, day: Date, missingTimes: Set<Date>, at now: Date)
        async -> (forecasts: [HourlyForecast], failure: KMAUpstreamError?) {
        await engine.historicalShortForecast(grid: grid, day: day, missingTimes: missingTimes, at: now)
    }

    public func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?
    ) async throws -> WeatherFetchOutcome {
        try await fetchWeather(
            grid: grid,
            midTermRegion: midTermRegion,
            ifNoneMatch: etag,
            existingSnapshot: nil
        )
    }

    public func fetchWeather(
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        ifNoneMatch etag: String?,
        existingSnapshot: WeatherSnapshot?
    ) async throws -> WeatherFetchOutcome {
        let response = await engine.fetchNormalizedWeather(
            grid: grid,
            midTermRegion: midTermRegion,
            existingSnapshot: existingSnapshot
        )
        let snap = response.snapshot

        // 모든 핵심 섹션이 완전히 실패한 경우 상위 저장소가 캐시 폴백 또는 명시적 오류를 처리하도록 변환
        if snap.current == nil && snap.hourly.isEmpty && snap.daily.isEmpty {
            throw Self.primaryError(from: snap.sectionStatuses, grid: grid)
        }

        if let etag, let newETag = response.etag, etag == newETag {
            return .notModified
        }
        return .updated(response)
    }

    private static func primaryError(from statuses: WeatherSectionStatuses, grid: GridCoordinate) -> WeatherServiceError {
        let kinds: [WeatherFailureKind] = [statuses.current, statuses.hourly, statuses.daily].compactMap { status in
            if case .unavailable(let reason) = status { return reason }
            return nil
        }

        if let rateLimit = kinds.first(where: { if case .rateLimited = $0 { return true }; return false }),
           case .rateLimited(let seconds) = rateLimit {
            return .rateLimited(retryAfterSeconds: seconds)
        }
        if kinds.contains(.authOrConfigurationFailure) {
            return .authOrConfigurationFailure
        }
        if kinds.contains(.networkUnavailable) {
            return .networkUnavailable
        }
        if kinds.contains(.timeout) {
            return .timeout
        }
        if kinds.contains(.unsupportedGrid) {
            return .unsupportedGrid(grid)
        }
        if kinds.contains(.temporaryUpstreamFailure) {
            return .temporaryServerFailure(statusCode: nil)
        }
        if kinds.contains(.invalidResponse) {
            return .invalidResponse("Invalid upstream payload")
        }
        return .noData
    }
}
