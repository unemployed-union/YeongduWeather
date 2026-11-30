import Foundation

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

/// 앱(읽기·쓰기)과 위젯(읽기 전용)이 공유하는 격자별 스냅샷 저장소 (`Caches/Weather/v1/`).
/// - 임시 파일 기록 후 원자적 교체하여 읽기 중 부분 손상을 방지한다.
/// - 스키마 버전 불일치 또는 손상된 파일은 크래시 없이 캐시 미스로 복구한다.
/// - 슬롯별 오래된 응답이 이미 저장된 더 최신 섹션을 덮어쓰지 않도록 보호한다.
public struct WeatherSnapshotStore: Sendable {
    public enum AccessMode: Sendable, Equatable {
        case readWrite
        case readOnly
    }

    public static let defaultAppGroupIdentifier = "group.xyz.yeongdu.yeongduweather"
    public static let relativeSubpath = "Caches/Weather/v1"

    public let directoryURL: URL
    public let accessMode: AccessMode

    public init(
        rootDirectoryURL: URL? = nil,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier,
        accessMode: AccessMode = .readWrite
    ) {
        let baseURL: URL = {
            if let rootDirectoryURL {
                return rootDirectoryURL
            }
            if let appGroupIdentifier,
               let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
                return groupURL
            }
            return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        }()
        self.directoryURL = baseURL.appendingPathComponent(Self.relativeSubpath, isDirectory: true)
        self.accessMode = accessMode
    }

    public func fileURL(for grid: GridCoordinate) -> URL {
        directoryURL.appendingPathComponent("grid_\(grid.nx)_\(grid.ny).json", isDirectory: false)
    }

    public func load(for grid: GridCoordinate) -> StoredWeatherEnvelope? {
        let targetURL = fileURL(for: grid)
        guard let data = try? Data(contentsOf: targetURL) else {
            return nil
        }
        guard let envelope = try? KMAJSONCoding.makeDecoder().decode(StoredWeatherEnvelope.self, from: data) else {
            return nil
        }
        guard envelope.schemaVersion == WeatherSnapshot.currentSchemaVersion,
              envelope.snapshot.schemaVersion == WeatherSnapshot.currentSchemaVersion,
              envelope.snapshot.grid == grid else {
            return nil
        }
        return envelope
    }

    @discardableResult
    public func save(_ incoming: StoredWeatherEnvelope) throws -> StoredWeatherEnvelope {
        guard accessMode == .readWrite else {
            return incoming
        }

        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let grid = incoming.snapshot.grid
        let mergedEnvelope: StoredWeatherEnvelope
        if let existing = load(for: grid),
           existing.snapshot.containsMockData == incoming.snapshot.containsMockData {
            mergedEnvelope = Self.mergeProtectingNewerSections(incoming: incoming, existing: existing)
        } else {
            mergedEnvelope = incoming
        }

        let data = try KMAJSONCoding.makeEncoder().encode(mergedEnvelope)
        let targetURL = fileURL(for: grid)
        let tempURL = directoryURL.appendingPathComponent(".tmp_\(grid.nx)_\(grid.ny)_\(UUID().uuidString).json")

        try data.write(to: tempURL, options: .atomic)
        do {
            if fm.fileExists(atPath: targetURL.path) {
                _ = try fm.replaceItemAt(targetURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: targetURL)
            }
        } catch {
            try? fm.removeItem(at: tempURL)
            throw error
        }

        return mergedEnvelope
    }

    public func remove(for grid: GridCoordinate) {
        guard accessMode == .readWrite else { return }
        try? FileManager.default.removeItem(at: fileURL(for: grid))
    }

    public func removeAll() {
        guard accessMode == .readWrite else { return }
        try? FileManager.default.removeItem(at: directoryURL)
    }

    /// 보관 기간·최대 개수 기준으로 오래된 스냅샷 파일을 정리한다.
    public func prune(
        maxAgeSeconds: TimeInterval = 7 * 86_400,
        maxSnapshotCount: Int = 24,
        referenceDate: Date = Date()
    ) {
        guard accessMode == .readWrite else { return }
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
                try? fm.removeItem(at: url)
            } else {
                remaining.append((url, modDate))
            }
        }

        if remaining.count > maxSnapshotCount {
            let sortedOldestFirst = remaining.sorted { $0.modifiedAt < $1.modifiedAt }
            let overflow = sortedOldestFirst.prefix(remaining.count - maxSnapshotCount)
            for item in overflow {
                try? fm.removeItem(at: item.url)
            }
        }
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
