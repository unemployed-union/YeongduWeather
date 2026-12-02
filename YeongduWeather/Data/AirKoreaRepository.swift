import CryptoKit
import Foundation

enum AirKoreaKeySource: String, CaseIterable, Sendable, Identifiable {
    case shared, separate
    var id: Self { self }
    var title: String { self == .shared ? "기존 공공데이터포털 키" : "별도 에어코리아 키" }

    var credential: KMAKeychainStore {
        switch self {
        case .shared: KMAKeychainStore()
        case .separate: KMAKeychainStore(service: "xyz.yeongdu.yeongduweather.airkorea")
        }
    }
}

struct AirKoreaConfiguration: Hashable, Sendable {
    var enabled: Bool
    var keySource: AirKoreaKeySource

    static func load() -> Self {
        let defaults = UserDefaults.standard
        return Self(enabled: defaults.bool(forKey: "airKoreaEnabled"),
                    keySource: AirKoreaKeySource(rawValue: defaults.string(forKey: "airKoreaKeySource") ?? "") ?? .shared)
    }

    func save() {
        UserDefaults.standard.set(enabled, forKey: "airKoreaEnabled")
        UserDefaults.standard.set(keySource.rawValue, forKey: "airKoreaKeySource")
    }
}

enum AirKoreaIssue: Error, Equatable, Sendable {
    case missingKey, denied, quota, noData, unavailable

    init(_ error: any Error) {
        switch error {
        case KMACredentialError.missingServiceKey, KMACredentialError.emptyServiceKey: self = .missingKey
        case KMAUpstreamError.authOrConfigurationFailure: self = .denied
        case KMAUpstreamError.rateLimited: self = .quota
        case KMAUpstreamError.noData: self = .noData
        default: self = .unavailable
        }
    }

    var message: String {
        switch self {
        case .missingKey: "설정에서 에어코리아 인증키를 등록해 주세요."
        case .denied: "인증키와 공공데이터포털의 에어코리아 활용 승인을 확인해 주세요."
        case .quota: "에어코리아 API 호출 한도를 초과했습니다."
        case .noData: "가까운 측정소의 유효한 자료가 없습니다."
        case .unavailable: "에어코리아에 연결할 수 없습니다."
        }
    }
}

struct AirQualitySnapshot: Sendable {
    let match: AirQualityStationMatch
    let readings: [AirQualityReading]
    let evaluatedAt: Date

    var recent: [AirQualityReading] {
        readings.filter { $0.id > evaluatedAt.addingTimeInterval(-86_400) && $0.id <= evaluatedAt }
    }
    var latest: AirQualityReading? { readings.last { $0.id <= evaluatedAt } }
    var isStale: Bool { latest.map { evaluatedAt.timeIntervalSince($0.id) > 90 * 60 } ?? true }
    var current: AirQualityReading? {
        latest.flatMap { evaluatedAt.timeIntervalSince($0.id) <= 6 * 3600 ? $0 : nil }
    }
}

struct AirQualityResult: Sendable {
    var snapshot: AirQualitySnapshot?
    var issue: AirKoreaIssue?
}

actor AirKoreaRepository {
    static let shared = AirKoreaRepository()

    private let clock: any WeatherClock
    private let catalog: AirKoreaCache<[AirQualityStation]>
    private let histories: AirKoreaCache<[AirQualityReading]>
    private let predictions: AirKoreaCache<[AirQualityForecast]>
    private let providerOverride: (any AirKoreaProviding)?

    private struct Mapping {
        let checkedAt: Date
        let matches: [AirQualityStationMatch]
    }
    private var mappings: [AirQualityLocation: Mapping] = [:]

    init(root: URL? = nil, clock: any WeatherClock = SystemWeatherClock(), provider: (any AirKoreaProviding)? = nil) {
        let base = AppGroupJSONFileIO.resolveBaseDirectoryURL(rootDirectoryURL: root,
            appGroupIdentifier: nil, fallbackSearchPath: .cachesDirectory)
            .appendingPathComponent("AirKorea/v1", isDirectory: true)
        self.clock = clock
        self.providerOverride = provider
        catalog = AirKoreaCache(directory: base.appendingPathComponent("Stations"))
        histories = AirKoreaCache(directory: base.appendingPathComponent("Observations"))
        predictions = AirKoreaCache(directory: base.appendingPathComponent("Forecasts"))
    }

    func resetFailures(for source: AirKoreaKeySource) async {
        await catalog.resetFailures(for: source)
        await histories.resetFailures(for: source)
        await predictions.resetFailures(for: source)
    }

    private func provider(for configuration: AirKoreaConfiguration) -> any AirKoreaProviding {
        providerOverride ?? AirKoreaProvider(credentials: configuration.keySource.credential)
    }

    func cached(for target: AirQualityLocation) async -> AirQualitySnapshot? {
        let now = clock.now
        guard let stations = await catalog.cached("national") else { return nil }
        var fallback: AirQualitySnapshot?
        for match in matches(for: target, stations: stations, at: now).prefix(3) {
            guard let values = await histories.cached(match.station.name) else { continue }
            let snapshot = AirQualitySnapshot(match: match, readings: values, evaluatedAt: now)
            if !snapshot.isStale { return snapshot }
            if fallback == nil { fallback = snapshot }
        }
        return fallback
    }

    func airQuality(for target: AirQualityLocation, configuration: AirKoreaConfiguration) async -> AirQualityResult {
        guard configuration.enabled, !Task.isCancelled else { return AirQualityResult() }
        let now = clock.now
        if providerOverride == nil {
            do { _ = try configuration.keySource.credential.serviceKey() }
            catch { return AirQualityResult(snapshot: await cached(for: target), issue: AirKoreaIssue(error)) }
        }
        let provider = provider(for: configuration)
        let stationList = await catalog.load("national", now: now, lifetime: 7 * 86_400,
                                            keySource: configuration.keySource) { try await provider.stations() }
        guard let stations = stationList.value else { return AirQualityResult(issue: stationList.issue ?? .noData) }
        var fallback = AirQualityResult(issue: stationList.issue)
        for match in matches(for: target, stations: stations, at: now).prefix(3) {
            guard !Task.isCancelled else { return fallback }
            let history = await histories.load(match.station.name, now: now, lifetime: 3600,
                                               keySource: configuration.keySource) {
                let values = try await provider.observations(station: match.station)
                guard !values.isEmpty else { throw KMAUpstreamError.noData }
                return values
            }
            if let values = history.value {
                let snapshot = AirQualitySnapshot(match: match, readings: values, evaluatedAt: now)
                if !snapshot.isStale {
                    return AirQualityResult(snapshot: snapshot, issue: history.issue ?? stationList.issue)
                }
                if fallback.snapshot == nil { fallback.snapshot = snapshot }
            }
            fallback.issue = history.issue ?? fallback.issue
            if history.issue == .missingKey || history.issue == .denied || history.issue == .quota || history.issue == .unavailable { break }
        }
        if fallback.snapshot == nil { fallback.snapshot = await cached(for: target) }
        if fallback.snapshot?.current == nil {
            fallback.issue = fallback.issue ?? .noData
        }
        return fallback
    }

    func cachedForecast(for pollutant: AirPollutant) async -> [AirQualityForecast] {
        let daily = await predictions.cached(pollutant.rawValue) ?? []
        let weekly = pollutant == .pm25 ? await predictions.cached("PM25-week") ?? [] : []
        return Self.visibleForecasts(daily + weekly, now: clock.now)
    }

    func forecast(for pollutant: AirPollutant, configuration: AirKoreaConfiguration) async -> [AirQualityForecast] {
        guard configuration.enabled, !Task.isCancelled else { return [] }
        let now = clock.now
        let start = KMACalendar.startOfDayKST(for: now)
        let provider = provider(for: configuration)
        let daily = await predictions.load(pollutant.rawValue, now: now, lifetime: 3 * 3600,
                                           keySource: configuration.keySource) {
            let today = try await Self.dailyForecasts(provider, pollutant: pollutant, date: start)
            if today.contains(where: { $0.id == start }) { return today }
            let yesterday = try await Self.dailyForecasts(provider, pollutant: pollutant,
                                                          date: KMACalendar.addingDaysKST(-1, to: start))
            guard !today.isEmpty || !yesterday.isEmpty else { throw KMAUpstreamError.noData }
            return yesterday + today
        }
        var forecasts = daily.value ?? []
        if pollutant == .pm25 && daily.issue == nil && !Task.isCancelled {
            let weekly = await predictions.load("PM25-week", now: now, lifetime: 6 * 3600,
                                                keySource: configuration.keySource) {
                let values = try await provider.forecasts(pollutant: .pm25, date: start, weekly: true)
                guard !values.isEmpty else { throw KMAUpstreamError.noData }
                return values
            }
            forecasts += weekly.value ?? []
        }
        return Self.visibleForecasts(forecasts, now: now)
    }

    private static func visibleForecasts(_ forecasts: [AirQualityForecast], now: Date) -> [AirQualityForecast] {
        let start = KMACalendar.startOfDayKST(for: now)
        return forecasts.filter { $0.id >= start && $0.issuedAt <= now }.sorted {
            ($0.id, $0.isWeekly ? 1 : 0, -$0.issuedAt.timeIntervalSinceReferenceDate)
            < ($1.id, $1.isWeekly ? 1 : 0, -$1.issuedAt.timeIntervalSinceReferenceDate)
        }
    }

    private static func dailyForecasts(_ provider: any AirKoreaProviding, pollutant: AirPollutant, date: Date) async throws -> [AirQualityForecast] {
        do { return try await provider.forecasts(pollutant: pollutant, date: date, weekly: false) }
        catch KMAUpstreamError.noData { return [] }
    }

    private func matches(for target: AirQualityLocation, stations: [AirQualityStation], at now: Date) -> [AirQualityStationMatch] {
        if let mapping = mappings[target], now.timeIntervalSince(mapping.checkedAt) < 3600 {
            return mapping.matches
        }
        let point = target.coordinate ?? DomesticLocationCatalog.representativeCoordinate(for: target.location.id)
            ?? (try? KMAGridConverter.coordinate(for: target.location.grid))
        let matches = point.map { AirKoreaRegion.rank(stations, near: $0, province: target.province) } ?? []
        if mappings.count >= 24 { mappings.removeAll(keepingCapacity: true) }
        mappings[target] = Mapping(checkedAt: now, matches: matches)
        return matches
    }
}

/// Each resource has independent freshness and shares the established atomic JSON file I/O.
private actor AirKoreaCache<Value: Codable & Sendable> {
    struct Entry: Codable, Sendable {
        let savedAt: Date
        let value: Value
    }

    struct LoadResult: Sendable {
        var value: Value?
        var issue: AirKoreaIssue?
    }

    private struct Request: Hashable {
        let id: String
        let keySource: AirKoreaKeySource
    }

    private struct Flight {
        let id: UUID
        let task: Task<Value, Error>
        var waiters: Set<UUID>
    }

    private let directory: URL
    private var memory: [String: Entry] = [:]
    private var inFlight: [Request: Flight] = [:]
    private var retry: [Request: (until: Date, issue: AirKoreaIssue)] = [:]
    private var quotaUntil: [AirKoreaKeySource: Date] = [:]

    init(directory: URL) { self.directory = directory }

    private func file(for id: String) -> URL {
        let hash = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hash + ".json")
    }

    private func entry(_ id: String) -> Entry? {
        if let item = memory[id] { return item }
        let item = AppGroupJSONFileIO.decodeIfPresent(Entry.self, from: file(for: id))
        memory[id] = item
        return item
    }

    func resetFailures(for source: AirKoreaKeySource) {
        retry = retry.filter { $0.key.keySource != source }
        quotaUntil[source] = nil
    }

    func cached(_ id: String) -> Value? { entry(id)?.value }

    func load(_ id: String, now: Date, lifetime: TimeInterval, keySource: AirKoreaKeySource,
              operation: @escaping @Sendable () async throws -> Value) async -> LoadResult {
        let saved = entry(id)
        if let saved, now.timeIntervalSince(saved.savedAt) < lifetime { return LoadResult(value: saved.value) }
        if let until = quotaUntil[keySource], now < until { return LoadResult(value: saved?.value, issue: .quota) }
        let request = Request(id: id, keySource: keySource)
        if let pause = retry[request], now < pause.until { return LoadResult(value: saved?.value, issue: pause.issue) }
        if Task.isCancelled { return LoadResult(value: saved?.value) }

        let waiter = UUID()
        var flight = inFlight[request] ?? Flight(id: UUID(), task: Task { try await operation() }, waiters: [])
        flight.waiters.insert(waiter)
        inFlight[request] = flight
        let flightID = flight.id

        return await withTaskCancellationHandler {
            let result = await flight.task.result
            if inFlight[request]?.id == flightID {
                inFlight[request] = nil
                switch result {
                case .success(let value):
                    let item = Entry(savedAt: now, value: value)
                    memory[id] = item
                    retry[request] = nil
                    try? AppGroupJSONFileIO.writeAtomically(item, to: file(for: id), tempPrefix: "air")
                case .failure(let error) where !(error is CancellationError):
                    let issue = AirKoreaIssue(error)
                    retry[request] = (now.addingTimeInterval(300), issue)
                    if case KMAUpstreamError.rateLimited(let seconds) = error {
                        quotaUntil[keySource] = now.addingTimeInterval(Double(seconds ?? 3600))
                    }
                case .failure: break
                }
            }
            switch result {
            case .success(let value): return LoadResult(value: value)
            case .failure(let error):
                return LoadResult(value: entry(id)?.value, issue: error is CancellationError ? nil : AirKoreaIssue(error))
            }
        } onCancel: {
            Task { await self.cancel(waiter, request: request, flightID: flightID) }
        }
    }

    private func cancel(_ waiter: UUID, request: Request, flightID: UUID) {
        guard var flight = inFlight[request], flight.id == flightID else { return }
        flight.waiters.remove(waiter)
        if flight.waiters.isEmpty {
            flight.task.cancel()
            inFlight[request] = nil
        } else {
            inFlight[request] = flight
        }
    }
}
