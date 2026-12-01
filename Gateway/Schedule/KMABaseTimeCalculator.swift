import Foundation

/// 기상청 API 조회 회차 식별자
public struct KMABaseSlot: Codable, Hashable, Sendable {
    public let product: WeatherProduct
    /// KST `yyyyMMdd`
    public let baseDate: String
    /// KST `HHmm`
    public let baseTime: String
    /// 발표 기준 시각
    public let issuedAt: Date
    /// 공공데이터포털 후보 조회 가능 시작 시각
    public let availableAt: Date

    public init(
        product: WeatherProduct,
        baseDate: String,
        baseTime: String,
        issuedAt: Date,
        availableAt: Date
    ) {
        self.product = product
        self.baseDate = baseDate
        self.baseTime = baseTime
        self.issuedAt = issuedAt
        self.availableAt = availableAt
    }

    /// 중기예보 `tmFc` 파라미터 형식 (`yyyyMMddHHmm`)
    public var tmFcString: String {
        "\(baseDate)\(baseTime)"
    }
}

/// API별 발표 후 공공데이터포털 배포 지연 정책 (`ARCHITECTURE.md` 기본값 준수)
public struct KMADeliveryDelayPolicy: Codable, Hashable, Sendable {
    /// 초단기실황: 매시 정시(`HH:00`) 발표 후 지연(초). 기본 10분(`HH:10`).
    public let ultraShortNowcastDelaySeconds: TimeInterval
    /// 초단기예보: 매시 30분(`HH:30`) 발표 후 지연(초). 기본 15분(`HH:45`).
    public let ultraShortForecastDelaySeconds: TimeInterval
    /// 단기예보: `02, 05, 08, 11, 14, 17, 20, 23`시 발표 후 지연(초). 기본 10분(`HH:10`).
    public let shortTermForecastDelaySeconds: TimeInterval
    /// 중기예보 발표 후 조회 여유 시간. 2026-11-27부터 18시 회차만 사용한다.
    public let midTermForecastDelaySeconds: TimeInterval

    public init(
        ultraShortNowcastDelaySeconds: TimeInterval = 10 * 60,
        ultraShortForecastDelaySeconds: TimeInterval = 15 * 60,
        shortTermForecastDelaySeconds: TimeInterval = 10 * 60,
        midTermForecastDelaySeconds: TimeInterval = 10 * 60
    ) {
        self.ultraShortNowcastDelaySeconds = ultraShortNowcastDelaySeconds
        self.ultraShortForecastDelaySeconds = ultraShortForecastDelaySeconds
        self.shortTermForecastDelaySeconds = shortTermForecastDelaySeconds
        self.midTermForecastDelaySeconds = midTermForecastDelaySeconds
    }

    public static let standard = KMADeliveryDelayPolicy()

    public func delaySeconds(for product: WeatherProduct) -> TimeInterval {
        switch product {
        case .ultraShortNowcast:
            return ultraShortNowcastDelaySeconds
        case .ultraShortForecast:
            return ultraShortForecastDelaySeconds
        case .shortTermForecast:
            return shortTermForecastDelaySeconds
        case .midTermLandForecast, .midTermTemperatureForecast, .midTermOutlook:
            return midTermForecastDelaySeconds
        }
    }
}

/// KST 기준 기상청 상품별 발표 슬롯 및 실제 조회 가능 시각 계산기
public struct KMABaseTimeCalculator: Sendable {
    private static let shortTermHours = [2, 5, 8, 11, 14, 17, 20, 23]
    private static let midTermEveningOnlyFrom = KMACalendar.parseKST(dateString: "20261127", timeString: "0000")!

    public let delayPolicy: KMADeliveryDelayPolicy

    public init(delayPolicy: KMADeliveryDelayPolicy = .standard) {
        self.delayPolicy = delayPolicy
    }

    /// 주어진 시각(`referenceDate`)에 조회 가능한 가장 최신 발표 회차를 반환한다.
    /// 예: KST `02:05` 단기예보 요청 시 당일 `02:00` 회차는 `02:10`부터 조회 가능하므로 전일 `23:00` 회차를 반환한다.
    public func latestAvailableSlot(for product: WeatherProduct, at referenceDate: Date) -> KMABaseSlot {
        let dayStart = KMACalendar.startOfDayKST(for: referenceDate)
        let delay = delayPolicy.delaySeconds(for: product)

        var bestIssuedAt: Date?
        for dayOffset in [-2, -1, 0] {
            let baseDay = KMACalendar.addingDaysKST(dayOffset, to: dayStart)
            let dayComps = KMACalendar.components(for: baseDay)
            guard let year = dayComps.year, let month = dayComps.month, let day = dayComps.day else {
                continue
            }
            for (hour, minute) in dailySlotSchedule(for: product, on: baseDay) {
                guard let issuedAt = KMACalendar.makeDateKST(
                    year: year,
                    month: month,
                    day: day,
                    hour: hour,
                    minute: minute
                ) else {
                    continue
                }
                let availableAt = issuedAt.addingTimeInterval(delay)
                if availableAt <= referenceDate {
                    if let currentBest = bestIssuedAt {
                        if issuedAt > currentBest {
                            bestIssuedAt = issuedAt
                        }
                    } else {
                        bestIssuedAt = issuedAt
                    }
                }
            }
        }

        let resolvedIssuedAt = bestIssuedAt ?? referenceDate.addingTimeInterval(-3600)
        return makeSlot(product: product, issuedAt: resolvedIssuedAt)
    }

    /// 단기예보에서 당일 TMN/TMX를 모두 제공하는 02시 회차.
    func availableMorningExtremaSlot(at referenceDate: Date) -> KMABaseSlot? {
        let today = KMACalendar.startOfDayKST(for: referenceDate)
        let slot = makeSlot(product: .shortTermForecast, issuedAt: KMACalendar.addingHoursKST(2, to: today))
        return slot.availableAt <= referenceDate ? slot : nil
    }

    /// 최신 회차 미등록(`NO_DATA`) 시 1회 되감기할 직전 발표 회차를 반환한다.
    public func previousSlot(before slot: KMABaseSlot) -> KMABaseSlot {
        let stepHours: Int
        switch slot.product {
        case .ultraShortNowcast, .ultraShortForecast:
            stepHours = -1
        case .shortTermForecast:
            stepHours = -3
        case .midTermLandForecast, .midTermTemperatureForecast, .midTermOutlook:
            return latestAvailableSlot(for: slot.product, at: slot.availableAt.addingTimeInterval(-1))
        }
        let prevIssued = KMACalendar.addingHoursKST(stepHours, to: slot.issuedAt)
        return makeSlot(product: slot.product, issuedAt: prevIssued)
    }

    /// 기준 시각 이후 다음 회차가 조회 가능해지는 시각을 계산한다.
    public func nextAvailableDate(for product: WeatherProduct, after referenceDate: Date) -> Date {
        let dayStart = KMACalendar.startOfDayKST(for: referenceDate)
        let delay = delayPolicy.delaySeconds(for: product)

        for dayOffset in [-1, 0, 1, 2] {
            let baseDay = KMACalendar.addingDaysKST(dayOffset, to: dayStart)
            let dayComps = KMACalendar.components(for: baseDay)
            guard let year = dayComps.year, let month = dayComps.month, let day = dayComps.day else {
                continue
            }
            for (hour, minute) in dailySlotSchedule(for: product, on: baseDay) {
                guard let issuedAt = KMACalendar.makeDateKST(
                    year: year,
                    month: month,
                    day: day,
                    hour: hour,
                    minute: minute
                ) else {
                    continue
                }
                let availableAt = issuedAt.addingTimeInterval(delay)
                if availableAt > referenceDate {
                    return availableAt
                }
            }
        }

        return referenceDate.addingTimeInterval(1800)
    }

    private func makeSlot(product: WeatherProduct, issuedAt: Date) -> KMABaseSlot {
        let delay = delayPolicy.delaySeconds(for: product)
        return KMABaseSlot(
            product: product,
            baseDate: KMACalendar.baseDateString(for: issuedAt),
            baseTime: KMACalendar.baseTimeString(for: issuedAt),
            issuedAt: issuedAt,
            availableAt: issuedAt.addingTimeInterval(delay)
        )
    }

    private func dailySlotSchedule(for product: WeatherProduct, on day: Date) -> [(hour: Int, minute: Int)] {
        switch product {
        case .ultraShortNowcast:
            return (0..<24).map { ($0, 0) }
        case .ultraShortForecast:
            return (0..<24).map { ($0, 30) }
        case .shortTermForecast:
            return Self.shortTermHours.map { ($0, 0) }
        case .midTermLandForecast, .midTermTemperatureForecast, .midTermOutlook:
            return day >= Self.midTermEveningOnlyFrom ? [(18, 0)] : [(6, 0), (18, 0)]
        }
    }
}
