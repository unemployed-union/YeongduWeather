import Foundation

/// 기상청 API별 갱신 주기에 맞춘 클라이언트 캐시 재검증 정책
public struct WeatherCachePolicy: Sendable, Equatable {
    /// 불필요한 연속 네트워크 호출을 막는 최소 유지 시간(기본 5분)
    public let minimumFreshIntervalSeconds: TimeInterval
    /// 새 발표 회차가 없더라도 강제 재확인하는 최대 유효 시간(기본 30분)
    public let maximumCacheAgeSeconds: TimeInterval
    /// 직전 부분 실패 시 재시도 최소 간격(기본 60초)
    public let partialFailureRetryIntervalSeconds: TimeInterval

    public init(
        minimumFreshIntervalSeconds: TimeInterval = 5 * 60,
        maximumCacheAgeSeconds: TimeInterval = 30 * 60,
        partialFailureRetryIntervalSeconds: TimeInterval = 60
    ) {
        self.minimumFreshIntervalSeconds = minimumFreshIntervalSeconds
        self.maximumCacheAgeSeconds = maximumCacheAgeSeconds
        self.partialFailureRetryIntervalSeconds = partialFailureRetryIntervalSeconds
    }

    public static let standard = WeatherCachePolicy()

    /// 저장된 스냅샷을 현재 시각(`referenceDate`)에 네트워크로 재조회해야 하는지 판정한다.
    public func shouldRefresh(
        envelope: StoredWeatherEnvelope,
        at referenceDate: Date,
        forceRefresh: Bool,
        baseTimeCalculator: KMABaseTimeCalculator = KMABaseTimeCalculator()
    ) -> Bool {
        if forceRefresh {
            return true
        }

        let elapsedSinceSave = referenceDate.timeIntervalSince(envelope.savedAt)
        if elapsedSinceSave < 0 {
            return false
        }

        // 부분 실패/대체 캐시 상태인 경우 짧은 간격 후 복구 재조회 허용
        if hasDegradedSection(in: envelope.snapshot) {
            return elapsedSinceSave >= partialFailureRetryIntervalSeconds
        }

        if elapsedSinceSave < minimumFreshIntervalSeconds {
            return false
        }

        if elapsedSinceSave >= maximumCacheAgeSeconds {
            return true
        }

        // 초단기실황(매시 10분), 초단기예보(매시 45분), 단기예보(3시간 간격 + 10분) 중
        // 저장된 데이터의 발표 시각보다 더 새로운 조회 가능 회차가 도래했는지 확인한다.
        let snapshot = envelope.snapshot

        let expectedNowcast = baseTimeCalculator.latestAvailableSlot(for: .ultraShortNowcast, at: referenceDate)
        if let currentIssued = snapshot.current?.provenance.issuedAt,
           currentIssued < expectedNowcast.issuedAt {
            return true
        }

        let expectedUltra = baseTimeCalculator.latestAvailableSlot(for: .ultraShortForecast, at: referenceDate)
        let latestUltraIssued = snapshot.hourly
            .filter { $0.primaryProvenance.product == .ultraShortForecast }
            .map(\.primaryProvenance.issuedAt)
            .max()
        if let latestUltraIssued, latestUltraIssued < expectedUltra.issuedAt {
            return true
        }

        let expectedShort = baseTimeCalculator.latestAvailableSlot(for: .shortTermForecast, at: referenceDate)
        let latestShortIssued = snapshot.hourly
            .filter { $0.primaryProvenance.product == .shortTermForecast }
            .map(\.primaryProvenance.issuedAt)
            .max()
        if let latestShortIssued, latestShortIssued < expectedShort.issuedAt {
            return true
        }

        if snapshot.midTermRegion != nil {
            let expectedMid = baseTimeCalculator.latestAvailableSlot(for: .midTermLandForecast, at: referenceDate)
            let latestMidIssued = snapshot.daily
                .flatMap(\.provenances)
                .filter { $0.product == .midTermLandForecast || $0.product == .midTermTemperatureForecast }
                .map(\.issuedAt)
                .max()
            if let latestMidIssued, latestMidIssued < expectedMid.issuedAt {
                return true
            }
        }

        return false
    }

    /// WidgetKit 타임라인 다음 갱신 요청 후보 시각 계산 (보통 30~60분 또는 다음 발표 조회 가능 시각)
    public func nextSuggestedRefreshDate(
        after referenceDate: Date,
        baseTimeCalculator: KMABaseTimeCalculator = KMABaseTimeCalculator()
    ) -> Date {
        let nextNowcast = baseTimeCalculator.nextAvailableDate(for: .ultraShortNowcast, after: referenceDate)
        let nextUltra = baseTimeCalculator.nextAvailableDate(for: .ultraShortForecast, after: referenceDate)
        let earliestSlot = min(nextNowcast, nextUltra)
        let floorDate = referenceDate.addingTimeInterval(30 * 60)
        let ceilingDate = referenceDate.addingTimeInterval(60 * 60)
        return min(max(earliestSlot, floorDate), ceilingDate)
    }

    private func hasDegradedSection(in snapshot: WeatherSnapshot) -> Bool {
        let coreStatuses = [
            snapshot.sectionStatuses.current,
            snapshot.sectionStatuses.hourly,
            snapshot.sectionStatuses.daily,
        ]
        return coreStatuses.contains { status in
            switch status {
            case .available:
                return false
            case .partial, .cachedFallback, .unavailable:
                return true
            }
        }
    }
}
