import Foundation
import SwiftUI
import WidgetKit

/// 특정 타임라인 시각(`entryDate`)에 맞게 투영된 위젯 표시용 날씨 데이터
public struct ProjectedWidgetWeather: Equatable, Sendable {
    public let temperatureCelsius: Double?
    /// 실황이 6시간을 초과했거나 미래 시간대 엔트리여서 예보 기온으로 대체 표시 중인지 여부
    public let isForecastDerivedTemperature: Bool
    public let condition: WeatherCondition?
    public let highTemperatureCelsius: Double?
    public let lowTemperatureCelsius: Double?
    /// 관측된 강수량이 있을 때 간결하게 노출하는 문자열
    public let precipitationHeadline: String?
    /// 홈 Medium/Large 위젯용 향후 시간별 슬롯(최대 6개)
    public let hourlySlots: [HourlyForecast]
    /// 홈 Large 위젯용 향후 일별 슬롯(최대 5일)
    /// 타임라인 엔트리의 KST 날짜 이후 최대 5일의 예보.
    public let dailyForecasts: [DailyForecast]
    /// 오프라인 폴백이거나 실황 관측 후 90분이 지난 오래된 자료 여부
    public let isStaleOrSavedData: Bool
    public let isMockData: Bool
    public let dataTimestamp: Date?
    public let currentConditions: CurrentConditions?
    public let todayForecast: DailyForecast?

    public init(
        temperatureCelsius: Double?,
        isForecastDerivedTemperature: Bool,
        condition: WeatherCondition?,
        highTemperatureCelsius: Double?,
        lowTemperatureCelsius: Double?,
        precipitationHeadline: String?,
        hourlySlots: [HourlyForecast],
        dailyForecasts: [DailyForecast],
        isStaleOrSavedData: Bool,
        isMockData: Bool,
        dataTimestamp: Date?,
        currentConditions: CurrentConditions? = nil,
        todayForecast: DailyForecast? = nil
    ) {
        self.temperatureCelsius = temperatureCelsius
        self.isForecastDerivedTemperature = isForecastDerivedTemperature
        self.condition = condition
        self.highTemperatureCelsius = highTemperatureCelsius
        self.lowTemperatureCelsius = lowTemperatureCelsius
        self.precipitationHeadline = precipitationHeadline
        self.hourlySlots = hourlySlots
        self.dailyForecasts = dailyForecasts
        self.isStaleOrSavedData = isStaleOrSavedData
        self.isMockData = isMockData
        self.dataTimestamp = dataTimestamp
        self.currentConditions = currentConditions
        self.todayForecast = todayForecast
    }
}

/// 홈·잠금 화면 모든 위젯 패밀리가 공통 소비하는 타임라인 엔트리
public struct WeatherWidgetEntry: TimelineEntry, Equatable, Sendable {
    public enum ContentState: Equatable, Sendable {
        case loaded(ProjectedWidgetWeather)
        case needsAPIKey
        case needsLocationAuthorization(message: String)
        case unavailable(message: String)
    }

    public let date: Date
    public let locationTitle: String
    public let isCurrentLocation: Bool
    public let isReducedAccuracy: Bool
    public let deepLinkURL: URL
    public let temperatureUnit: TemperatureUnit
    public let contentState: ContentState
    public let lockScreenMetric: LockScreenWeatherMetric?
    public let windSpeedUnit: WindSpeedUnit

    public init(
        date: Date,
        locationTitle: String,
        isCurrentLocation: Bool,
        isReducedAccuracy: Bool = false,
        deepLinkURL: URL,
        temperatureUnit: TemperatureUnit = .celsius,
        contentState: ContentState,
        lockScreenMetric: LockScreenWeatherMetric? = nil,
        windSpeedUnit: WindSpeedUnit = .metersPerSecond
    ) {
        self.date = date
        self.locationTitle = locationTitle
        self.isCurrentLocation = isCurrentLocation
        self.isReducedAccuracy = isReducedAccuracy
        self.deepLinkURL = deepLinkURL
        self.temperatureUnit = temperatureUnit
        self.contentState = contentState
        self.lockScreenMetric = lockScreenMetric
        self.windSpeedUnit = windSpeedUnit
    }

    public func forLockScreen(_ metric: LockScreenWeatherMetric, windSpeedUnit: WindSpeedUnit) -> Self {
        var url = deepLinkURL
        if case .loaded = contentState, metric != .conditions,
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "metric", value: metric.rawValue)]
            url = components.url ?? url
        }
        return Self(date: date, locationTitle: locationTitle, isCurrentLocation: isCurrentLocation,
                    isReducedAccuracy: isReducedAccuracy, deepLinkURL: url, temperatureUnit: temperatureUnit,
                    contentState: contentState, lockScreenMetric: metric, windSpeedUnit: windSpeedUnit)
    }

    public var projectedWeather: ProjectedWidgetWeather? {
        if case .loaded(let weather) = contentState {
            return weather
        }
        return nil
    }

    public var isDaytimeKST: Bool {
        WeatherSceneTheme.isDaytimeKST(at: date)
    }

    public func sceneTheme(for colorScheme: ColorScheme) -> WeatherSceneTheme {
        WeatherSceneTheme.resolve(
            condition: projectedWeather?.condition,
            at: date,
            colorScheme: colorScheme
        )
    }

    /// 위젯 갤러리 자리표시자(Placeholder)용 정적 샘플 엔트리
    public static func placeholder(at date: Date = Date()) -> WeatherWidgetEntry {
        let hourBase = KMACalendar.startOfDayKST(for: date)
        let prov = DataProvenance(
            product: .shortTermForecast,
            issuedAt: date,
            validAt: date,
            fetchedAt: date,
            isMockData: true
        )
        let clear = WeatherCondition(sky: .clear, precipitation: PrecipitationType.none)
        let partly = WeatherCondition(sky: .partlyCloudy, precipitation: PrecipitationType.none)

        let hourly: [HourlyForecast] = (0..<6).map { idx in
            let validAt = KMACalendar.addingHoursKST(9 + idx, to: hourBase)
            return HourlyForecast(
                validAt: validAt,
                temperatureCelsius: Double(7 + (idx % 3)),
                apparentTemperature: .unavailable,
                condition: idx < 3 ? clear : partly,
                precipitationProbabilityPercent: idx >= 4 ? 20 : 0,
                hourlyPrecipitation: .none,
                hourlySnowfall: .none,
                humidityPercent: 50,
                wind: WindVector(directionDegrees: 315, speed: .metersPerSecond(2.0)),
                primaryProvenance: prov
            )
        }

        let grid = GridCoordinate(nx: 60, ny: 127)!
        let daily: [DailyForecast] = (0...5).map { offset in
            let dayStart = KMACalendar.addingDaysKST(offset, to: hourBase)
            return DailyForecast(
                dateKST: KMACalendar.isoDateStringKST(for: dayStart),
                startOfDayKST: dayStart,
                resolution: .grid5km(grid),
                minTemperature: TemperatureExtrema(valueCelsius: Double(1 + offset % 2), source: .shortTermDailyExtrema, provenance: prov),
                maxTemperature: TemperatureExtrema(valueCelsius: Double(10 + offset % 3), source: .shortTermDailyExtrema, provenance: prov),
                morning: HalfDayForecast(condition: clear, precipitationProbabilityPercent: 10),
                afternoon: HalfDayForecast(condition: partly, precipitationProbabilityPercent: 20),
                allDayCondition: partly,
                maxPrecipitationProbabilityPercent: 20,
                provenances: [prov]
            )
        }

        let sample = ProjectedWidgetWeather(
            temperatureCelsius: 7.0,
            isForecastDerivedTemperature: false,
            condition: clear,
            highTemperatureCelsius: 10.0,
            lowTemperatureCelsius: 1.0,
            precipitationHeadline: nil,
            hourlySlots: hourly,
            dailyForecasts: Array(daily.dropFirst()),
            isStaleOrSavedData: false,
            isMockData: true,
            dataTimestamp: date,
            todayForecast: daily.first
        )

        return WeatherWidgetEntry(
            date: date,
            locationTitle: "서울특별시",
            isCurrentLocation: false,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.location("kr.seoul").url,
            contentState: .loaded(sample)
        )
    }
}
