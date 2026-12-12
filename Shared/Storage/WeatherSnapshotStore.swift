import Foundation

/// App Group 컨테이너 경로 해석과 첫 잠금 해제 이후 접근 가능한 원자적 JSON 파일 교체를 공통 수행한다.
enum AppGroupJSONFileIO {
    static func resolveBaseDirectoryURL(
        rootDirectoryURL: URL?,
        appGroupIdentifier: String?,
        fallbackSearchPath: FileManager.SearchPathDirectory
    ) -> URL {
        if let rootDirectoryURL {
            return rootDirectoryURL
        }
        if let appGroupIdentifier,
           let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            return groupURL
        }
        return FileManager.default.urls(for: fallbackSearchPath, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }

    static func decodeIfPresent<Value: Decodable>(_ type: Value.Type, from fileURL: URL) -> Value? {
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? KMAJSONCoding.makeDecoder().decode(type, from: data)
    }

    static func writeAtomically<Value: Encodable>(
        _ value: Value,
        to fileURL: URL,
        tempPrefix: String,
        prettyPrinted: Bool = false
    ) throws {
        let directory = fileURL.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let data = try KMAJSONCoding.makeEncoder(prettyPrinted: prettyPrinted).encode(value)
        let tempURL = directory.appendingPathComponent("\(tempPrefix)_\(UUID().uuidString).json")
        try data.write(to: tempURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])

        do {
            if fm.fileExists(atPath: fileURL.path) {
                _ = try fm.replaceItemAt(fileURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: fileURL)
            }
            try? fm.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: fileURL.path
            )
        } catch {
            try? fm.removeItem(at: tempURL)
            throw error
        }
    }
}

/// 디스크·메모리 캐시에 보관하는 스냅샷 봉투
public struct StoredWeatherEnvelope: Codable, Hashable, Sendable {
    public let schemaVersion: Int
    public let savedAt: Date
    public let etag: String?
    public let snapshot: WeatherSnapshot

    public init(
        schemaVersion: Int = WeatherSnapshot.currentSchemaVersion,
        savedAt: Date,
        etag: String? = nil,
        snapshot: WeatherSnapshot
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.etag = etag
        self.snapshot = snapshot
    }
}

/// Today's detail-only cache. The shared snapshot and its freshness rules are independent.
struct WeatherDayHistory: Codable, Equatable, Sendable {
    let day: Date
    var observations: [Date: CurrentConditions] = [:]
    var forecasts: [HourlyForecast] = []
    var unavailableObservationUntil: [Date: Date] = [:]
    var forecastCheckedAt: Date?

    mutating func addForecasts(_ incoming: [HourlyForecast]) {
        let bounds = day..<KMACalendar.addingDaysKST(1, to: day)
        let newForecasts = incoming.filter {
            bounds.contains($0.validAt) && !$0.primaryProvenance.isMockData && $0.primaryProvenance.issuedAt < $0.validAt
        }
        for forecast in newForecasts {
            if let index = forecasts.firstIndex(where: {
                $0.validAt == forecast.validAt && $0.primaryProvenance.product == forecast.primaryProvenance.product
                    && $0.primaryProvenance.issuedAt == forecast.primaryProvenance.issuedAt
                    && $0.supplementedFields.map(\.provenance.issuedAt) == forecast.supplementedFields.map(\.provenance.issuedAt)
            }) {
                if forecasts[index].primaryProvenance.fetchedAt < forecast.primaryProvenance.fetchedAt {
                    forecasts[index] = forecast
                }
            } else {
                forecasts.append(forecast)
            }
        }
    }

    mutating func addObservation(_ value: CurrentConditions?) {
        guard let value, !value.provenance.isMockData, value.provenance.product == .ultraShortNowcast,
              KMACalendar.startOfDayKST(for: value.observedAt) == day else { return }
        if observations[value.observedAt].map({ $0.provenance.fetchedAt >= value.provenance.fetchedAt }) != true {
            observations[value.observedAt] = value
        }
        unavailableObservationUntil[value.observedAt] = nil
    }
}

/// 앱과 위젯이 공유하는 격자별 스냅샷 저장소 (`Caches/Weather/v1/`).
/// - 임시 파일 기록 후 원자적 교체하여 읽기 중 부분 손상을 방지한다.
/// - 첫 잠금 해제 이후 잠금 상태에서도 백그라운드·위젯 프로세스가 읽고 쓸 수 있도록 파일 보호 수준을 지정한다.
/// - 스키마 버전 불일치 또는 손상된 파일은 크래시 없이 캐시 미스로 복구한다.
/// - 슬롯별 오래된 응답이 이미 저장된 더 최신 섹션을 덮어쓰지 않도록 보호한다.
public struct WeatherSnapshotStore: Sendable {
    public enum AccessMode: Sendable, Equatable {
        case readWrite
        case readOnly
    }

    public static let defaultAppGroupIdentifier = "group.xyz.yeongdu.yeongduweather"
    public static let relativeSubpath = "Caches/Weather/v1"
    private static let writeLock = NSLock()

    public let directoryURL: URL
    public let accessMode: AccessMode

    public init(
        rootDirectoryURL: URL? = nil,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier,
        accessMode: AccessMode = .readWrite
    ) {
        let baseURL = AppGroupJSONFileIO.resolveBaseDirectoryURL(
            rootDirectoryURL: rootDirectoryURL,
            appGroupIdentifier: appGroupIdentifier,
            fallbackSearchPath: .cachesDirectory
        )
        self.directoryURL = baseURL.appendingPathComponent(Self.relativeSubpath, isDirectory: true)
        self.accessMode = accessMode
    }

    public func fileURL(for grid: GridCoordinate) -> URL {
        directoryURL.appendingPathComponent("grid_\(grid.nx)_\(grid.ny).json", isDirectory: false)
    }

    public func load(for grid: GridCoordinate) -> StoredWeatherEnvelope? {
        guard let envelope = AppGroupJSONFileIO.decodeIfPresent(StoredWeatherEnvelope.self, from: fileURL(for: grid)),
              envelope.schemaVersion == WeatherSnapshot.currentSchemaVersion,
              envelope.snapshot.schemaVersion == WeatherSnapshot.currentSchemaVersion,
              envelope.snapshot.grid == grid else {
            return nil
        }
        return envelope
    }

    public func fileModificationDate(for grid: GridCoordinate) -> Date? {
        try? fileURL(for: grid)
            .resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
    }

    @discardableResult
    public func save(_ incoming: StoredWeatherEnvelope) throws -> StoredWeatherEnvelope {
        try save(incoming, preservingDetailHistory: false)
    }

    func save(_ incoming: StoredWeatherEnvelope, preservingDetailHistory: Bool) throws -> StoredWeatherEnvelope {
        guard accessMode == .readWrite else {
            return incoming
        }

        return try Self.writeLock.withLock {
            let grid = incoming.snapshot.grid
            let mergedEnvelope: StoredWeatherEnvelope
            let existing = load(for: grid)
            if let existing,
               existing.snapshot.containsMockData == incoming.snapshot.containsMockData {
                mergedEnvelope = Self.mergeProtectingNewerSections(incoming: incoming, existing: existing)
            } else {
                mergedEnvelope = incoming
            }

            if preservingDetailHistory, !mergedEnvelope.snapshot.containsMockData {
                let day = KMACalendar.startOfDayKST(for: incoming.savedAt)
                let replacement = mergedEnvelope.snapshot
                let old = existing.flatMap { $0.snapshot.containsMockData ? nil : $0.snapshot }
                try? updateHistoryUnlocked(grid: grid, day: day) {
                    $0.addObservation(old?.current)
                    $0.addObservation(replacement.current)
                    $0.addForecasts(old?.hourly ?? [])
                    $0.addForecasts(replacement.hourly)
                }
            }
            try AppGroupJSONFileIO.writeAtomically(
                mergedEnvelope,
                to: fileURL(for: grid),
                tempPrefix: ".tmp_\(grid.nx)_\(grid.ny)"
            )
            return mergedEnvelope
        }
    }

    public func remove(for grid: GridCoordinate) {
        guard accessMode == .readWrite else { return }
        Self.writeLock.withLock {
            try? FileManager.default.removeItem(at: fileURL(for: grid))
            try? FileManager.default.removeItem(at: historyFileURL(for: grid))
        }
    }

    public func removeAll() {
        guard accessMode == .readWrite else { return }
        Self.writeLock.withLock {
            try? FileManager.default.removeItem(at: directoryURL)
        }
    }

    /// 보관 기간·최대 개수 기준으로 오래된 스냅샷 파일을 정리한다.
    public func prune(
        maxAgeSeconds: TimeInterval = 7 * 86_400,
        maxSnapshotCount: Int = 24,
        referenceDate: Date = Date()
    ) {
        guard accessMode == .readWrite else { return }
        Self.writeLock.withLock {
            let fm = FileManager.default
            guard let urls = try? fm.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }

            let jsonFiles = urls.filter { $0.pathExtension == "json" }
            var remaining: [(url: URL, modifiedAt: Date)] = []

            for url in jsonFiles {
                let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if referenceDate.timeIntervalSince(modDate) > maxAgeSeconds {
                    removeSnapshotAndHistory(at: url)
                } else {
                    remaining.append((url, modDate))
                }
            }

            if remaining.count > maxSnapshotCount {
                let sortedOldestFirst = remaining.sorted { $0.modifiedAt < $1.modifiedAt }
                let overflow = sortedOldestFirst.prefix(remaining.count - maxSnapshotCount)
                for item in overflow {
                    removeSnapshotAndHistory(at: item.url)
                }
            }
            let historyFiles = (try? fm.contentsOfDirectory(at: historyDirectory, includingPropertiesForKeys: nil)) ?? []
            let today = KMACalendar.startOfDayKST(for: referenceDate)
            for url in historyFiles where url.pathExtension == "json" {
                if AppGroupJSONFileIO.decodeIfPresent(WeatherDayHistory.self, from: url)?.day != today
                    || !fm.fileExists(atPath: directoryURL.appendingPathComponent(url.lastPathComponent).path) {
                    try? fm.removeItem(at: url)
                }
            }
        }
    }

    private var historyDirectory: URL { directoryURL.appendingPathComponent("detail", isDirectory: true) }

    private func historyFileURL(for grid: GridCoordinate) -> URL {
        historyDirectory.appendingPathComponent(fileURL(for: grid).lastPathComponent)
    }

    private func removeSnapshotAndHistory(at url: URL) {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: historyDirectory.appendingPathComponent(url.lastPathComponent))
    }

    func loadHistory(grid: GridCoordinate, day: Date) -> WeatherDayHistory {
        if let history = AppGroupJSONFileIO.decodeIfPresent(WeatherDayHistory.self, from: historyFileURL(for: grid)),
           history.day == day { return history }
        return WeatherDayHistory(day: day)
    }

    @discardableResult
    func updateHistory(grid: GridCoordinate, day: Date, _ update: (inout WeatherDayHistory) -> Void) throws -> WeatherDayHistory {
        try Self.writeLock.withLock { try updateHistoryUnlocked(grid: grid, day: day, update) }
    }

    @discardableResult
    private func updateHistoryUnlocked(grid: GridCoordinate, day: Date, _ update: (inout WeatherDayHistory) -> Void) throws -> WeatherDayHistory {
        let url = historyFileURL(for: grid)
        let stored = AppGroupJSONFileIO.decodeIfPresent(WeatherDayHistory.self, from: url)
        var history = WeatherDayHistory(day: day)
        if let stored, stored.day == day { history = stored }
        let previous = history
        update(&history)
        if accessMode == .readWrite, history != previous,
           (stored?.day ?? day) <= day {
            try AppGroupJSONFileIO.writeAtomically(history, to: url, tempPrefix: ".tmp_detail")
        }
        return history
    }

    // MARK: - 단조성 보호 병합 (오래된 응답이 최신 섹션을 덮어쓰지 않음)

    public static func mergeProtectingNewerSections(
        incoming: StoredWeatherEnvelope,
        existing: StoredWeatherEnvelope
    ) -> StoredWeatherEnvelope {
        let newSnap = incoming.snapshot
        let oldSnap = existing.snapshot
        guard newSnap.grid == oldSnap.grid else { return incoming }

        var statuses = newSnap.sectionStatuses

        // 1. 실황: 새 응답에 실황이 없거나 기존 관측 시각보다 과거이면 기존 실황 보존
        let resolvedCurrent: CurrentConditions?
        switch (newSnap.current, oldSnap.current) {
        case (let inc?, let old?):
            if inc.observedAt >= old.observedAt {
                resolvedCurrent = inc
            } else {
                resolvedCurrent = old
            }
        case (nil, let old?):
            resolvedCurrent = old
            if case .unavailable(let reason) = statuses.current {
                statuses.current = .cachedFallback(reason: reason)
            }
        case (let inc?, nil):
            resolvedCurrent = inc
        case (nil, nil):
            resolvedCurrent = nil
        }

        // 2. 시간별: 새 응답이 비어 있으면 기존 시간별 보존, 둘 다 있으면 최신 발표본 우선
        let resolvedHourly: [HourlyForecast]
        if newSnap.hourly.isEmpty && !oldSnap.hourly.isEmpty {
            resolvedHourly = oldSnap.hourly
            if case .unavailable(let reason) = statuses.hourly {
                statuses.hourly = .cachedFallback(reason: reason)
            }
        } else if let newMaxIssued = newSnap.hourly.map(\.primaryProvenance.issuedAt).max(),
                  let oldMaxIssued = oldSnap.hourly.map(\.primaryProvenance.issuedAt).max(),
                  newMaxIssued < oldMaxIssued {
            resolvedHourly = oldSnap.hourly
        } else {
            resolvedHourly = newSnap.hourly
        }

        // 3. 일별: 새 응답이 비어 있으면 기존 일별 보존.
        // 또한 저녁 회차 단기예보에서 오늘 아침 `TMN`(또는 오후 `TMX`)이 빠진 경우 같은 날짜의 기존 공식 극값을 유지한다.
        let resolvedDaily: [DailyForecast]
        if newSnap.daily.isEmpty && !oldSnap.daily.isEmpty {
            resolvedDaily = oldSnap.daily
            if case .unavailable(let reason) = statuses.daily {
                statuses.daily = .cachedFallback(reason: reason)
            }
        } else {
            let oldByDate = Dictionary(uniqueKeysWithValues: oldSnap.daily.map { ($0.dateKST, $0) })
            resolvedDaily = newSnap.daily.map { day in
                guard let prevDay = oldByDate[day.dateKST] else { return day }
                let minTemp = day.minTemperature ?? prevDay.minTemperature
                let maxTemp = day.maxTemperature ?? prevDay.maxTemperature
                if minTemp == day.minTemperature && maxTemp == day.maxTemperature {
                    return day
                }
                return DailyForecast(
                    dateKST: day.dateKST,
                    startOfDayKST: day.startOfDayKST,
                    resolution: day.resolution,
                    minTemperature: minTemp,
                    maxTemperature: maxTemp,
                    morning: day.morning,
                    afternoon: day.afternoon,
                    allDayCondition: day.allDayCondition,
                    maxPrecipitationProbabilityPercent: day.maxPrecipitationProbabilityPercent,
                    provenances: day.provenances
                )
            }
        }

        // 4. 중기 전망문: 최신 발표 시각 우선 및 결측 시 기존 보존
        let resolvedOutlook: MidTermOutlook?
        switch (newSnap.midTermOutlook, oldSnap.midTermOutlook) {
        case (let inc?, let old?):
            resolvedOutlook = inc.provenance.issuedAt >= old.provenance.issuedAt ? inc : old
        case (nil, let old?):
            resolvedOutlook = old
            if case .unavailable(let reason) = statuses.midTermOutlook, reason != .notRequested {
                statuses.midTermOutlook = .cachedFallback(reason: reason)
            }
        case (let inc?, nil):
            resolvedOutlook = inc
        case (nil, nil):
            resolvedOutlook = nil
        }

        let mergedSnapshot = WeatherSnapshot(
            schemaVersion: WeatherSnapshot.currentSchemaVersion,
            grid: newSnap.grid,
            midTermRegion: newSnap.midTermRegion ?? oldSnap.midTermRegion,
            generatedAt: max(newSnap.generatedAt, oldSnap.generatedAt),
            current: resolvedCurrent,
            hourly: resolvedHourly,
            daily: resolvedDaily,
            midTermOutlook: resolvedOutlook,
            sectionStatuses: statuses
        )

        return StoredWeatherEnvelope(
            schemaVersion: WeatherSnapshot.currentSchemaVersion,
            savedAt: max(incoming.savedAt, existing.savedAt),
            etag: incoming.etag ?? existing.etag,
            snapshot: mergedSnapshot
        )
    }
}

// MARK: - 앱·백그라운드·위젯 공통 갱신 진단 기록 저장소

public enum WeatherRefreshActor: String, Codable, Equatable, Sendable {
    case app = "앱"
    case backgroundTask = "백그라운드 작업"
    case widgetExtension = "Widget Extension"
}

public struct WeatherRefreshFailureRecord: Codable, Equatable, Sendable {
    public let occurredAt: Date
    public let actor: WeatherRefreshActor
    public let code: String
    public let reason: String

    public init(occurredAt: Date, actor: WeatherRefreshActor, code: String, reason: String) {
        self.occurredAt = occurredAt
        self.actor = actor
        self.code = code
        self.reason = reason
    }
}

/// API 설정 화면에서 확인 가능한 최소한의 공유 갱신 진단 상태.
/// 인증키, 민감한 URL 쿼리 및 정밀 위치 좌표·지역명은 일절 기록하지 않는다.
public struct WeatherRefreshDiagnostics: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var lastAPISuccessAt: Date?
    public var lastAPISuccessActor: WeatherRefreshActor?
    public var lastSharedCacheUpdatedAt: Date?
    public var lastSharedCacheActor: WeatherRefreshActor?

    /// 포그라운드 앱 갱신과 별도로 보존되는 백그라운드·위젯 실행 및 API 성공 시각
    public var lastBackgroundTaskExecutedAt: Date?
    public var lastBackgroundTaskAPISuccessAt: Date?
    public var lastWidgetTimelineGeneratedAt: Date?
    public var lastWidgetAPISuccessAt: Date?

    /// 백그라운드 작업 예약(`BGTaskScheduler.submit`) 결과
    public var lastBackgroundScheduleAttemptAt: Date?
    public var lastBackgroundScheduleSucceeded: Bool?
    public var lastBackgroundScheduleErrorCode: String?
    public var nextRequestedBackgroundRefreshAt: Date?

    /// 위젯 다음 타임라인 리로드 요청 시각(`.after`)
    public var nextRequestedWidgetReloadAt: Date?

    public var lastFailure: WeatherRefreshFailureRecord?

    public init(
        schemaVersion: Int = WeatherRefreshDiagnostics.currentSchemaVersion,
        lastAPISuccessAt: Date? = nil,
        lastAPISuccessActor: WeatherRefreshActor? = nil,
        lastSharedCacheUpdatedAt: Date? = nil,
        lastSharedCacheActor: WeatherRefreshActor? = nil,
        lastBackgroundTaskExecutedAt: Date? = nil,
        lastBackgroundTaskAPISuccessAt: Date? = nil,
        lastWidgetTimelineGeneratedAt: Date? = nil,
        lastWidgetAPISuccessAt: Date? = nil,
        lastBackgroundScheduleAttemptAt: Date? = nil,
        lastBackgroundScheduleSucceeded: Bool? = nil,
        lastBackgroundScheduleErrorCode: String? = nil,
        nextRequestedBackgroundRefreshAt: Date? = nil,
        nextRequestedWidgetReloadAt: Date? = nil,
        lastFailure: WeatherRefreshFailureRecord? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.lastAPISuccessAt = lastAPISuccessAt
        self.lastAPISuccessActor = lastAPISuccessActor
        self.lastSharedCacheUpdatedAt = lastSharedCacheUpdatedAt
        self.lastSharedCacheActor = lastSharedCacheActor
        self.lastBackgroundTaskExecutedAt = lastBackgroundTaskExecutedAt
        self.lastBackgroundTaskAPISuccessAt = lastBackgroundTaskAPISuccessAt
        self.lastWidgetTimelineGeneratedAt = lastWidgetTimelineGeneratedAt
        self.lastWidgetAPISuccessAt = lastWidgetAPISuccessAt
        self.lastBackgroundScheduleAttemptAt = lastBackgroundScheduleAttemptAt
        self.lastBackgroundScheduleSucceeded = lastBackgroundScheduleSucceeded
        self.lastBackgroundScheduleErrorCode = lastBackgroundScheduleErrorCode
        self.nextRequestedBackgroundRefreshAt = nextRequestedBackgroundRefreshAt
        self.nextRequestedWidgetReloadAt = nextRequestedWidgetReloadAt
        self.lastFailure = lastFailure
    }
}

public struct WeatherRefreshDiagnosticsStore: Sendable {
    public static let relativePath = "Application Support/Diagnostics/v1/refresh_diagnostics.json"
    private static let writeLock = NSLock()

    public let fileURL: URL?

    public init(
        rootDirectoryURL: URL? = nil,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier
    ) {
        if let rootDirectoryURL {
            self.fileURL = rootDirectoryURL.appendingPathComponent(Self.relativePath, isDirectory: false)
        } else if let appGroupIdentifier,
                  let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            self.fileURL = groupURL.appendingPathComponent(Self.relativePath, isDirectory: false)
        } else if appGroupIdentifier == nil {
            self.fileURL = nil
        } else {
            let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            self.fileURL = fallback?.appendingPathComponent(Self.relativePath, isDirectory: false)
        }
    }

    public static let shared = WeatherRefreshDiagnosticsStore()

    public func load() -> WeatherRefreshDiagnostics {
        guard let fileURL,
              let decoded = AppGroupJSONFileIO.decodeIfPresent(WeatherRefreshDiagnostics.self, from: fileURL),
              decoded.schemaVersion == WeatherRefreshDiagnostics.currentSchemaVersion else {
            return WeatherRefreshDiagnostics()
        }
        return decoded
    }

    public func update(_ transform: (inout WeatherRefreshDiagnostics) -> Void) {
        guard let fileURL else { return }
        Self.writeLock.withLock {
            var current = load()
            transform(&current)
            try? AppGroupJSONFileIO.writeAtomically(current, to: fileURL, tempPrefix: ".tmp_diag")
        }
    }

    /// 앱·백그라운드·위젯 조회 결과(`WeatherLoadResult.source`)에 따라 성공 또는 폴백 실패 진단을 일관되게 기록한다.
    public func recordLoadResult(_ result: WeatherLoadResult, actor: WeatherRefreshActor, at date: Date) {
        switch result.source {
        case .network:
            if !result.snapshot.containsMockData {
                recordAPISuccess(actor: actor, at: date)
            }
        case .cachedFallbackAfterFailure(let serviceError):
            recordServiceError(serviceError, actor: actor, at: date)
        case .memoryCache, .diskCache:
            break
        }
    }

    public func recordAPISuccess(actor: WeatherRefreshActor, at date: Date) {
        update { state in
            state.lastAPISuccessAt = date
            state.lastAPISuccessActor = actor
            state.lastSharedCacheUpdatedAt = date
            state.lastSharedCacheActor = actor
            switch actor {
            case .app:
                break
            case .backgroundTask:
                state.lastBackgroundTaskAPISuccessAt = date
            case .widgetExtension:
                state.lastWidgetAPISuccessAt = date
            }
        }
    }

    public func recordBackgroundTaskExecuted(at date: Date) {
        update { state in
            state.lastBackgroundTaskExecutedAt = date
        }
    }

    public func recordBackgroundScheduleResult(
        attemptedAt: Date,
        succeeded: Bool,
        earliestBeginDate: Date?,
        errorCode: String?,
        failureReason: String?
    ) {
        update { state in
            state.lastBackgroundScheduleAttemptAt = attemptedAt
            state.lastBackgroundScheduleSucceeded = succeeded
            state.lastBackgroundScheduleErrorCode = errorCode
            if succeeded, let earliestBeginDate {
                state.nextRequestedBackgroundRefreshAt = earliestBeginDate
            }
            if !succeeded, let errorCode, let failureReason {
                state.lastFailure = WeatherRefreshFailureRecord(
                    occurredAt: attemptedAt,
                    actor: .backgroundTask,
                    code: errorCode,
                    reason: failureReason
                )
            }
        }
    }

    public func recordWidgetTimelineGenerated(at date: Date, nextReloadAt: Date) {
        update { state in
            state.lastWidgetTimelineGeneratedAt = date
            state.nextRequestedWidgetReloadAt = nextReloadAt
        }
    }

    public func recordFailure(actor: WeatherRefreshActor, code: String, reason: String, at date: Date) {
        update { state in
            state.lastFailure = WeatherRefreshFailureRecord(
                occurredAt: date,
                actor: actor,
                code: code,
                reason: reason
            )
        }
    }

    public func recordServiceError(_ error: WeatherServiceError, actor: WeatherRefreshActor, at date: Date) {
        let mapped = Self.describe(serviceError: error)
        recordFailure(actor: actor, code: mapped.code, reason: mapped.reason, at: date)
    }

    public static func describe(serviceError: WeatherServiceError) -> (code: String, reason: String) {
        switch serviceError {
        case .networkUnavailable:
            return ("NETWORK_OFFLINE", "네트워크 연결 실패")
        case .timeout:
            return ("TIMEOUT", "API 요청 시간 초과")
        case .rateLimited(let seconds):
            let suffix = seconds.map { " (\($0)초 대기)" } ?? ""
            return ("HTTP_429", "기상청 API 호출량 제한\(suffix)")
        case .authOrConfigurationFailure:
            return ("AUTH_CONFIG", "API 인증키 또는 활용 권한 오류")
        case .unsupportedGrid:
            return ("UNSUPPORTED_GRID", "지원하지 않는 격자 좌표")
        case .noData:
            return ("KMA_NO_DATA", "해당 발표 시각 기상 자료 없음")
        case .temporaryServerFailure(let statusCode):
            if let statusCode {
                return ("HTTP_\(statusCode)", "일시적인 기상청 서버 오류")
            }
            return ("UPSTREAM_TEMP", "일시적인 조회 오류 또는 기기 잠금 대기")
        case .invalidResponse:
            return ("INVALID_RESPONSE", "응답 데이터 형식 오류")
        }
    }
}
