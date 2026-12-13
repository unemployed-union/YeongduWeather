import Foundation

struct ForecastDetailRequest: Identifiable {
    let id = UUID()
    let locationName: String
    let initialDay: Date
    let data: ForecastDetailData
    var initialTopic: ForecastDetailTopic = .conditions
    var initialTime: Date? = nil
}

/// Local detail projection of the latest snapshot and, when available, today's history.
struct ForecastDetailData {
    let grid: GridCoordinate
    let referenceDate: Date
    let updatedAt: Date
    let outlook: MidTermOutlook?
    let dateOptions: [Date]
    private let forecasts: [Date: [HourlyForecast]]
    private let daily: [Date: DailyForecast]
    private let observation: CurrentConditions?
    let visibleCurrent: CurrentConditions?
    let isMock: Bool
    let isSaved: Bool

    var today: Date { KMACalendar.startOfDayKST(for: referenceDate) }

    init(result: WeatherLoadResult, referenceDate: Date? = nil) {
        grid = result.snapshot.grid
        let referenceDate = referenceDate ?? result.freshness.evaluatedAt
        self.referenceDate = referenceDate
        updatedAt = result.snapshot.generatedAt
        outlook = result.snapshot.midTermOutlook
        let today = KMACalendar.startOfDayKST(for: referenceDate)
        visibleCurrent = result.freshness.visibleCurrentConditions.flatMap {
            KMACalendar.startOfDayKST(for: $0.observedAt) == today && $0.observedAt <= referenceDate
                ? $0 : nil
        }
        observation = result.snapshot.current.flatMap { $0.observedAt <= referenceDate ? $0 : nil }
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

    func day(at start: Date, history: WeatherDayHistory? = nil) -> ForecastDetailDay {
        let current = observation.flatMap { KMACalendar.startOfDayKST(for: $0.observedAt) == start ? $0 : nil }
        return ForecastDetailDay(start: start, daily: daily[start], hourly: forecasts[start] ?? [],
                                 observation: current, today: today, history: history?.day == start ? history : nil,
                                 referenceDate: referenceDate)
    }

    var temperatureSpan: (min: Double, max: Double)? {
        guard let low = daily.values.compactMap({ $0.minTemperature?.valueCelsius }).min(),
              let high = daily.values.compactMap({ $0.maxTemperature?.valueCelsius }).max(), low <= high else { return nil }
        return (low == high ? low - 1 : low, low == high ? high + 1 : high)
    }

    /// 표시 가능한 전체 날짜의 유효 체감온도 범위를 기준으로 막대 그래프의 공통 스케일(°C)을 계산한다.
    func apparentTemperatureSpan(history: WeatherDayHistory?) -> (min: Double, max: Double)? {
        let ranges = dateOptions.compactMap { day(at: $0, history: history).apparentTemperatureRange }
        guard let low = ranges.map(\.minCelsius).min(),
              let high = ranges.map(\.maxCelsius).max(),
              low <= high else {
            return nil
        }
        return (low == high ? low - 1 : low, low == high ? high + 1 : high)
    }

    func supports(_ topic: ForecastDetailTopic, preferences: WeatherPreferences, history: WeatherDayHistory? = nil) -> Bool {
        switch topic {
        case .conditions, .temperature, .warnings: return true
        case .outlook: return outlook != nil
        case .sunrise: return false
        case .lightning: return forecasts.values.contains { $0.contains { $0.condition.lightning?.forecastText != nil } }
        default:
            guard let metric = topic.primaryMetric else { return false }
            return dateOptions.contains { day(at: $0, history: history).availability(for: metric, preferences: preferences) != .unavailable }
        }
    }
}

struct ForecastDetailDay {
    let start: Date
    let daily: DailyForecast?
    let hourly: [HourlyForecast]
    let observation: CurrentConditions?
    let observations: [Date: CurrentConditions]
    private let archivedForecasts: [Date: [HourlyForecast]]
    private let liveForecasts: [Date: HourlyForecast]
    private let referenceDate: Date?
    private let usesHistory: Bool
    let times: [Date]

    var end: Date { KMACalendar.addingDaysKST(1, to: start) }
    var finalForecastHour: Date { KMACalendar.addingHoursKST(23, to: start) }
    var hasData: Bool { daily != nil || !hourly.isEmpty || !observations.isEmpty }

    var timedConditions: [(time: Date, condition: WeatherCondition)] {
        times.compactMap { time in
            let condition = condition(at: time)
            return condition.representativeSummary == .unknown ? nil : (time, condition)
        }
    }

    func chartTimeDomain(samples: [ForecastDetailSample], now: Date) -> ClosedRange<Date> {
        let finalHour = finalForecastHour
        let lateHours = finalHour..<end
        let lateSample = samples.lazy.map(\.id).filter { lateHours.contains($0) }.max() ?? finalHour
        let current = lateHours.contains(now) ? now : finalHour
        return start...max(lateSample, current)
    }

    init(start: Date, daily: DailyForecast?, hourly: [HourlyForecast], observation: CurrentConditions?, today: Date? = nil,
         history: WeatherDayHistory? = nil, referenceDate: Date? = nil) {
        let bounds = start..<KMACalendar.addingDaysKST(1, to: start)
        let inDay = hourly.filter { bounds.contains($0.validAt) }
        self.start = start
        self.daily = daily
        let isFuture = today.map { start > $0 } ?? false
        let live = isFuture && !inDay.isEmpty && inDay.allSatisfy { $0.validAt == start } ? [] : inDay
        let byTime = Dictionary(live.map { ($0.validAt, $0) }, uniquingKeysWith: { first, _ in first })
        let archived = Dictionary(grouping: (history?.forecasts ?? []).filter { bounds.contains($0.validAt) }, by: \.validAt)
        liveForecasts = byTime
        archivedForecasts = archived
        // Keep one row per valid time for existing daily summaries and non-chart lists.
        self.hourly = (live + archived.compactMap { time, forecasts in
            guard byTime[time] == nil else { return nil }
            return forecasts.max { $0.primaryProvenance.issuedAt < $1.primaryProvenance.issuedAt }
        }).sorted { $0.validAt < $1.validAt }
        let current = observation.flatMap { bounds.contains($0.observedAt) ? $0 : nil }
        self.observation = current
        var observations = history?.observations.filter { bounds.contains($0.key) && $0.key <= (referenceDate ?? .distantFuture) } ?? [:]
        if let current, observations[current.observedAt].map({ $0.provenance.fetchedAt > current.provenance.fetchedAt }) != true {
            observations[current.observedAt] = current
        }
        self.observations = observations
        self.times = Set(byTime.keys).union(archived.keys).union(observations.keys).sorted()
        self.referenceDate = referenceDate
        self.usesHistory = history != nil
    }

    private func forecast(at time: Date, field: (HourlyForecast) -> DataProvenance,
                          matching predicate: (HourlyForecast) -> Bool) -> HourlyForecast? {
        let live = liveForecasts[time]
        if (!usesHistory || time > (referenceDate ?? .distantFuture)), let live, predicate(live) { return live }
        return ((archivedForecasts[time] ?? []) + (live.map { [$0] } ?? []))
            .filter { predicate($0) && field($0).issuedAt < time }
            .max {
                let first = field($0), second = field($1)
                return (first.issuedAt, first.fetchedAt) < (second.issuedAt, second.fetchedAt)
            }
    }

    func forecastReading(at time: Date, for metric: ForecastDetailMetric,
                         matching predicate: (ForecastDetailReading) -> Bool) -> ForecastDetailReading? {
        forecast(at: time, field: { ForecastDetailReading.forecast($0).provenance(for: metric) },
                 matching: { predicate(.forecast($0)) }).map(ForecastDetailReading.forecast)
    }

    func condition(at time: Date) -> WeatherCondition {
        let observed = observations[time]?.condition
        let live = liveForecasts[time]?.condition
        if !usesHistory { return observed ?? live ?? WeatherCondition() }
        let sky = forecast(at: time, field: { $0.condition.skyProvenance ?? $0.primaryProvenance }, matching: { slot in
            guard let sky = slot.condition.sky else { return false }
            if case .unknown = sky { return false }
            return true
        })
        let precipitation = forecast(at: time,
            field: { slot in slot.supplementedFields.first { $0.field == .precipitationType }?.provenance ?? slot.primaryProvenance },
            matching: { $0.condition.precipitation != nil })
        let observedPrecipitation = observed?.precipitation.flatMap { value -> PrecipitationType? in
            if case .unknown = value { return nil }
            return value
        }
        let predictedSky = sky.map { $0.condition.skyProvenance ?? $0.primaryProvenance }
        let alignedSky = observed?.skyProvenance.flatMap { source in
            source.validAt == time && source.issuedAt < time && (predictedSky?.issuedAt ?? .distantPast) < source.issuedAt
                ? source : nil
        }
        return WeatherCondition(sky: alignedSky == nil ? sky?.condition.sky : observed?.sky,
                                precipitation: observedPrecipitation ?? precipitation?.condition.precipitation,
                                lightning: sky?.condition.lightning ?? precipitation?.condition.lightning,
                                skyProvenance: alignedSky ?? predictedSky)
    }

    func availability(for metric: ForecastDetailMetric, preferences: WeatherPreferences) -> WeatherMetricAvailability {
        if hourly.contains(where: { slot in
            forecastReading(at: slot.validAt, for: metric) { metric.numericValue(in: $0, preferences: preferences) != nil } != nil
        }) {
            return .hourly
        }
        if observations.values.contains(where: { metric.numericValue(in: .observed($0), preferences: preferences) != nil }) {
            return .hourly
        }
        switch metric {
        case .temperature:
            if daily?.minTemperature != nil || daily?.maxTemperature != nil { return .daily }
        case .probability:
            if daily?.maxPrecipitationProbabilityPercent != nil
                || daily?.morning?.precipitationProbabilityPercent != nil
                || daily?.afternoon?.precipitationProbabilityPercent != nil { return .daily }
        case .precipitation:
            if observations.values.contains(where: { $0.hourlyPrecipitation.isAvailable }) || hourly.contains(where: { $0.hourlyPrecipitation.isAvailable }) {
                return .reported
            }
        case .wind:
            if observations.values.contains(where: { $0.wind.hasReportedValue }) || hourly.contains(where: { $0.wind.hasReportedValue }) {
                return .reported
            }
        case .snow:
            if hourly.contains(where: { $0.hourlySnowfall.isAvailable }) { return .reported }
        default: break
        }
        return .unavailable
    }

    func samples(for metric: ForecastDetailMetric, preferences: WeatherPreferences) -> [ForecastDetailSample] {
        times.compactMap { time in
            if let observation = observations[time] {
                let reading = ForecastDetailReading.observed(observation)
                if let value = metric.numericValue(in: reading, preferences: preferences) {
                    return ForecastDetailSample(reading: reading, value: value)
                }
                if metric == .precipitation, observation.hourlyPrecipitation.isAvailable { return nil }
            }
            guard let reading = forecastReading(at: time, for: metric, matching: {
                metric.numericValue(in: $0, preferences: preferences) != nil
            }), let value = metric.numericValue(in: reading, preferences: preferences) else { return nil }
            return ForecastDetailSample(reading: reading, value: value)
        }
    }

    func windDirection(at time: Date) -> ForecastDetailReading? {
        if let observation = observations[time], observation.wind.directionDegrees != nil { return .observed(observation) }
        return forecastReading(at: time, for: .wind) { $0.wind.directionDegrees != nil }
    }

    var representativeCondition: WeatherCondition? {
        daily?.allDayCondition ?? daily?.afternoon?.condition ?? daily?.morning?.condition
            ?? observation?.condition
            ?? hourly.min { abs($0.validAt.timeIntervalSince(start) - 43_200)
                < abs($1.validAt.timeIntervalSince(start) - 43_200) }?.condition
    }

    /// 해당 KST 날짜(`start..<end`)에 실제로 산출 가능한 체감온도 값만을 기준으로 최저·최고 범위를 계산한다.
    /// 실제 기온의 일 최저·최고(`daily.minTemperature`/`maxTemperature`)를 복사하지 않으며,
    /// 유효한 체감온도 값이 하나도 없는 날짜(중기예보 구간 등)에는 `nil`을 반환한다.
    var apparentTemperatureRange: ApparentTemperatureRangeSummary? {
        var valuesByDate: [Date: ApparentTemperatureValue] = [:]
        for slot in hourly {
            if let reading = forecastReading(at: slot.validAt, for: .apparent, matching: { $0.apparent.celsiusValue != nil }) {
                valuesByDate[slot.validAt] = reading.apparent
            }
        }
        for observation in observations.values where observation.apparentTemperature.celsiusValue != nil {
            valuesByDate[observation.observedAt] = observation.apparentTemperature
        }

        let validEntries = valuesByDate.sorted { $0.key < $1.key }
        let celsiusValues = validEntries.compactMap { $0.value.celsiusValue }
        guard let minCelsius = celsiusValues.min(),
              let maxCelsius = celsiusValues.max() else {
            return nil
        }

        let validDates = Set(validEntries.map(\.key))
        let hasFullDayCoverage = (0..<24).allSatisfy { hour in
            validDates.contains(KMACalendar.addingHoursKST(hour, to: start))
        }
        let containsFormulaValue = validEntries.contains {
            $0.value.isOfficialProvided || $0.value.isCalculatedEstimate
        }
        let containsAirTemperatureFallback = validEntries.contains {
            $0.value.isAirTemperatureFallback
        }

        return ApparentTemperatureRangeSummary(
            minCelsius: minCelsius,
            maxCelsius: maxCelsius,
            validSlotCount: validEntries.count,
            hasFullDayCoverage: hasFullDayCoverage,
            containsFormulaValue: containsFormulaValue,
            containsAirTemperatureFallback: containsAirTemperatureFallback
        )
    }
}

/// 날짜별 최저·최고 체감온도 범위 및 출처·시간 범위 요약
struct ApparentTemperatureRangeSummary: Equatable {
    let minCelsius: Double
    let maxCelsius: Double
    let validSlotCount: Int
    let hasFullDayCoverage: Bool
    let containsFormulaValue: Bool
    let containsAirTemperatureFallback: Bool

    var sectionTitle: String {
        hasFullDayCoverage ? "일별 체감온도 범위" : "제공 시각 기준 체감온도 범위"
    }

    var footnote: String {
        switch (containsFormulaValue, containsAirTemperatureFallback) {
        case (true, false):
            if hasFullDayCoverage {
                return "기상청 체감온도 산출식 기준 최저·최고 범위입니다."
            }
            return "제공된 \(validSlotCount)개 시각의 기상청 체감온도 산출식 기준 범위입니다."
        case (true, true):
            if hasFullDayCoverage {
                return "기상청 산출식 기준이며, 산출 범위를 벗어난 시간대는 실제 기온 대체 추정값을 포함합니다."
            }
            return "제공된 \(validSlotCount)개 시각 기준 범위이며, 산출 범위를 벗어난 시간대는 실제 기온 대체 추정값을 포함합니다."
        case (false, true):
            if hasFullDayCoverage {
                return "산출식 적용 범위를 벗어나 실제 기온 대체 추정값으로 계산한 범위입니다."
            }
            return "제공된 \(validSlotCount)개 시각 기준이며, 산출식 적용 범위를 벗어나 실제 기온 대체 추정값으로 계산한 범위입니다."
        case (false, false):
            return "체감온도 범위입니다."
        }
    }
}

enum ForecastDetailReading: Equatable {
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

    func sourceLabel(for metric: ForecastDetailMetric) -> String {
        if metric == .apparent {
            switch apparent {
            case .officialProvided:
                return isObserved ? String(localized: "관측 공식 제공") : String(localized: "예보 공식 제공")
            case .calculated:
                return isObserved ? String(localized: "관측 기반 계산") : String(localized: "예보 기반 계산")
            case .airTemperatureFallback:
                return isObserved ? String(localized: "관측 기온 대체 추정") : String(localized: "예보 기온 대체 추정")
            case .insufficientInput:
                return String(localized: "입력 자료 부족")
            case .unavailable:
                break
            }
        }
        return isObserved ? String(localized: "관측") : String(localized: "예보")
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

    func provenance(for metric: ForecastDetailMetric) -> DataProvenance {
        switch self {
        case .observed(let current): return current.provenance
        case .forecast(let slot):
            let field: SupplementedFieldProvenance.Field? = switch metric {
            case .temperature: .temperature
            case .apparent: nil // Calculated from multiple fields. The section credits the formula and input products.
            case .probability: .precipitationProbability
            case .precipitation: .hourlyPrecipitation
            case .wind: .wind
            case .humidity: .humidity
            case .snow: .hourlySnowfall
            case .wave: .waveHeight
            }
            return slot.supplementedFields.first { $0.field == field }?.provenance ?? slot.primaryProvenance
        }
    }

    func sources(for metric: ForecastDetailMetric) -> [DataProvenance] {
        guard metric == .apparent, case .forecast(let slot) = self else { return [provenance(for: metric)] }
        switch slot.apparentTemperature {
        case .calculated(_, .kmaSummerWetBulbStull):
            return [provenance(for: .temperature), provenance(for: .humidity)]
        case .calculated(_, .kmaWinterWindChillJAGTI):
            return [provenance(for: .temperature), provenance(for: .wind)]
        case .airTemperatureFallback:
            let month = KMACalendar.monthKST(for: slot.validAt)
            return (5...9).contains(month)
                ? [provenance(for: .temperature), provenance(for: .humidity)]
                : [provenance(for: .temperature), provenance(for: .wind)]
        default: return [slot.primaryProvenance]
        }
    }
}

enum WeatherMetricAvailability: Equatable {
    case hourly, daily, reported, unavailable
}

/// Shared dashboard destinations and detail menu. The numeric definitions also drive the chart.
enum ForecastDetailTopic: String, CaseIterable, Identifiable {
    case conditions, temperature, apparent, probability, precipitation, wind, humidity, snow, wave
    case lightning, sunrise, outlook, warnings

    /// 잠금 화면 위젯 딥 링크 지표(`metric=...`)에 대응하는 상세 화면 주제를 반환한다.
    /// 현재 날씨(`.conditions`) 선택은 메인 대시보드로만 이동하므로 `nil`을 반환한다.
    init?(deepLinkMetric: LockScreenWeatherMetric) {
        switch deepLinkMetric {
        case .conditions:
            return nil
        case .hourly, .daily:
            self = .conditions
        case .temperature:
            self = .temperature
        case .apparent:
            self = .apparent
        case .probability:
            self = .probability
        case .humidity:
            self = .humidity
        case .wind:
            self = .wind
        }
    }

    var id: Self { self }
    var primaryMetric: ForecastDetailMetric? { self == .conditions ? .temperature : ForecastDetailMetric(rawValue: rawValue) }
    var metrics: [ForecastDetailMetric] {
        if self == .conditions { return [.temperature, .probability, .precipitation, .wind, .humidity, .snow, .wave] }
        return primaryMetric.map { [$0] } ?? []
    }

    var hasDates: Bool { primaryMetric != nil || self == .lightning }

    var title: String {
        switch self {
        case .conditions: String(localized: "기상 상태")
        case .lightning: String(localized: "낙뢰 예보")
        case .sunrise: String(localized: "일출 · 일몰")
        case .outlook: String(localized: "중기 기상전망")
        case .warnings: String(localized: "전국 기상특보")
        default: primaryMetric?.title ?? ""
        }
    }

    var icon: String {
        switch self {
        case .conditions: "cloud.sun"
        case .lightning: "bolt.fill"
        case .sunrise: "sunrise.fill"
        case .outlook: "doc.text"
        case .warnings: "exclamationmark.triangle"
        default: primaryMetric?.icon ?? "cloud"
        }
    }

    var explanation: String {
        switch self {
        case .conditions: String(localized: "기상청 초단기실황과 초단기·단기예보를 시간별로 보여 줍니다. 중기에는 일별 또는 오전·오후 예보가 제공됩니다.")
        case .lightning: String(localized: "초단기예보의 낙뢰 자료입니다. 값이 제공된 유효 시각만 표시합니다.")
        case .sunrise: String(localized: "일출·일몰 시각은 위치별 천문 자료가 필요합니다. 현재 연결된 기상청 예보에는 제공되지 않습니다.")
        case .outlook: String(localized: "기상청 관할 예보구역의 중기 전망 전문입니다.")
        case .warnings: String(localized: "기상청이 최근 발표한 전국 기상특보 통보문입니다.")
        default: primaryMetric?.explanation ?? ""
        }
    }
}

enum ForecastDetailMetric: String, CaseIterable, Identifiable {
    case temperature, apparent, probability, precipitation, wind, humidity, snow, wave

    var id: Self { self }

    var title: String {
        switch self {
        case .temperature: String(localized: "기온")
        case .apparent: String(localized: "체감온도")
        case .probability: String(localized: "강수확률")
        case .precipitation: String(localized: "1시간 강수량")
        case .wind: String(localized: "바람")
        case .humidity: String(localized: "습도")
        case .snow: String(localized: "1시간 신적설")
        case .wave: String(localized: "유의파고")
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

    var explanation: String {
        switch self {
        case .temperature: String(localized: "실황 관측과 예보 기온입니다. 시간 자료가 없는 중기에는 일 최고·최저 기온을 표시합니다.")
        case .apparent: String(localized: "기상청 산출식을 적용해 해당 날짜의 최저·최고 체감온도 범위를 표시하며, 적용 범위를 벗어난 시간대는 실제 기온 대체 추정값을 사용합니다. 기온이나 필수 입력 자료가 없는 시각은 계산에서 제외합니다.")
        case .probability: String(localized: "강수가 내릴 가능성입니다. 시간별 예보와 일별 최대값, 중기의 오전·오후 값을 구분합니다.")
        case .precipitation: String(localized: "표시 시각에 해당하는 1시간 강수량입니다. 막대는 각 구간의 수치이며, 범위·미만 예보는 따로 표시합니다.")
        case .wind: String(localized: "풍속과 바람이 불어오는 방향을 표시합니다. 정확한 풍속만 그래프에 사용합니다.")
        case .humidity: String(localized: "현재 기온에서 공기가 포함할 수 있는 수증기량을 기준으로 한 상대습도입니다.")
        case .snow: String(localized: "한 시간 동안 새로 쌓일 것으로 예보된 눈의 깊이입니다. 범위·미만 예보는 따로 표시합니다.")
        case .wave: String(localized: "파도가 높은 상위 3분의 1의 평균 높이입니다. 제공되는 해안·해상 격자 예보에 한해 표시합니다.")
        }
    }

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

    func formattedNumericValue(_ value: Double, preferences: WeatherPreferences) -> String {
        if isTemperature {
            return "\(Int(value.rounded()))°"
        }
        return value.formatted(.number.precision(.fractionLength(0...1))) + unit(in: preferences)
    }

    func formattedValueText(in reading: ForecastDetailReading, preferences: WeatherPreferences) -> String? {
        if let value = numericValue(in: reading, preferences: preferences) {
            return formattedNumericValue(value, preferences: preferences)
        }
        switch self {
        case .precipitation where reading.precipitation.isAvailable:
            return WeatherPresentationFormatter.precipitationText(reading.precipitation)
        case .wind where reading.wind.speed != .unavailable:
            return WeatherPresentationFormatter.windSpeedText(reading.wind.speed, unit: preferences.windSpeedUnit)
        case .wind where reading.wind.directionDegrees != nil:
            return WeatherPresentationFormatter.windDirectionSummary(reading.wind)
        case .snow:
            if case .forecast(let slot) = reading, slot.hourlySnowfall.isAvailable {
                return WeatherPresentationFormatter.snowfallText(slot.hourlySnowfall)
            }
            return nil
        default:
            return nil
        }
    }

    func emptyStateMessage(on day: ForecastDetailDay) -> String {
        if day.hourly.isEmpty && day.daily != nil && day.observation == nil {
            if self == .apparent {
                return "중기예보 구간에는 시간별 기온·풍속·습도가 제공되지 않아 체감온도를 표시하지 않습니다."
            }
            return "이 날짜에는 일별 예보만 제공됩니다."
        }
        return self == .apparent ? "이 날짜의 체감온도 자료가 없습니다." : "시간별 수치 자료가 없습니다."
    }
}

extension ForecastDetailData {
    func representativeReading(
        for metric: ForecastDetailMetric,
        on day: ForecastDetailDay,
        category: ForecastDetailTopic,
        preferences: WeatherPreferences
    ) -> ForecastDetailReading? {
        let isToday = day.start == today
        let latestObservation = day.observations.values.filter { referenceDate.timeIntervalSince($0.observedAt) <= 3600 }
            .max { $0.observedAt < $1.observedAt }
        if isToday, let current = latestObservation ?? visibleCurrent {
            let reading = ForecastDetailReading.observed(current)
            if metric.formattedValueText(in: reading, preferences: preferences) != nil {
                return reading
            }
        }
        let target = isToday ? referenceDate : day.start.addingTimeInterval(43_200)
        let readings = day.hourly.map(ForecastDetailReading.forecast)
            + (isToday ? [] : day.observation.map { [.observed($0)] } ?? [])
        let usable = readings.filter { metric.formattedValueText(in: $0, preferences: preferences) != nil }
        let nearest = usable.min { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }
        if !isToday { return nearest }
        if let nearest, abs(nearest.date.timeIntervalSince(target)) <= 3600 { return nearest }
        if category == .conditions, let current = visibleCurrent { return .observed(current) }
        return nil
    }

    func collectedProvenances(
        for day: ForecastDetailDay,
        category: ForecastDetailTopic,
        temperatureMetric: ForecastDetailMetric,
        preferences: WeatherPreferences
    ) -> [DataProvenance] {
        switch category {
        case .outlook:
            return outlook.map { [$0.provenance] } ?? []
        case .lightning:
            return day.hourly
                .filter { $0.condition.lightning?.forecastText != nil }
                .map(\.primaryProvenance)
        default:
            let metrics = category.metrics.map { $0.isTemperature ? temperatureMetric : $0 }
            var dailySources: [DataProvenance] = []
            if let daily = day.daily {
                if metrics.contains(.temperature) {
                    dailySources += [daily.minTemperature?.provenance, daily.maxTemperature?.provenance].compactMap { $0 }
                }
                if metrics.contains(.probability) || category == .conditions {
                    dailySources += daily.provenances.filter {
                        $0.product == .midTermLandForecast || $0.product == .shortTermForecast
                    }
                }
            }
            let skySource = category == .conditions ? day.hourly.compactMap { day.condition(at: $0.validAt).skyProvenance } : []
            let readings = day.hourly.map(ForecastDetailReading.forecast)
                + day.observations.values.map(ForecastDetailReading.observed)
            return dailySources + skySource + metrics.flatMap { metric in
                let chartSources = day.samples(for: metric, preferences: preferences).flatMap { $0.reading.sources(for: metric) }
                return chartSources + readings
                    .filter { metric.formattedValueText(in: $0, preferences: preferences) != nil }
                    .flatMap { $0.sources(for: metric) }
            }
        }
    }
}

extension WindVector {
    var hasReportedValue: Bool {
        speed != .unavailable || directionDegrees != nil || eastWestComponent != nil || northSouthComponent != nil
    }
}

extension LightningStatus {
    var forecastText: String? {
        switch self {
        case .none: String(localized: "낙뢰 없음")
        case .strikes(let value): value.formatted(.number.precision(.fractionLength(0...1))) + " kA/km²"
        case .unknown: nil
        }
    }
}

extension WeatherProduct {
    var detailTitle: String {
        switch self {
        case .ultraShortNowcast: String(localized: "초단기실황")
        case .ultraShortForecast: String(localized: "초단기예보")
        case .shortTermForecast: String(localized: "단기예보")
        case .midTermLandForecast: String(localized: "중기육상예보")
        case .midTermTemperatureForecast: String(localized: "중기기온예보")
        case .midTermOutlook: String(localized: "중기전망")
        }
    }
}

struct ForecastDetailAxis: Equatable {
    let domain: ClosedRange<Double>
    let ticks: [Double]?

    init(metric: ForecastDetailMetric, values: [Double]) {
        let valid = values.filter(\.isFinite)
        let high = valid.max() ?? 0
        if metric.isPercentage {
            domain = 0...100
            ticks = nil
        } else if metric.isTemperature, let low = valid.min() {
            let span = high - low
            let margin = max(1, span * 0.12, (4 - span) / 2)
            let idealStep = (span + 2 * margin) / 5
            let magnitude = pow(10, max(0, floor(log10(idealStep))))
            let step = ([1.0, 2, 5, 10].first { $0 * magnitude >= idealStep } ?? 10) * magnitude
            let start = floor((low - margin) / step)
            let end = ceil((high + margin) / step)
            domain = (start * step)...(end * step)
            ticks = stride(from: start, through: end, by: 1).map { $0 * step }
        } else if metric.isTemperature {
            domain = -2...2
            ticks = [-2, -1, 0, 1, 2]
        } else {
            domain = 0...max(1, ceil(high * 1.12))
            ticks = nil
        }
    }
}

struct ForecastDetailSample: Identifiable, Equatable {
    var id: Date { reading.date }
    let reading: ForecastDetailReading
    let value: Double

    static func nearest(to time: Date, in samples: [Self]) -> Self? {
        let nearest = samples.min { abs($0.id.timeIntervalSince(time)) < abs($1.id.timeIntervalSince(time)) }
        return nearest.flatMap { abs($0.id.timeIntervalSince(time)) <= 30 * 60 ? $0 : nil }
    }
}

/// Rendered line coordinates and scrubbing share the same linear interpolation.
struct ForecastDetailPlotPoint: Identifiable, Equatable {
    let id: Date
    let value: Double

    init(_ sample: ForecastDetailSample) {
        id = sample.id
        value = sample.value
    }

    init(at time: Date, between first: ForecastDetailSample, and second: ForecastDetailSample) {
        id = time
        let fraction = time.timeIntervalSince(first.id) / second.id.timeIntervalSince(first.id)
        value = first.value + (second.value - first.value) * fraction
    }
}

struct ForecastDetailScrubValue {
    let point: ForecastDetailPlotPoint
    let nearest: ForecastDetailSample
    let interval: (ForecastDetailSample, ForecastDetailSample)?

    init(_ sample: ForecastDetailSample) {
        point = ForecastDetailPlotPoint(sample)
        nearest = sample
        interval = nil
    }

    private init(time: Date, first: ForecastDetailSample, second: ForecastDetailSample) {
        point = ForecastDetailPlotPoint(at: time, between: first, and: second)
        nearest = time.timeIntervalSince(first.id) <= second.id.timeIntervalSince(time) ? first : second
        interval = (first, second)
    }

    static func resolve(at time: Date, samples: [ForecastDetailSample], interpolates: Bool) -> Self? {
        if let exact = samples.first(where: { abs($0.id.timeIntervalSince(time)) <= 60 }) { return Self(exact) }
        // Bars and isolated readings can be selected through their own sample, including zero bars.
        if !interpolates { return ForecastDetailSample.nearest(to: time, in: samples).map(Self.init) }
        guard let next = samples.firstIndex(where: { $0.id > time }), next > 0 else { return nil }
        let first = samples[next - 1], second = samples[next]
        guard ForecastDetailSeries.areAdjacent(first, second) else { return nil }
        let minute = Date(timeIntervalSinceReferenceDate: (time.timeIntervalSinceReferenceDate / 60).rounded() * 60)
        return Self(time: minute, first: first, second: second)
    }

    func sourceLabel(for metric: ForecastDetailMetric) -> String {
        guard let (first, second) = interval else { return nearest.reading.sourceLabel(for: metric) }
        switch (first.reading.isObserved, second.reading.isObserved) {
        case (true, true): return String(localized: "관측 사이 추정값")
        case (false, false): return String(localized: "예보 사이 추정값")
        default: return String(localized: "관측·예보 사이 추정값")
        }
    }
}

/// Segments split only at genuine gaps and at the display style boundary for the current time.
struct ForecastDetailSeries: Identifiable, Equatable {
    var id: Date { points[0].id }
    var points: [ForecastDetailPlotPoint]
    let isPast: Bool

    static func areAdjacent(_ first: ForecastDetailSample, _ second: ForecastDetailSample) -> Bool {
        let separation = second.id.timeIntervalSince(first.id)
        return separation > 0 && separation <= 3600
    }

    static func make(from samples: [ForecastDetailSample], now: Date) -> [Self] {
        guard let first = samples.first else { return [] }
        var groups = [Self(points: [ForecastDetailPlotPoint(first)], isPast: first.id < now)]
        for (previous, sample) in zip(samples, samples.dropFirst()) {
            let point = ForecastDetailPlotPoint(sample)
            if !areAdjacent(previous, sample) {
                groups.append(Self(points: [point], isPast: sample.id < now))
                continue
            }
            if previous.id < now && now <= sample.id {
                let boundary = ForecastDetailPlotPoint(at: now, between: previous, and: sample)
                groups[groups.count - 1].points.append(boundary)
                groups.append(Self(points: now == sample.id ? [boundary] : [boundary, point], isPast: false))
                continue
            }
            groups[groups.count - 1].points.append(point)
        }
        return groups
    }

    static func gaps(in bounds: Range<Date>, samples: [ForecastDetailSample]) -> [Range<Date>] {
        var gaps: [Range<Date>] = []
        var coveredThrough = bounds.lowerBound
        for sample in samples {
            let start = max(bounds.lowerBound, sample.id.addingTimeInterval(-1800))
            let trailingPad: TimeInterval = bounds.upperBound.timeIntervalSince(sample.id) <= 3600 ? 3600 : 1800
            let end = min(bounds.upperBound, sample.id.addingTimeInterval(trailingPad))
            if start > coveredThrough { gaps.append(coveredThrough..<start) }
            coveredThrough = max(coveredThrough, end)
        }
        if coveredThrough < bounds.upperBound { gaps.append(coveredThrough..<bounds.upperBound) }
        return gaps
    }
}

enum ForecastDaySwipe {
    // At an edge, keep the spare slot on the available side. Returning from
    // tomorrow then reuses all three pages instead of discarding the third.
    static func pages(around day: Date, dates: [Date], jump: Date? = nil) -> [Date] {
        var left = dates.last { $0 < day }
        var right = dates.first { $0 > day }
        if let jump, dates.contains(jump) {
            if jump < day { left = jump }
            if jump > day { right = jump }
        }
        var pages = [left, day, right].compactMap { $0 }
        if left == nil, let right, let extra = dates.first(where: { $0 > day && $0 != right }) {
            pages.append(extra)
        } else if right == nil, let left, let extra = dates.last(where: { $0 < day && $0 != left }) {
            pages.insert(extra, at: 0)
        }
        return pages
    }

    static func target(from day: Date, dates: [Date], translation: CGSize) -> Date? {
        guard abs(translation.width) > 1.6 * abs(translation.height) else { return nil }
        return translation.width < 0 ? dates.first { $0 > day } : dates.last { $0 < day }
    }

    static func shouldCommit(distance: CGFloat, predicted: CGFloat, width: CGFloat) -> Bool {
        guard width > 0, distance * predicted > 0 else { return false }
        return abs(distance) >= width * 0.24 || (abs(distance) >= 36 && abs(predicted) >= width * 0.48)
    }

    static func offset(_ distance: CGFloat, width: CGFloat, hasNeighbor: Bool) -> CGFloat {
        guard width > 0 else { return 0 }
        if hasNeighbor { return min(width, max(-width, distance)) }
        // Diminishing resistance at the first and last selectable day.
        return distance * 0.32 / (1 + abs(distance) / (0.4 * width))
    }

    static func settling(remaining: CGFloat, velocity: CGFloat, width: CGFloat) -> (seconds: Double, controlY: Double) {
        let span = max(1, abs(remaining))
        let speed = max(0, remaining < 0 ? -velocity : velocity)
        let duration = (0.14 + 0.18 * min(1, span / max(1, width))) / (1 + speed / 2400)
        let seconds = max(0.10, duration)
        // With linear Bezier time, the initial slope is 3 * controlY. Bound it to avoid overshoot.
        return (seconds, min(1, speed * seconds / (3 * span)))
    }
}

struct TimedWeatherCondition: Equatable {
    let time: Date
    let condition: WeatherCondition
}

/// 날짜·지표별 불변 차트 표시 모델. 스와이프나 시각 선택 시 차트 계산을 반복하지 않도록 한 번만 생성한다.
struct ForecastDetailChartModel: Equatable {
    let dayStart: Date
    let dayEnd: Date
    let finalForecastHour: Date
    let now: Date
    let metric: ForecastDetailMetric
    let unit: String
    let samples: [ForecastDetailSample]
    let positiveBarSamples: [ForecastDetailSample]
    let axis: ForecastDetailAxis
    let timeDomain: ClosedRange<Date>
    let groups: [ForecastDetailSeries]
    let drawableGroups: [ForecastDetailSeries]
    let gaps: [Range<Date>]
    let isolated: [ForecastDetailSample]
    let high: ForecastDetailSample?
    let low: ForecastDetailSample?
    let conditions: [TimedWeatherCondition]
    let xTicks: [Date]
    let hasPastSamples: Bool
    let hasFutureSamples: Bool
    let isNowInDay: Bool

    init(day: ForecastDetailDay, samples: [ForecastDetailSample], metric: ForecastDetailMetric, unit: String, now: Date) {
        dayStart = day.start
        dayEnd = day.end
        finalForecastHour = day.finalForecastHour
        self.now = now
        self.metric = metric
        self.unit = unit
        self.samples = samples
        positiveBarSamples = metric.usesBars ? samples.filter { $0.value > 0 } : []
        axis = ForecastDetailAxis(metric: metric, values: samples.map(\.value))
        let domain = day.chartTimeDomain(samples: samples, now: now)
        timeDomain = domain
        let builtGroups = metric.usesBars ? [] : ForecastDetailSeries.make(from: samples, now: now)
        groups = builtGroups
        drawableGroups = builtGroups.filter { $0.points.count > 1 }
        gaps = ForecastDetailSeries.gaps(in: day.start..<day.end, samples: samples).compactMap { gap in
            let end = min(gap.upperBound, domain.upperBound)
            return gap.lowerBound < end ? gap.lowerBound..<end : nil
        }
        isolated = metric.usesBars ? [] : samples.indices.compactMap { index in
            let sample = samples[index]
            let hasPrevious = index > 0 && ForecastDetailSeries.areAdjacent(samples[index - 1], sample)
            let hasNext = index + 1 < samples.count && ForecastDetailSeries.areAdjacent(sample, samples[index + 1])
            return hasPrevious || hasNext ? nil : sample
        }
        high = samples.max { $0.value < $1.value }
        low = samples.min { $0.value < $1.value }
        let timedConditions = metric.isTemperature ? day.timedConditions : []
        let sectors = Dictionary(grouping: timedConditions) { Int($0.time.timeIntervalSince(day.start) / 10_800) }
        conditions = (0..<8).compactMap { sector in
            let center = day.start.addingTimeInterval(Double(sector) * 10_800 + 5_400)
            return sectors[sector]?.min(by: { abs($0.time.timeIntervalSince(center)) < abs($1.time.timeIntervalSince(center)) })
                .map { TimedWeatherCondition(time: $0.time, condition: $0.condition) }
        }
        xTicks = [0, 6, 12, 18, 23].map { KMACalendar.addingHoursKST($0, to: day.start) }
        hasPastSamples = samples.contains { $0.id < now }
        hasFutureSamples = samples.contains { $0.id >= now }
        isNowInDay = day.start <= now && now < day.end
    }
}

struct ForecastDetailMetricSectionModel: Equatable {
    let sectionMetric: ForecastDetailMetric
    let effectiveMetric: ForecastDetailMetric
    let samples: [ForecastDetailSample]
    let chartModel: ForecastDetailChartModel?
    let representative: ForecastDetailReading?
    let apparentRange: ApparentTemperatureRangeSummary?
    let minValue: Double?
    let maxValue: Double?
    let hasSupplementalValues: Bool
}

struct ForecastDetailProvenanceSummary: Equatable {
    let sourceNames: String?
    let latestFetchedAt: Date?
}

struct ForecastDetailPageModel {
    let day: ForecastDetailDay
    let category: ForecastDetailTopic
    let temperatureMetric: ForecastDetailMetric
    let preferences: WeatherPreferences
    let historyRevision: Int
    let showsLocationOutsideCard: Bool
    let sections: [ForecastDetailMetricSectionModel]
    let provenanceSummary: ForecastDetailProvenanceSummary
    let apparentSpan: (min: Double, max: Double)?
}

/// 상세 시트 내 날짜·지표별 표시 모델 캐시.
/// 스와이프 중에는 읽기만 수행하며, `preferences` 또는 `historyRevision`이 바뀔 때만 영향받는 항목을 갱신한다.
@MainActor
final class ForecastDetailCache {
    let data: ForecastDetailData
    private(set) var preferences: WeatherPreferences
    private(set) var history: WeatherDayHistory?
    private(set) var historyRevision: Int = 0

    private var cachedDays: [Date: ForecastDetailDay] = [:]
    private var cachedAvailableDates: [Date]?
    private var cachedSupportedTopics: [ForecastDetailTopic]?
    private var cachedApparentSpan: ((min: Double, max: Double)?)?
    private var cachedPageModels: [PageCacheKey: ForecastDetailPageModel] = [:]

    private struct PageCacheKey: Hashable {
        let date: Date
        let category: ForecastDetailTopic
        let temperatureMetric: ForecastDetailMetric
    }

    init(data: ForecastDetailData, preferences: WeatherPreferences) {
        self.data = data
        self.preferences = preferences
    }

    func updatePreferences(_ newPreferences: WeatherPreferences) {
        guard preferences != newPreferences else { return }
        preferences = newPreferences
        cachedSupportedTopics = nil
        cachedPageModels.removeAll(keepingCapacity: true)
    }

    func updateHistory(_ newHistory: WeatherDayHistory, revision: Int) {
        history = newHistory
        historyRevision = revision
        let today = data.today
        cachedDays.removeValue(forKey: today)
        cachedAvailableDates = nil
        cachedSupportedTopics = nil
        cachedApparentSpan = nil
        // 오늘 날짜와 체감온도 공통 범위에 의존하는 캐시만 무효화하고 나머지 날짜 모델은 보존한다.
        cachedPageModels = cachedPageModels.filter { key, _ in
            key.date != today && key.temperatureMetric != .apparent && key.category != .apparent
        }
    }

    func day(at date: Date) -> ForecastDetailDay {
        if let existing = cachedDays[date] { return existing }
        let built = data.day(at: date, history: history)
        cachedDays[date] = built
        return built
    }

    var availableDates: [Date] {
        if let cachedAvailableDates { return cachedAvailableDates }
        let built = data.dateOptions.filter { day(at: $0).hasData }
        cachedAvailableDates = built
        return built
    }

    var supportedTopics: [ForecastDetailTopic] {
        if let cachedSupportedTopics { return cachedSupportedTopics }
        let built = ForecastDetailTopic.allCases.filter { topic in
            switch topic {
            case .conditions, .temperature, .warnings:
                return true
            case .outlook:
                return data.outlook != nil
            case .sunrise:
                return false
            case .lightning:
                return data.supports(.lightning, preferences: preferences, history: history)
            default:
                guard let metric = topic.primaryMetric else { return false }
                return data.dateOptions.contains { day(at: $0).availability(for: metric, preferences: preferences) != .unavailable }
            }
        }
        cachedSupportedTopics = built
        return built
    }

    var apparentTemperatureSpan: (min: Double, max: Double)? {
        if let cachedApparentSpan { return cachedApparentSpan }
        let ranges = data.dateOptions.compactMap { day(at: $0).apparentTemperatureRange }
        let span: (min: Double, max: Double)?
        if let low = ranges.map(\.minCelsius).min(),
           let high = ranges.map(\.maxCelsius).max(),
           low <= high {
            span = (low == high ? low - 1 : low, low == high ? high + 1 : high)
        } else {
            span = nil
        }
        cachedApparentSpan = span
        return span
    }

    func pageModel(
        for date: Date,
        category: ForecastDetailTopic,
        temperatureMetric: ForecastDetailMetric
    ) -> ForecastDetailPageModel {
        let key = PageCacheKey(date: date, category: category, temperatureMetric: temperatureMetric)
        if let cached = cachedPageModels[key] { return cached }

        let day = self.day(at: date)
        let metrics = category.metrics.filter { metric in
            category != .conditions
                || ![.snow, .wave].contains(metric)
                || day.availability(for: metric, preferences: preferences) != .unavailable
        }

        var builtSections: [ForecastDetailMetricSectionModel] = []
        builtSections.reserveCapacity(metrics.count)
        var samplesByMetric: [ForecastDetailMetric: [ForecastDetailSample]] = [:]

        for sectionMetric in metrics {
            let effective = sectionMetric.isTemperature ? temperatureMetric : sectionMetric
            let samples = day.samples(for: effective, preferences: preferences)
            samplesByMetric[effective] = samples
            let values = samples.map(\.value)
            let chartModel: ForecastDetailChartModel? = (effective != .apparent && !samples.isEmpty)
                ? ForecastDetailChartModel(
                    day: day,
                    samples: samples,
                    metric: effective,
                    unit: effective.unit(in: preferences),
                    now: data.referenceDate
                )
                : nil
            let representative = data.representativeReading(
                for: effective, on: day, category: category, preferences: preferences
            )
            let apparentRange = effective == .apparent ? day.apparentTemperatureRange : nil
            let hasSupplemental = Self.hasSupplementalValues(metric: effective, day: day, preferences: preferences)

            builtSections.append(ForecastDetailMetricSectionModel(
                sectionMetric: sectionMetric,
                effectiveMetric: effective,
                samples: samples,
                chartModel: chartModel,
                representative: representative,
                apparentRange: apparentRange,
                minValue: values.min(),
                maxValue: values.max(),
                hasSupplementalValues: hasSupplemental
            ))
        }

        let showsOutside: Bool
        if let primary = category.primaryMetric {
            if primary.isTemperature {
                showsOutside = true
            } else if let primarySection = builtSections.first(where: { $0.sectionMetric == primary }) {
                showsOutside = !primarySection.samples.isEmpty
            } else {
                showsOutside = day.availability(for: primary, preferences: preferences) == .hourly
                    && !day.samples(for: primary, preferences: preferences).isEmpty
            }
        } else {
            showsOutside = false
        }

        let provenanceSummary = Self.buildProvenanceSummary(
            data: data,
            day: day,
            category: category,
            temperatureMetric: temperatureMetric,
            preferences: preferences,
            samplesByMetric: samplesByMetric
        )

        let span = builtSections.contains(where: { $0.effectiveMetric == .apparent && $0.apparentRange != nil })
            ? apparentTemperatureSpan
            : nil

        let model = ForecastDetailPageModel(
            day: day,
            category: category,
            temperatureMetric: temperatureMetric,
            preferences: preferences,
            historyRevision: date == data.today || temperatureMetric == .apparent ? historyRevision : 0,
            showsLocationOutsideCard: showsOutside,
            sections: builtSections,
            provenanceSummary: provenanceSummary,
            apparentSpan: span
        )
        cachedPageModels[key] = model
        return model
    }

    private static func hasSupplementalValues(
        metric: ForecastDetailMetric,
        day: ForecastDetailDay,
        preferences: WeatherPreferences
    ) -> Bool {
        switch metric {
        case .precipitation:
            return day.times.contains { time in
                let observed = day.observations[time].map(ForecastDetailReading.observed)
                let forecast = day.forecastReading(at: time, for: metric) {
                    metric.formattedValueText(in: $0, preferences: preferences) != nil
                }
                guard let reading = (observed?.precipitation.isAvailable == true ? observed : forecast) else { return false }
                return metric.numericValue(in: reading, preferences: preferences) == nil
            }
        case .snow:
            return day.times.contains { time in
                guard let forecast = day.forecastReading(at: time, for: metric, matching: {
                    metric.formattedValueText(in: $0, preferences: preferences) != nil
                }) else { return false }
                return metric.numericValue(in: forecast, preferences: preferences) == nil
            }
        case .wind:
            return day.times.contains { time in
                if let obs = day.observations[time], obs.wind.speed != .unavailable || obs.wind.directionDegrees != nil {
                    return true
                }
                if day.windDirection(at: time) != nil { return true }
                return day.forecastReading(at: time, for: .wind) { $0.wind.speed != .unavailable } != nil
            }
        default:
            return false
        }
    }

    private static func buildProvenanceSummary(
        data: ForecastDetailData,
        day: ForecastDetailDay,
        category: ForecastDetailTopic,
        temperatureMetric: ForecastDetailMetric,
        preferences: WeatherPreferences,
        samplesByMetric: [ForecastDetailMetric: [ForecastDetailSample]]
    ) -> ForecastDetailProvenanceSummary {
        var productTitles = Set<String>()
        var latestFetchedAt: Date?

        func record(_ provenance: DataProvenance) {
            productTitles.insert(provenance.product.detailTitle)
            if let existing = latestFetchedAt {
                if provenance.fetchedAt > existing { latestFetchedAt = provenance.fetchedAt }
            } else {
                latestFetchedAt = provenance.fetchedAt
            }
        }

        switch category {
        case .outlook:
            if let outlook = data.outlook { record(outlook.provenance) }
        case .lightning:
            for slot in day.hourly where slot.condition.lightning?.forecastText != nil {
                record(slot.primaryProvenance)
            }
        default:
            let metrics = category.metrics.map { $0.isTemperature ? temperatureMetric : $0 }
            if let daily = day.daily {
                if metrics.contains(.temperature) {
                    if let p = daily.minTemperature?.provenance { record(p) }
                    if let p = daily.maxTemperature?.provenance { record(p) }
                }
                if metrics.contains(.probability) || category == .conditions {
                    for p in daily.provenances where p.product == .midTermLandForecast || p.product == .shortTermForecast {
                        record(p)
                    }
                }
            }
            if category == .conditions {
                for slot in day.hourly {
                    if let p = day.condition(at: slot.validAt).skyProvenance { record(p) }
                }
            }
            for metric in metrics {
                let samples = samplesByMetric[metric] ?? day.samples(for: metric, preferences: preferences)
                for sample in samples {
                    for p in sample.reading.sources(for: metric) { record(p) }
                }
                if samples.isEmpty {
                    for slot in day.hourly {
                        let reading = ForecastDetailReading.forecast(slot)
                        if metric.formattedValueText(in: reading, preferences: preferences) != nil {
                            for p in reading.sources(for: metric) { record(p) }
                        }
                    }
                    for obs in day.observations.values {
                        let reading = ForecastDetailReading.observed(obs)
                        if metric.formattedValueText(in: reading, preferences: preferences) != nil {
                            for p in reading.sources(for: metric) { record(p) }
                        }
                    }
                }
            }
        }

        let names = productTitles.isEmpty ? nil : productTitles.sorted().joined(separator: " · ")
        return ForecastDetailProvenanceSummary(sourceNames: names, latestFetchedAt: latestFetchedAt)
    }
}
