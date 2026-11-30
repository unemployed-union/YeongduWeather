import Foundation

/// A local projection of one existing load result. Selecting dates never starts a request.
struct ForecastDetailData {
    let referenceDate: Date
    let dateOptions: [Date]
    private let forecasts: [Date: [HourlyForecast]]
    private let daily: [Date: DailyForecast]
    private let observation: CurrentConditions?
    let visibleCurrent: CurrentConditions?
    let isMock: Bool
    let isSaved: Bool

    var today: Date { KMACalendar.startOfDayKST(for: referenceDate) }

    init(result: WeatherLoadResult) {
        referenceDate = result.freshness.evaluatedAt
        let today = KMACalendar.startOfDayKST(for: result.freshness.evaluatedAt)
        visibleCurrent = result.freshness.visibleCurrentConditions.flatMap {
            KMACalendar.startOfDayKST(for: $0.observedAt) == today && $0.observedAt <= result.freshness.evaluatedAt
                ? $0 : nil
        }
        observation = result.snapshot.current.flatMap { $0.observedAt <= result.freshness.evaluatedAt ? $0 : nil }
        isMock = result.snapshot.containsMockData
        isSaved = result.freshness.showsSavedDataIndicator
        forecasts = Dictionary(grouping: result.snapshot.hourly.sorted { $0.validAt < $1.validAt }) {
            KMACalendar.startOfDayKST(for: $0.validAt)
        }
        daily = Dictionary(result.snapshot.daily.map { ($0.startOfDayKST, $0) }, uniquingKeysWith: { first, _ in first })
        var options = Set(daily.keys).union(forecasts.keys)
        options.insert(today)
        options.insert(KMACalendar.addingDaysKST(-1, to: today))
        if let observation { options.insert(KMACalendar.startOfDayKST(for: observation.observedAt)) }
        dateOptions = options.sorted()
    }

    func day(at start: Date) -> ForecastDetailDay {
        let current = observation.flatMap { KMACalendar.startOfDayKST(for: $0.observedAt) == start ? $0 : nil }
        return ForecastDetailDay(start: start, daily: daily[start], hourly: forecasts[start] ?? [], observation: current)
    }
}

struct ForecastDetailDay {
    let start: Date
    let daily: DailyForecast?
    let hourly: [HourlyForecast]
    let observation: CurrentConditions?

    var end: Date { KMACalendar.addingDaysKST(1, to: start) }
    var hasData: Bool { daily != nil || !hourly.isEmpty || observation != nil }

    func samples(for metric: ForecastDetailMetric, preferences: WeatherPreferences) -> [ForecastDetailSample] {
        var samples: [Date: ForecastDetailSample] = [:]
        for forecast in hourly {
            let reading = ForecastDetailReading.forecast(forecast)
            if let value = metric.numericValue(in: reading, preferences: preferences) {
                samples[reading.date] = ForecastDetailSample(reading: reading, value: value)
            }
        }
        if let observation {
            let reading = ForecastDetailReading.observed(observation)
            if let value = metric.numericValue(in: reading, preferences: preferences) {
                samples[reading.date] = ForecastDetailSample(reading: reading, value: value)
            }
        }
        return samples.values.sorted { $0.id < $1.id }
    }

    var representativeCondition: WeatherCondition? {
        daily?.allDayCondition ?? daily?.afternoon?.condition ?? daily?.morning?.condition
            ?? observation?.condition
            ?? hourly.min { abs($0.validAt.timeIntervalSince(start) - 43_200)
                < abs($1.validAt.timeIntervalSince(start) - 43_200) }?.condition
    }
}

enum ForecastDetailReading {
    case observed(CurrentConditions)
    case forecast(HourlyForecast)

    var date: Date {
        switch self {
        case .observed(let value): value.observedAt
        case .forecast(let value): value.validAt
        }
    }

    var isObserved: Bool {
        if case .observed = self { return true }
        return false
    }

    var condition: WeatherCondition {
        switch self {
        case .observed(let value): value.condition
        case .forecast(let value): value.condition
        }
    }

    var apparent: ApparentTemperatureValue {
        switch self {
        case .observed(let value): value.apparentTemperature
        case .forecast(let value): value.apparentTemperature
        }
    }

    var precipitation: PrecipitationAmount {
        switch self {
        case .observed(let value): value.hourlyPrecipitation
        case .forecast(let value): value.hourlyPrecipitation
        }
    }

    var wind: WindVector {
        switch self {
        case .observed(let value): value.wind
        case .forecast(let value): value.wind
        }
    }
}

enum ForecastDetailMetric: String, CaseIterable, Identifiable {
    case temperature, apparent, probability, precipitation, wind, humidity, snow, wave

    var id: Self { self }

    var title: String {
        switch self {
        case .temperature: "기온"
        case .apparent: "체감온도"
        case .probability: "강수확률"
        case .precipitation: "1시간 강수량"
        case .wind: "바람"
        case .humidity: "습도"
        case .snow: "1시간 신적설"
        case .wave: "유의파고"
        }
    }

    var icon: String {
        switch self {
        case .temperature, .apparent: "thermometer.medium"
        case .probability: "umbrella"
        case .precipitation: "drop"
        case .wind: "wind"
        case .humidity: "humidity"
        case .snow: "snowflake"
        case .wave: "water.waves"
        }
    }

    var isTemperature: Bool { self == .temperature || self == .apparent }
    var isPercentage: Bool { self == .probability || self == .humidity }
    var usesBars: Bool { self == .precipitation || self == .snow }

    func unit(in preferences: WeatherPreferences) -> String {
        switch self {
        case .temperature, .apparent: preferences.temperatureUnit.symbol
        case .probability, .humidity: "%"
        case .precipitation: "mm"
        case .wind: preferences.windSpeedUnit.symbol
        case .snow: "cm"
        case .wave: "m"
        }
    }

    func numericValue(in reading: ForecastDetailReading, preferences: WeatherPreferences) -> Double? {
        let forecast: HourlyForecast?
        let current: CurrentConditions?
        switch reading {
        case .observed(let value): (forecast, current) = (nil, value)
        case .forecast(let value): (forecast, current) = (value, nil)
        }

        let value: Double?
        switch self {
        case .temperature:
            value = (current?.temperatureCelsius ?? forecast?.temperatureCelsius)
                .map { preferences.temperatureUnit.convert(fromCelsius: $0) }
        case .apparent:
            value = reading.apparent.celsiusValue.map { preferences.temperatureUnit.convert(fromCelsius: $0) }
        case .probability:
            value = forecast?.precipitationProbabilityPercent.map(Double.init)
        case .precipitation:
            switch reading.precipitation {
            case .none: value = 0
            case .millimeters(let amount): value = amount
            default: value = nil
            }
        case .wind:
            value = reading.wind.speed.exactMetersPerSecond.map { preferences.windSpeedUnit.convert(fromMetersPerSecond: $0) }
        case .humidity:
            value = (current?.humidityPercent ?? forecast?.humidityPercent).map(Double.init)
        case .snow:
            switch forecast?.hourlySnowfall {
            case .some(.none): value = 0
            case .some(.centimeters(let amount)): value = amount
            default: value = nil
            }
        case .wave:
            value = forecast?.waveHeightMeters
        }
        return value.flatMap { $0.isFinite ? $0 : nil }
    }
}

struct ForecastDetailSample: Identifiable {
    var id: Date { reading.date }
    let reading: ForecastDetailReading
    let value: Double

    static func nearest(to time: Date, in samples: [Self]) -> Self? {
        let nearest = samples.min { abs($0.id.timeIntervalSince(time)) < abs($1.id.timeIntervalSince(time)) }
        return nearest.flatMap { abs($0.id.timeIntervalSince(time)) <= 30 * 60 ? $0 : nil }
    }
}

/// Stable source groups prevent the chart from joining gaps or connecting a forecast to an observation.
struct ForecastDetailSeries: Identifiable {
    var id: Date { samples[0].id }
    var samples: [ForecastDetailSample]
    let isPastForecast: Bool

    static func make(from samples: [ForecastDetailSample], now: Date) -> [Self] {
        var groups: [Self] = []
        for sample in samples {
            let pastForecast = !sample.reading.isObserved && sample.id < now
            if let previous = groups.last?.samples.last,
               sample.id.timeIntervalSince(previous.id) <= 3600,
               previous.reading.isObserved == sample.reading.isObserved,
               groups.last?.isPastForecast == pastForecast {
                groups[groups.count - 1].samples.append(sample)
            } else {
                groups.append(Self(samples: [sample], isPastForecast: pastForecast))
            }
        }
        return groups
    }

    static func gaps(in bounds: Range<Date>, samples: [ForecastDetailSample]) -> [Range<Date>] {
        var gaps: [Range<Date>] = []
        var coveredThrough = bounds.lowerBound
        for sample in samples {
            let start = max(bounds.lowerBound, sample.id.addingTimeInterval(-1800))
            let end = min(bounds.upperBound, sample.id.addingTimeInterval(1800))
            if start > coveredThrough { gaps.append(coveredThrough..<start) }
            coveredThrough = max(coveredThrough, end)
        }
        if coveredThrough < bounds.upperBound { gaps.append(coveredThrough..<bounds.upperBound) }
        return gaps
    }
}
