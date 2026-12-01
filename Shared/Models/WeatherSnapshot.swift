import Foundation

/// 현재 날씨(초단기실황 우선 + 예보 하늘상태 보완)
public struct CurrentConditions: Codable, Hashable, Sendable {
    public let observedAt: Date
    public let temperatureCelsius: Double?
    public let apparentTemperature: ApparentTemperatureValue
    public let humidityPercent: Int?
    public let precipitationType: PrecipitationType?
    public let hourlyPrecipitation: PrecipitationAmount
    public let wind: WindVector
    public let condition: WeatherCondition
    public let provenance: DataProvenance

    public init(
        observedAt: Date,
        temperatureCelsius: Double?,
        apparentTemperature: ApparentTemperatureValue,
        humidityPercent: Int?,
        precipitationType: PrecipitationType?,
        hourlyPrecipitation: PrecipitationAmount,
        wind: WindVector,
        condition: WeatherCondition,
        provenance: DataProvenance
    ) {
        self.observedAt = observedAt
        self.temperatureCelsius = temperatureCelsius
        self.apparentTemperature = apparentTemperature
        self.humidityPercent = humidityPercent
        self.precipitationType = precipitationType
        self.hourlyPrecipitation = hourlyPrecipitation
        self.wind = wind
        self.condition = condition
        self.provenance = provenance
    }

    private enum CodingKeys: String, CodingKey {
        case observedAt
        case temperatureCelsius
        case apparentTemperature
        case humidityPercent
        case precipitationType
        case hourlyPrecipitation
        case wind
        case condition
        case provenance
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let observedAt = try container.decode(Date.self, forKey: .observedAt)
        let temperatureCelsius = try container.decodeIfPresent(Double.self, forKey: .temperatureCelsius)
        let rawApparent = try container.decode(ApparentTemperatureValue.self, forKey: .apparentTemperature)
        let humidityPercent = try container.decodeIfPresent(Int.self, forKey: .humidityPercent)
        let precipitationType = try container.decodeIfPresent(PrecipitationType.self, forKey: .precipitationType)
        let hourlyPrecipitation = try container.decode(PrecipitationAmount.self, forKey: .hourlyPrecipitation)
        let wind = try container.decode(WindVector.self, forKey: .wind)
        let condition = try container.decode(WeatherCondition.self, forKey: .condition)
        let provenance = try container.decode(DataProvenance.self, forKey: .provenance)

        self.observedAt = observedAt
        self.temperatureCelsius = temperatureCelsius
        self.apparentTemperature = ApparentTemperatureCalculator.upgradedIfNeeded(
            rawApparent,
            temperatureCelsius: temperatureCelsius,
            humidityPercent: humidityPercent,
            windSpeed: wind.speed,
            at: observedAt
        )
        self.humidityPercent = humidityPercent
        self.precipitationType = precipitationType
        self.hourlyPrecipitation = hourlyPrecipitation
        self.wind = wind
        self.condition = condition
        self.provenance = provenance
    }
}

/// 시간별 예보에서 단기예보로 보완된 필드의 출처 기록
public struct SupplementedFieldProvenance: Codable, Hashable, Sendable {
    public enum Field: String, Codable, Hashable, Sendable {
        case temperature
        case sky
        case precipitationType
        case precipitationProbability
        case hourlyPrecipitation
        case hourlySnowfall
        case humidity
        case wind
        case waveHeight
    }

    public let field: Field
    public let provenance: DataProvenance

    public init(field: Field, provenance: DataProvenance) {
        self.field = field
        self.provenance = provenance
    }
}

/// 시간별 예보 슬롯(초단기예보 유효구간 우선 + 동일 시각 단기예보 결측 보완, 이후 단기예보)
public struct HourlyForecast: Codable, Hashable, Sendable, Identifiable {
    public var id: Date { validAt }

    public let validAt: Date
    public let temperatureCelsius: Double?
    public let apparentTemperature: ApparentTemperatureValue
    public let condition: WeatherCondition
    public let precipitationProbabilityPercent: Int?
    public let hourlyPrecipitation: PrecipitationAmount
    public let hourlySnowfall: SnowfallAmount
    public let humidityPercent: Int?
    public let wind: WindVector
    /// 유의파고 (`WAV`, 해안·해상 격자 제공 시 단위 m)
    public let waveHeightMeters: Double?
    public let primaryProvenance: DataProvenance
    public let supplementedFields: [SupplementedFieldProvenance]

    public init(
        validAt: Date,
        temperatureCelsius: Double?,
        apparentTemperature: ApparentTemperatureValue,
        condition: WeatherCondition,
        precipitationProbabilityPercent: Int?,
        hourlyPrecipitation: PrecipitationAmount,
        hourlySnowfall: SnowfallAmount,
        humidityPercent: Int?,
        wind: WindVector,
        waveHeightMeters: Double? = nil,
        primaryProvenance: DataProvenance,
        supplementedFields: [SupplementedFieldProvenance] = []
    ) {
        self.validAt = validAt
        self.temperatureCelsius = temperatureCelsius
        self.apparentTemperature = apparentTemperature
        self.condition = condition
        self.precipitationProbabilityPercent = precipitationProbabilityPercent
        self.hourlyPrecipitation = hourlyPrecipitation
        self.hourlySnowfall = hourlySnowfall
        self.humidityPercent = humidityPercent
        self.wind = wind
        self.waveHeightMeters = waveHeightMeters
        self.primaryProvenance = primaryProvenance
        self.supplementedFields = supplementedFields
    }

    private enum CodingKeys: String, CodingKey {
        case validAt
        case temperatureCelsius
        case apparentTemperature
        case condition
        case precipitationProbabilityPercent
        case hourlyPrecipitation
        case hourlySnowfall
        case humidityPercent
        case wind
        case waveHeightMeters
        case primaryProvenance
        case supplementedFields
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let validAt = try container.decode(Date.self, forKey: .validAt)
        let temperatureCelsius = try container.decodeIfPresent(Double.self, forKey: .temperatureCelsius)
        let rawApparent = try container.decode(ApparentTemperatureValue.self, forKey: .apparentTemperature)
        let condition = try container.decode(WeatherCondition.self, forKey: .condition)
        let precipitationProbabilityPercent = try container.decodeIfPresent(Int.self, forKey: .precipitationProbabilityPercent)
        let hourlyPrecipitation = try container.decode(PrecipitationAmount.self, forKey: .hourlyPrecipitation)
        let hourlySnowfall = try container.decode(SnowfallAmount.self, forKey: .hourlySnowfall)
        let humidityPercent = try container.decodeIfPresent(Int.self, forKey: .humidityPercent)
        let wind = try container.decode(WindVector.self, forKey: .wind)
        let waveHeightMeters = try container.decodeIfPresent(Double.self, forKey: .waveHeightMeters)
        let primaryProvenance = try container.decode(DataProvenance.self, forKey: .primaryProvenance)
        let supplementedFields = try container.decodeIfPresent([SupplementedFieldProvenance].self, forKey: .supplementedFields) ?? []

        self.validAt = validAt
        self.temperatureCelsius = temperatureCelsius
        self.apparentTemperature = ApparentTemperatureCalculator.upgradedIfNeeded(
            rawApparent,
            temperatureCelsius: temperatureCelsius,
            humidityPercent: humidityPercent,
            windSpeed: wind.speed,
            at: validAt
        )
        self.condition = condition
        self.precipitationProbabilityPercent = precipitationProbabilityPercent
        self.hourlyPrecipitation = hourlyPrecipitation
        self.hourlySnowfall = hourlySnowfall
        self.humidityPercent = humidityPercent
        self.wind = wind
        self.waveHeightMeters = waveHeightMeters
        self.primaryProvenance = primaryProvenance
        self.supplementedFields = supplementedFields
    }
}

/// 일별 최저·최고 기온의 산출 근거
public enum TemperatureExtremaSource: Codable, Hashable, Sendable {
    /// 단기예보 공식 `TMN` / `TMX` 제공값
    case shortTermDailyExtrema
    /// 해당 날짜의 단기예보 충분한 시간대 슬롯(최소 8개 슬롯 이상, 오전·오후 포함)에서 도출
    case shortTermFullDaySlots(slotCount: Int)
    /// 중기기온예보(`getMidTa`) 도시별 값
    case midTermRegional(temperatureRegId: String)
}

/// 일별 최저 또는 최고 기온 (중기예보 오차 범위 포함)
public struct TemperatureExtrema: Codable, Hashable, Sendable {
    public let valueCelsius: Double
    /// 중기기온예보 하한 편차 (`taMinLow` / `taMaxLow`)
    public let lowMarginCelsius: Double?
    /// 중기기온예보 상한 편차 (`taMinHigh` / `taMaxHigh`)
    public let highMarginCelsius: Double?
    public let source: TemperatureExtremaSource
    public let provenance: DataProvenance

    public init(
        valueCelsius: Double,
        lowMarginCelsius: Double? = nil,
        highMarginCelsius: Double? = nil,
        source: TemperatureExtremaSource,
        provenance: DataProvenance
    ) {
        self.valueCelsius = valueCelsius
        self.lowMarginCelsius = lowMarginCelsius
        self.highMarginCelsius = highMarginCelsius
        self.source = source
        self.provenance = provenance
    }
}

/// 반일(오전·오후) 날씨 및 강수확률
public struct HalfDayForecast: Codable, Hashable, Sendable {
    public let condition: WeatherCondition
    public let precipitationProbabilityPercent: Int?

    public init(condition: WeatherCondition, precipitationProbabilityPercent: Int?) {
        self.condition = condition
        self.precipitationProbabilityPercent = precipitationProbabilityPercent
    }
}

/// 일별 예보의 공간 해상도 표시
public enum ForecastSpatialResolution: Codable, Hashable, Sendable {
    case grid5km(GridCoordinate)
    case regionalMidTerm(landRegId: String, temperatureRegId: String)
    case mergedGridAndRegional(grid: GridCoordinate, landRegId: String, temperatureRegId: String)
}

/// KST 날짜 단위 일별 예보
public struct DailyForecast: Codable, Hashable, Sendable, Identifiable {
    public var id: String { dateKST }

    /// KST 날짜 문자열 (`yyyy-MM-dd`)
    public let dateKST: String
    /// KST 자정 시각
    public let startOfDayKST: Date
    public let resolution: ForecastSpatialResolution
    public let minTemperature: TemperatureExtrema?
    public let maxTemperature: TemperatureExtrema?
    public let morning: HalfDayForecast?
    public let afternoon: HalfDayForecast?
    public let allDayCondition: WeatherCondition?
    public let maxPrecipitationProbabilityPercent: Int?
    public let provenances: [DataProvenance]

    public init(
        dateKST: String,
        startOfDayKST: Date,
        resolution: ForecastSpatialResolution,
        minTemperature: TemperatureExtrema?,
        maxTemperature: TemperatureExtrema?,
        morning: HalfDayForecast?,
        afternoon: HalfDayForecast?,
        allDayCondition: WeatherCondition?,
        maxPrecipitationProbabilityPercent: Int?,
        provenances: [DataProvenance]
    ) {
        self.dateKST = dateKST
        self.startOfDayKST = startOfDayKST
        self.resolution = resolution
        self.minTemperature = minTemperature
        self.maxTemperature = maxTemperature
        self.morning = morning
        self.afternoon = afternoon
        self.allDayCondition = allDayCondition
        self.maxPrecipitationProbabilityPercent = maxPrecipitationProbabilityPercent
        self.provenances = provenances
    }
}

/// 중기 기상전망 텍스트 (`getMidFcst`의 `wfSv`)
public struct MidTermOutlook: Codable, Hashable, Sendable {
    public let stationId: String
    public let summaryText: String
    public let provenance: DataProvenance

    public init(stationId: String, summaryText: String, provenance: DataProvenance) {
        self.stationId = stationId
        self.summaryText = summaryText
        self.provenance = provenance
    }
}

/// 단기예보 버전 정보 (`getFcstVersion`)
public struct KMAForecastVersion: Codable, Hashable, Sendable {
    public let fileType: String
    public let version: String
    public let fetchedAt: Date

    public init(fileType: String, version: String, fetchedAt: Date) {
        self.fileType = fileType
        self.version = version
        self.fetchedAt = fetchedAt
    }
}

/// 섹션별 실패 원인 분류
public enum WeatherFailureKind: Codable, Hashable, Sendable {
    case notRequested
    case noData
    case unsupportedGrid
    case networkUnavailable
    case timeout
    case rateLimited(retryAfterSeconds: Int?)
    case authOrConfigurationFailure
    case temporaryUpstreamFailure
    case invalidResponse
}

/// 섹션별 제공 상태
public enum WeatherSectionAvailability: Codable, Hashable, Sendable {
    case available
    case partial(reason: WeatherFailureKind)
    case cachedFallback(reason: WeatherFailureKind)
    case unavailable(reason: WeatherFailureKind)
}

public struct WeatherSectionStatuses: Codable, Hashable, Sendable {
    public var current: WeatherSectionAvailability
    public var hourly: WeatherSectionAvailability
    public var daily: WeatherSectionAvailability
    public var midTermOutlook: WeatherSectionAvailability

    public init(
        current: WeatherSectionAvailability,
        hourly: WeatherSectionAvailability,
        daily: WeatherSectionAvailability,
        midTermOutlook: WeatherSectionAvailability
    ) {
        self.current = current
        self.hourly = hourly
        self.daily = daily
        self.midTermOutlook = midTermOutlook
    }
}

/// 앱과 위젯이 공통 사용하는 정규화된 날씨 스냅샷
public struct WeatherSnapshot: Codable, Hashable, Sendable {
    public static let currentSchemaVersion: Int = 1

    public let schemaVersion: Int
    public let grid: GridCoordinate
    public let midTermRegion: MidTermRegionCode?
    public let generatedAt: Date
    public let current: CurrentConditions?
    public let hourly: [HourlyForecast]
    public let daily: [DailyForecast]
    public let midTermOutlook: MidTermOutlook?
    public let sectionStatuses: WeatherSectionStatuses

    public init(
        schemaVersion: Int = WeatherSnapshot.currentSchemaVersion,
        grid: GridCoordinate,
        midTermRegion: MidTermRegionCode?,
        generatedAt: Date,
        current: CurrentConditions?,
        hourly: [HourlyForecast],
        daily: [DailyForecast],
        midTermOutlook: MidTermOutlook?,
        sectionStatuses: WeatherSectionStatuses
    ) {
        self.schemaVersion = schemaVersion
        self.grid = grid
        self.midTermRegion = midTermRegion
        self.generatedAt = generatedAt
        self.current = current
        self.hourly = hourly
        self.daily = daily
        self.midTermOutlook = midTermOutlook
        self.sectionStatuses = sectionStatuses
    }

    /// 스냅샷 내 어느 한 섹션이라도 Mock 픽스처 기반인지 여부
    public var containsMockData: Bool {
        if current?.provenance.isMockData == true { return true }
        if current?.condition.skyProvenance?.isMockData == true { return true }
        if hourly.contains(where: { $0.primaryProvenance.isMockData || $0.supplementedFields.contains(where: \.provenance.isMockData) }) {
            return true
        }
        if daily.contains(where: { $0.provenances.contains(where: \.isMockData) }) {
            return true
        }
        if midTermOutlook?.provenance.isMockData == true { return true }
        return false
    }
}

/// 게이트웨이 전송 응답 계약 (`GET /v1/weather?nx=…&ny=…`)
public struct WeatherGatewayResponse: Codable, Hashable, Sendable {
    public let schemaVersion: Int
    public let snapshot: WeatherSnapshot
    public let etag: String?

    public init(
        schemaVersion: Int = WeatherSnapshot.currentSchemaVersion,
        snapshot: WeatherSnapshot,
        etag: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.snapshot = snapshot
        self.etag = etag
    }
}

/// 실황 신선도 상태 (`ARCHITECTURE.md`: 90분 경과 시 오래된 자료 표시, 6시간 경과 시 현재값 숨김)
public enum CurrentConditionsFreshness: Codable, Hashable, Sendable {
    case fresh(ageSeconds: TimeInterval)
    case stale(ageSeconds: TimeInterval)
    case expiredHidden(ageSeconds: TimeInterval)
    case missing
}

/// 기준 시각에서 평가한 스냅샷 최신성 및 노출 가능 데이터 뷰
public struct SnapshotFreshnessEvaluation: Hashable, Sendable {
    public let evaluatedAt: Date
    public let currentFreshness: CurrentConditionsFreshness
    /// 6시간이 지난 실황은 자동으로 `nil` 처리하여 화면·위젯 노출을 차단한다.
    public let visibleCurrentConditions: CurrentConditions?
    /// 유효 시각이 이미 지난 슬롯을 제외한 시간별 예보 목록
    public let upcomingHourlyForecasts: [HourlyForecast]
    /// 오늘(KST) 이후 유효한 일별 예보 목록
    public let upcomingDailyForecasts: [DailyForecast]
    /// 기대하는 최신 회차가 아직 없거나 갱신에 실패하여 저장 자료 표기를 붙여야 하는지 여부
    public let showsSavedDataIndicator: Bool

    public init(
        evaluatedAt: Date,
        currentFreshness: CurrentConditionsFreshness,
        visibleCurrentConditions: CurrentConditions?,
        upcomingHourlyForecasts: [HourlyForecast],
        upcomingDailyForecasts: [DailyForecast],
        showsSavedDataIndicator: Bool
    ) {
        self.evaluatedAt = evaluatedAt
        self.currentFreshness = currentFreshness
        self.visibleCurrentConditions = visibleCurrentConditions
        self.upcomingHourlyForecasts = upcomingHourlyForecasts
        self.upcomingDailyForecasts = upcomingDailyForecasts
        self.showsSavedDataIndicator = showsSavedDataIndicator
    }
}

public enum WeatherFreshnessPolicy {
    public static let nowcastStaleThresholdSeconds: TimeInterval = 90 * 60
    public static let nowcastHideThresholdSeconds: TimeInterval = 6 * 3600

    public static func evaluate(
        snapshot: WeatherSnapshot,
        at referenceDate: Date,
        lastRefreshSucceeded: Bool,
        expectedLatestIssuedAtByProduct: [WeatherProduct: Date] = [:]
    ) -> SnapshotFreshnessEvaluation {
        let currentFreshness: CurrentConditionsFreshness
        let visibleCurrent: CurrentConditions?

        if let current = snapshot.current {
            let age = max(0, referenceDate.timeIntervalSince(current.observedAt))
            if age > nowcastHideThresholdSeconds {
                currentFreshness = .expiredHidden(ageSeconds: age)
                visibleCurrent = nil
            } else if age > nowcastStaleThresholdSeconds {
                currentFreshness = .stale(ageSeconds: age)
                visibleCurrent = current
            } else {
                currentFreshness = .fresh(ageSeconds: age)
                visibleCurrent = current
            }
        } else {
            currentFreshness = .missing
            visibleCurrent = nil
        }

        // 유효 시각이 지난 시간별 슬롯 제외 (`validAt >= referenceDate`)
        let upcomingHourly = snapshot.hourly.filter { $0.validAt >= referenceDate }

        // KST 오늘 자정 기준 지나간 날짜 제외
        let todayStartKST = KMACalendar.startOfDayKST(for: referenceDate)
        let endOfDailyWindow = KMACalendar.addingDaysKST(10, to: todayStartKST)
        let dailyWindow = todayStartKST..<endOfDailyWindow
        var seenDays = Set<Date>()
        let upcomingDaily = snapshot.daily
            .filter { dailyWindow.contains($0.startOfDayKST) && seenDays.insert($0.startOfDayKST).inserted }
            .sorted { $0.startOfDayKST < $1.startOfDayKST }

        var missingExpectedLatestCycle = false
        if let expectedShortTerm = expectedLatestIssuedAtByProduct[.shortTermForecast] {
            let latestShortTermIssued = snapshot.hourly
                .filter { $0.primaryProvenance.product == .shortTermForecast }
                .map(\.primaryProvenance.issuedAt)
                .max()
            if let latestShortTermIssued, latestShortTermIssued < expectedShortTerm {
                missingExpectedLatestCycle = true
            }
        }
        if let expectedUltra = expectedLatestIssuedAtByProduct[.ultraShortForecast] {
            let latestUltraIssued = snapshot.hourly
                .filter { $0.primaryProvenance.product == .ultraShortForecast }
                .map(\.primaryProvenance.issuedAt)
                .max()
            if let latestUltraIssued, latestUltraIssued < expectedUltra {
                missingExpectedLatestCycle = true
            }
        }

        let hasCachedFallbackStatus: Bool = {
            let statuses = [
                snapshot.sectionStatuses.current,
                snapshot.sectionStatuses.hourly,
                snapshot.sectionStatuses.daily,
            ]
            return statuses.contains {
                if case .cachedFallback = $0 { return true }
                return false
            }
        }()

        let showsSavedIndicator = !lastRefreshSucceeded || missingExpectedLatestCycle || hasCachedFallbackStatus

        return SnapshotFreshnessEvaluation(
            evaluatedAt: referenceDate,
            currentFreshness: currentFreshness,
            visibleCurrentConditions: visibleCurrent,
            upcomingHourlyForecasts: upcomingHourly,
            upcomingDailyForecasts: upcomingDaily,
            showsSavedDataIndicator: showsSavedIndicator
        )
    }
}
