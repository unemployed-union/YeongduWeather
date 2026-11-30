import SwiftUI
import WidgetKit

// MARK: - 잠금 화면 Inline 위젯 (`accessoryInline`)

struct InlineAccessoryWeatherView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            let symbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST)
            let temp = WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: entry.temperatureUnit)
            let detail = weather.precipitationHeadline
                ?? WeatherPresentationFormatter.conditionText(for: weather.condition)
            let location = weather.isMockData ? "\(shortLocationName) 예시" : shortLocationName

            ViewThatFits {
                Label("\(location) \(temp) · \(detail)", systemImage: symbol.systemName)
                Label("\(location) \(temp)", systemImage: symbol.systemName)
            }

        case .needsLocationAuthorization:
            Label("날씨 · 위치 확인 필요", systemImage: "location.slash")

        case .needsAPIKey:
            Label("날씨 · API 키 설정", systemImage: "key")

        case .unavailable:
            Label("\(shortLocationName) · 데이터 없음", systemImage: "cloud")
        }
    }

    private var shortLocationName: String {
        let cleaned = entry.locationTitle
            .replacingOccurrences(of: "특별시", with: "")
            .replacingOccurrences(of: "광역시", with: "")
            .replacingOccurrences(of: "특별자치시", with: "")
            .replacingOccurrences(of: "특별자치도", with: "")
        let parts = cleaned.split(separator: " ")
        return parts.last.map(String.init) ?? cleaned
    }
}

// MARK: - 잠금 화면 Circular 위젯 (`accessoryCircular`)

struct CircularAccessoryWeatherView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            let symbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST)
            if let current = weather.temperatureCelsius,
               let low = weather.lowTemperatureCelsius,
               let high = weather.highTemperatureCelsius,
               high > low {
                let clamped = min(max(current, low), high)

                Gauge(value: clamped, in: low...high) {
                    Image(systemName: symbol.systemName)
                } currentValueLabel: {
                    Text(WeatherPresentationFormatter.degreeText(current, unit: entry.temperatureUnit))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                        .widgetAccentable()
                } minimumValueLabel: {
                    Text("\(Int(entry.temperatureUnit.convert(fromCelsius: low).rounded()))")
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                } maximumValueLabel: {
                    Text("\(Int(entry.temperatureUnit.convert(fromCelsius: high).rounded()))")
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                }
                .gaugeStyle(.accessoryCircular)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary(for: weather))
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 2) {
                        Image(systemName: symbol.systemName)
                            .font(.callout)
                            .widgetAccentable()
                        Text(WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: entry.temperatureUnit))
                            .font(.headline)
                            .monospacedDigit()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary(for: weather))
            }

        case .needsLocationAuthorization:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "location.slash")
                        .font(.callout)
                        .widgetAccentable()
                    Text("위치")
                        .font(.caption2.weight(.semibold))
                }
            }

        case .needsAPIKey:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "key")
                    Text("키 설정").font(.caption2)
                }
            }
            .accessibilityLabel("앱에서 기상청 API 키 등록")

        case .unavailable:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "cloud")
                        .font(.callout)
                    Text("--")
                        .font(.headline)
                }
            }
        }
    }

    private func summary(for weather: ProjectedWidgetWeather) -> String {
        let condition = WeatherPresentationFormatter.conditionText(for: weather.condition)
        let current = WeatherPresentationFormatter.accessibilityDegreeText(weather.temperatureCelsius, unit: entry.temperatureUnit)
        let high = WeatherPresentationFormatter.accessibilityDegreeText(weather.highTemperatureCelsius, unit: entry.temperatureUnit)
        let low = WeatherPresentationFormatter.accessibilityDegreeText(weather.lowTemperatureCelsius, unit: entry.temperatureUnit)
        let status = weather.isMockData ? ", 예시 데이터" : ""
        return "\(entry.locationTitle), \(condition), 현재 \(current), 최고 \(high), 최저 \(low)\(status)"
    }
}

// MARK: - 잠금 화면 Rectangular 위젯 (`accessoryRectangular`)

struct RectangularAccessoryWeatherView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        Group {
            switch entry.contentState {
            case .loaded(let weather):
                if isExpiredSnapshot(weather) {
                    statusRows(
                        symbolName: "exclamationmark.icloud",
                        headline: "--",
                        primaryLine: "날씨 정보 만료됨",
                        secondaryLine: "탭하여 새로고침"
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(entry.locationTitle), 날씨 정보 만료됨, 탭하여 새로고침")
                } else {
                    loadedWeatherView(weather)
                }

            case .needsLocationAuthorization:
                statusRows(
                    symbolName: "location.slash.fill",
                    headline: "위치 필요",
                    primaryLine: "위치 권한 확인 필요",
                    secondaryLine: "탭하여 설정 또는 지역 선택"
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("현재 위치 권한 확인 필요, 탭하여 앱에서 위치 권한을 허용하거나 위젯 지역을 선택하세요.")

            case .needsAPIKey:
                statusRows(
                    symbolName: "key.fill",
                    headline: "설정 필요",
                    primaryLine: "기상청 API 키 미등록",
                    secondaryLine: "탭하여 앱에서 등록"
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("앱에서 기상청 API 키를 등록해 주세요.")

            case .unavailable(let message):
                statusRows(
                    symbolName: "icloud.slash",
                    headline: "--",
                    primaryLine: "날씨 정보 없음",
                    secondaryLine: message
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(entry.locationTitle), 날씨 정보 없음, \(message)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func loadedWeatherView(_ weather: ProjectedWidgetWeather) -> some View {
        let symbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST)
        let currentTemp = WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: entry.temperatureUnit)
        let conditionText = WeatherPresentationFormatter.conditionText(for: weather.condition)
        let high = entry.lockScreenMetric == nil
            ? weather.highTemperatureCelsius
            : (weather.todayForecast?.maxTemperature?.valueCelsius ?? weather.highTemperatureCelsius)
        let low = entry.lockScreenMetric == nil
            ? weather.lowTemperatureCelsius
            : (weather.todayForecast?.minTemperature?.valueCelsius ?? weather.lowTemperatureCelsius)
        let highLowText = "최고:\(WeatherPresentationFormatter.degreeText(high, unit: entry.temperatureUnit)) 최저:\(WeatherPresentationFormatter.degreeText(low, unit: entry.temperatureUnit))"

        ViewThatFits(in: .vertical) {
            weatherRows(
                symbolName: symbol.systemName,
                temperatureText: currentTemp,
                conditionText: conditionText,
                highLowText: highLowText,
                symbolFont: .callout.weight(.semibold),
                temperatureFont: .title3.weight(.semibold),
                conditionFont: .subheadline.weight(.medium),
                highLowFont: .footnote.weight(.medium),
                rowSpacing: 0,
                iconSpacing: 5
            )

            weatherRows(
                symbolName: symbol.systemName,
                temperatureText: currentTemp,
                conditionText: conditionText,
                highLowText: highLowText,
                symbolFont: .subheadline.weight(.semibold),
                temperatureFont: .headline,
                conditionFont: .footnote.weight(.medium),
                highLowFont: .footnote.weight(.medium),
                rowSpacing: 0,
                iconSpacing: 4
            )

            weatherRows(
                symbolName: symbol.systemName,
                temperatureText: currentTemp,
                conditionText: conditionText,
                highLowText: highLowText,
                symbolFont: .footnote.weight(.semibold),
                temperatureFont: .subheadline.weight(.semibold),
                conditionFont: .caption.weight(.medium),
                highLowFont: .caption.weight(.medium),
                rowSpacing: 0,
                iconSpacing: 4
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(for: weather, high: high, low: low))
    }

    private func weatherRows(
        symbolName: String,
        temperatureText: String,
        conditionText: String,
        highLowText: String,
        symbolFont: Font,
        temperatureFont: Font,
        conditionFont: Font,
        highLowFont: Font,
        rowSpacing: CGFloat,
        iconSpacing: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: iconSpacing) {
                Image(systemName: symbolName)
                    .font(symbolFont)
                    .symbolRenderingMode(.hierarchical)
                    .widgetAccentable()

                Text(temperatureText)
                    .font(temperatureFont)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.primary)

            Text(conditionText)
                .font(conditionFont)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Text(highLowText)
                .font(highLowFont)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusRows(
        symbolName: String,
        headline: String,
        primaryLine: String,
        secondaryLine: String
    ) -> some View {
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: symbolName)
                        .font(.subheadline.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .widgetAccentable()
                    Text(headline)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(.primary)

                Text(primaryLine)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(secondaryLine)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: symbolName)
                        .font(.footnote.weight(.semibold))
                        .symbolRenderingMode(.hierarchical)
                        .widgetAccentable()
                    Text(primaryLine)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(.primary)

                Text(secondaryLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func isExpiredSnapshot(_ weather: ProjectedWidgetWeather) -> Bool {
        weather.temperatureCelsius == nil
            && weather.condition == nil
            && weather.currentConditions == nil
            && weather.hourlySlots.isEmpty
    }

    private func accessibilitySummary(
        for weather: ProjectedWidgetWeather,
        high: Double?,
        low: Double?
    ) -> String {
        let condition = WeatherPresentationFormatter.conditionText(for: weather.condition)
        let current = WeatherPresentationFormatter.accessibilityDegreeText(weather.temperatureCelsius, unit: entry.temperatureUnit)
        let highSpoken = WeatherPresentationFormatter.accessibilityDegreeText(high, unit: entry.temperatureUnit)
        let lowSpoken = WeatherPresentationFormatter.accessibilityDegreeText(low, unit: entry.temperatureUnit)
        let mockSuffix = weather.isMockData ? ", 예시 데이터" : ""
        return "\(entry.locationTitle), 현재 \(current), \(condition), 최고 \(highSpoken), 최저 \(lowSpoken)\(mockSuffix)"
    }
}

// MARK: - 구성형 잠금 화면 위젯

struct ConfiguredLockScreenWeatherView: View {
    let entry: WeatherWidgetEntry
    @Environment(\.widgetFamily) private var family

    private var metric: LockScreenWeatherMetric { entry.lockScreenMetric ?? .conditions }

    var body: some View {
        Group {
            if let weather = entry.projectedWeather {
                let reading = reading(for: weather)
                switch family {
                case .accessoryInline:
                    Label("\(reading.value) \(metric == .conditions ? WeatherPresentationFormatter.conditionText(for: weather.condition) : metric.title)",
                          systemImage: reading.symbol)
                        .accessibilityLabel(summary(for: reading, weather: weather))
                case .accessoryCircular:
                    circle(reading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(summary(for: reading, weather: weather))
                default:
                    if metric == .conditions {
                        RectangularAccessoryWeatherView(entry: entry)
                    } else {
                        rectangle(weather, reading: reading)
                    }
                }
            } else {
                switch family {
                case .accessoryInline: InlineAccessoryWeatherView(entry: entry)
                case .accessoryCircular: CircularAccessoryWeatherView(entry: entry)
                default: RectangularAccessoryWeatherView(entry: entry)
                }
            }
        }
        .widgetURL(entry.deepLinkURL)
        .containerBackground(for: .widget) { Color.clear }
    }

    private struct Reading {
        var value: String
        var symbol: String
        var note: String? = nil
        var percent: Double? = nil
        var temperatureRange: ClosedRange<Double>? = nil
        var temperature: Double? = nil
        var direction: Double? = nil
    }

    private func reading(for weather: ProjectedWidgetWeather) -> Reading {
        let upcoming = weather.hourlySlots.first
        let current = weather.currentConditions
        let conditionSymbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST).systemName
        let day = weather.todayForecast
        switch metric {
        case .conditions:
            return Reading(value: degrees(weather.temperatureCelsius), symbol: conditionSymbol,
                           note: WeatherPresentationFormatter.conditionText(for: weather.condition))
        case .temperature:
            let low = day?.minTemperature?.valueCelsius
            let high = day?.maxTemperature?.valueCelsius
            let range = if let low, let high, low < high { low...high } else { nil as ClosedRange<Double>? }
            return Reading(value: degrees(weather.temperatureCelsius), symbol: conditionSymbol,
                           note: "최저 \(degrees(low)) · 최고 \(degrees(high))",
                           temperatureRange: range, temperature: weather.temperatureCelsius)
        case .apparent:
            let observed = current?.apparentTemperature.celsiusValue
            let forecast = upcoming?.apparentTemperature.celsiusValue
            return Reading(value: degrees(observed ?? forecast), symbol: metric.symbol,
                           note: observed != nil ? "관측 기반" : (forecast != nil ? "예보 기반" : nil))
        case .probability:
            let slot = weather.hourlySlots.first { $0.precipitationProbabilityPercent != nil }
            let percent = slot?.precipitationProbabilityPercent
            return Reading(value: percent.map { "\($0)%" } ?? "—", symbol: metric.symbol,
                           note: slot.map { "\(clock($0.validAt)) 예보" }, percent: percent.map(Double.init))
        case .humidity:
            let observed = current?.humidityPercent
            let percent = observed ?? upcoming?.humidityPercent
            return Reading(value: percent.map { "\($0)%" } ?? "—", symbol: metric.symbol,
                           note: observed != nil ? "관측" : (percent != nil ? "예보" : nil), percent: percent.map(Double.init))
        case .wind:
            let observed = current?.wind
            let useObserved = observed.map { $0.speed != .unavailable || $0.directionDegrees != nil } ?? false
            let wind = useObserved ? observed : upcoming?.wind
            let speed = wind.flatMap { $0.speed == .unavailable ? nil : $0.speed }
            let name = wind?.cardinalDirection.map { $0.koreanLabel + "풍" }
            let note = [name, wind != nil ? (useObserved ? "관측" : "예보") : nil].compactMap { $0 }.joined(separator: " · ")
            return Reading(value: speed.map { WeatherPresentationFormatter.windSpeedText($0, unit: entry.windSpeedUnit) } ?? "—",
                           symbol: metric.symbol, note: note, direction: wind?.directionDegrees)
        case .hourly:
            return Reading(value: degrees(upcoming?.temperatureCelsius), symbol: metric.symbol,
                           note: upcoming.map { "\(clock($0.validAt)) 예보" })
        case .daily:
            let daily = day ?? weather.dailyForecasts.first
            return Reading(value: "\(degrees(daily?.minTemperature?.valueCelsius))~\(degrees(daily?.maxTemperature?.valueCelsius))",
                           symbol: metric.symbol, note: daily.map { weekday($0.startOfDayKST) })
        }
    }

    @ViewBuilder
    private func circle(_ reading: Reading) -> some View {
        if let percent = reading.percent {
            Gauge(value: percent, in: 0...100) {
                Image(systemName: reading.symbol)
            } currentValueLabel: {
                Text(reading.value).font(.callout.bold()).monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else if let range = reading.temperatureRange, let temperature = reading.temperature {
            Gauge(value: min(max(temperature, range.lowerBound), range.upperBound), in: range) {
                Image(systemName: reading.symbol)
            } currentValueLabel: {
                Text(reading.value).font(.callout.bold()).monospacedDigit()
            } minimumValueLabel: {
                Text(degrees(range.lowerBound)).font(.system(size: 8))
            } maximumValueLabel: {
                Text(degrees(range.upperBound)).font(.system(size: 8))
            }
            .gaugeStyle(.accessoryCircular)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    if let direction = reading.direction {
                        Image(systemName: "location.north.line")
                            .rotationEffect(.degrees(direction))
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: reading.symbol)
                    }
                    Text(reading.value)
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                .padding(.horizontal, 7)
                .widgetAccentable()
            }
        }
    }

    private func rectangle(_ weather: ProjectedWidgetWeather, reading: Reading) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Image(systemName: metric.symbol).widgetAccentable()
                Text(metric.title).fontWeight(.semibold)
                Spacer(minLength: 3)
                if weather.isStaleOrSavedData {
                    Text("저장됨").foregroundStyle(.secondary)
                }
            }
            .font(.caption2)
            .lineLimit(1)

            switch metric {
            case .hourly where !weather.hourlySlots.isEmpty:
                HStack(spacing: 3) {
                    ForEach(weather.hourlySlots.prefix(4)) { slot in
                        VStack(spacing: 1) {
                            Text(clock(slot.validAt))
                            Image(systemName: WeatherPresentationFormatter.symbol(
                                for: slot.condition, isDaytime: WeatherSceneTheme.isDaytimeKST(at: slot.validAt)
                            ).systemName)
                            Text(degrees(slot.temperatureCelsius)).fontWeight(.semibold)
                        }
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(clock(slot.validAt)), \(WeatherPresentationFormatter.conditionText(for: slot.condition)), \(degrees(slot.temperatureCelsius))")
                    }
                }
            case .daily where weather.todayForecast != nil || !weather.dailyForecasts.isEmpty:
                let days = (weather.todayForecast.map { [$0] } ?? []) + weather.dailyForecasts
                ForEach(days.prefix(3)) { day in
                    let condition = day.allDayCondition ?? day.afternoon?.condition ?? day.morning?.condition
                    HStack(spacing: 5) {
                        Text(weekday(day.startOfDayKST)).frame(minWidth: 22, alignment: .leading)
                        Image(systemName: WeatherPresentationFormatter.symbol(for: condition, isDaytime: true).systemName)
                        Spacer(minLength: 2)
                        Text("\(degrees(day.minTemperature?.valueCelsius)) / \(degrees(day.maxTemperature?.valueCelsius))")
                            .monospacedDigit()
                    }
                    .font(.caption2)
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(weekday(day.startOfDayKST)), \(WeatherPresentationFormatter.conditionText(for: condition)), 최저 \(degrees(day.minTemperature?.valueCelsius)), 최고 \(degrees(day.maxTemperature?.valueCelsius))")
                }
            case .probability where reading.percent != nil:
                let start = weather.hourlySlots.firstIndex { $0.precipitationProbabilityPercent != nil } ?? 0
                let offset = min(start, max(0, weather.hourlySlots.count - 4))
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(weather.hourlySlots.dropFirst(offset).prefix(4)) { slot in
                        VStack(spacing: 1) {
                            ZStack(alignment: .bottom) {
                                Capsule().fill(.secondary.opacity(0.30))
                                if let percent = slot.precipitationProbabilityPercent {
                                    Capsule().fill(.primary)
                                        .frame(height: max(2, 18 * CGFloat(percent) / 100))
                                        .widgetAccentable()
                                } else {
                                    Text("–").font(.caption2)
                                }
                            }
                            .frame(width: 6, height: 18)
                            Text(slot.precipitationProbabilityPercent.map { "\($0)%" } ?? "–")
                            Text(clock(slot.validAt)).foregroundStyle(.secondary)
                        }
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(clock(slot.validAt)), \(slot.precipitationProbabilityPercent.map { "\($0)퍼센트" } ?? "자료 없음")")
                    }
                }
            default:
                Text(reading.value).font(.title3.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65).widgetAccentable()
                if let note = reading.note, !note.isEmpty {
                    Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                } else if reading.value == "—" {
                    Text("자료 없음").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summary(for reading: Reading, weather: ProjectedWidgetWeather) -> String {
        [metric.title, reading.value, reading.note, weather.isStaleOrSavedData ? "저장된 자료" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func degrees(_ value: Double?) -> String {
        value.map { WeatherPresentationFormatter.degreeText($0, unit: entry.temperatureUnit) } ?? "—"
    }

    private func clock(_ date: Date) -> String {
        WeatherPresentationFormatter.clockHMStringKST(for: date)
    }

    private func weekday(_ date: Date) -> String {
        WeatherPresentationFormatter.dayRowTitleKST(for: date, now: entry.date)
    }
}
