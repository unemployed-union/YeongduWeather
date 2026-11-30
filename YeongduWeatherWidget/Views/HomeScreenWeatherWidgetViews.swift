import SwiftUI
import WidgetKit

/// 홈 화면 위젯용 대기 배경 (`containerBackground(for: .widget)` 내부에 배치).
/// 틴트/강조 렌더링 모드(`.accented`, `.vibrant`)에서는 투명 배경을 반환하여 시스템 틴트를 존중한다.
struct WidgetAtmosphericBackground: View {
    let entry: WeatherWidgetEntry

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            let theme = entry.sceneTheme(for: colorScheme)
            ZStack {
                LinearGradient(
                    colors: theme.gradientStops,
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [theme.ambientAccent.opacity(0.20), .clear],
                    center: UnitPoint(x: 0.88, y: 0.12),
                    startRadius: 0,
                    endRadius: 180
                )
                LinearGradient(colors: [.black.opacity(0.22), .black.opacity(0.13)], startPoint: .top, endPoint: .bottom)
            }
        } else {
            Color.clear
        }
    }
}

// MARK: - Small 홈 화면 위젯

struct SmallWeatherWidgetView: View {
    let entry: WeatherWidgetEntry

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            loadedContent(weather)
        case .needsLocationAuthorization(let message):
            HomeWidgetFallbackStateView(
                title: entry.locationTitle,
                isCurrentLocation: true,
                icon: "location.circle.fill",
                message: message,
                isCompact: true
            )
        case .unavailable(let message):
            HomeWidgetFallbackStateView(
                title: entry.locationTitle,
                isCurrentLocation: entry.isCurrentLocation,
                icon: "cloud.slash.fill",
                message: message,
                isCompact: true
            )
        }
    }

    private func loadedContent(_ weather: ProjectedWidgetWeather) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetLocationHeaderLabel(
                title: entry.locationTitle,
                isCurrentLocation: entry.isCurrentLocation,
                isStale: weather.isStaleOrSavedData,
                isMock: weather.isMockData,
                font: .headline
            )

            WidgetCurrentTemperature(weather: weather, unit: entry.temperatureUnit, size: 46)

            Spacer(minLength: 4)

            WidgetAdaptiveWeatherSymbol(
                condition: weather.condition,
                isDaytime: entry.isDaytimeKST,
                font: .title3
            )

            Text(weather.precipitationHeadline ?? WeatherPresentationFormatter.conditionText(for: weather.condition))
                .font(.caption.weight(.medium))
                .foregroundStyle(renderingMode == .fullColor ? .white.opacity(0.95) : .primary)
                .lineLimit(1)

            Text(highLowString(weather))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.86))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func highLowString(_ weather: ProjectedWidgetWeather) -> String {
        let hi = WeatherPresentationFormatter.degreeText(weather.highTemperatureCelsius, unit: entry.temperatureUnit)
        let lo = WeatherPresentationFormatter.degreeText(weather.lowTemperatureCelsius, unit: entry.temperatureUnit)
        return "최고:\(hi) 최저:\(lo)"
    }
}

// MARK: - Medium 홈 화면 위젯

struct MediumWeatherWidgetView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            VStack(alignment: .leading, spacing: 6) {
                WidgetWideSummaryHeader(entry: entry, weather: weather, temperatureSize: 34)

                WidgetForecastDivider()

                WidgetHourlyStripRow(
                    slots: Array(weather.hourlySlots.prefix(6)),
                    referenceDate: entry.date,
                    temperatureUnit: entry.temperatureUnit,
                    compact: true
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        case .needsLocationAuthorization(let message):
            HomeWidgetFallbackStateView(
                title: entry.locationTitle,
                isCurrentLocation: true,
                icon: "location.circle.fill",
                message: message,
                isCompact: false
            )

        case .unavailable(let message):
            HomeWidgetFallbackStateView(
                title: entry.locationTitle,
                isCurrentLocation: entry.isCurrentLocation,
                icon: "cloud.slash.fill",
                message: message,
                isCompact: false
            )
        }
    }
}

// MARK: - Large 홈 화면 위젯

struct LargeWeatherWidgetView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            VStack(alignment: .leading, spacing: 8) {
                WidgetWideSummaryHeader(entry: entry, weather: weather, temperatureSize: 46)

                WidgetForecastDivider()

                WidgetHourlyStripRow(
                    slots: Array(weather.hourlySlots.prefix(6)),
                    referenceDate: entry.date,
                    temperatureUnit: entry.temperatureUnit
                )

                WidgetForecastDivider()

                WidgetDailyForecastRows(
                    days: Array(weather.dailyForecasts.prefix(5)),
                    currentTemperature: weather.temperatureCelsius,
                    referenceDate: entry.date,
                    temperatureUnit: entry.temperatureUnit
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        case .needsLocationAuthorization(let message):
            HomeWidgetFallbackStateView(
                title: entry.locationTitle,
                isCurrentLocation: true,
                icon: "location.circle.fill",
                message: message,
                isCompact: false
            )

        case .unavailable(let message):
            HomeWidgetFallbackStateView(
                title: entry.locationTitle,
                isCurrentLocation: entry.isCurrentLocation,
                icon: "cloud.slash.fill",
                message: message,
                isCompact: false
            )
        }
    }
}

// MARK: - 홈 위젯 공용 하위 컴포넌트

private struct WidgetLocationHeaderLabel: View {
    let title: String
    let isCurrentLocation: Bool
    let isStale: Bool
    var isMock = false
    let font: Font

    var body: some View {
        HStack(spacing: 4) {
            Text(shortDisplayLocationName(title))
                .font(font)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if isCurrentLocation {
                Image(systemName: "location.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }

            if isStale {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .accessibilityLabel("저장된 자료")
            }

            if isMock {
                Text("예시")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize()
                    .accessibilityLabel("예시 데이터")
            }
        }
    }

    private func shortDisplayLocationName(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "특별시", with: "")
            .replacingOccurrences(of: "광역시", with: "")
            .replacingOccurrences(of: "특별자치시", with: "")
            .replacingOccurrences(of: "특별자치도", with: "")
    }
}

private struct WidgetWideSummaryHeader: View {
    let entry: WeatherWidgetEntry
    let weather: ProjectedWidgetWeather
    let temperatureSize: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                WidgetLocationHeaderLabel(
                    title: entry.locationTitle,
                    isCurrentLocation: entry.isCurrentLocation,
                    isStale: weather.isStaleOrSavedData,
                    isMock: weather.isMockData,
                    font: .headline
                )

                WidgetCurrentTemperature(weather: weather, unit: entry.temperatureUnit, size: temperatureSize)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                WidgetAdaptiveWeatherSymbol(
                    condition: weather.condition,
                    isDaytime: entry.isDaytimeKST,
                    font: .title3
                )

                Text(weather.precipitationHeadline ?? WeatherPresentationFormatter.conditionText(for: weather.condition))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)

                Text("최고:\(WeatherPresentationFormatter.degreeText(weather.highTemperatureCelsius, unit: entry.temperatureUnit)) 최저:\(WeatherPresentationFormatter.degreeText(weather.lowTemperatureCelsius, unit: entry.temperatureUnit))")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WidgetCurrentTemperature: View {
    let weather: ProjectedWidgetWeather
    let unit: TemperatureUnit
    let size: CGFloat

    var body: some View {
        Text(WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: unit))
            .font(.system(size: size, weight: .regular))
            .tracking(-size * 0.035)
            .contentTransition(.numericText())
            .foregroundStyle(.white)
            .widgetAccentable()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .accessibilityLabel("현재 \(WeatherPresentationFormatter.accessibilityDegreeText(weather.temperatureCelsius, unit: unit))")
    }
}

private struct WidgetForecastDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.3))
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

private struct WidgetHourlyStripRow: View {
    let slots: [HourlyForecast]
    let referenceDate: Date
    let temperatureUnit: TemperatureUnit
    var compact = false

    var body: some View {
        if slots.isEmpty {
            Text("유효 시간별 예보 없음")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            HStack(spacing: 0) {
                ForEach(slots) { slot in
                    VStack(spacing: compact ? 1 : 3) {
                        let hour = WeatherPresentationFormatter.hourSlotLabelKST(for: slot.validAt, now: referenceDate)
                        ViewThatFits(in: .horizontal) {
                            Text(hour).fixedSize()
                            Text("\(KMACalendar.gregorianKST.component(.hour, from: slot.validAt))시")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)

                        VStack(spacing: 1) {
                            WidgetAdaptiveWeatherSymbol(
                                condition: slot.condition,
                                isDaytime: WeatherSceneTheme.isDaytimeKST(at: slot.validAt),
                                font: compact ? .footnote : .callout
                            )
                            .frame(height: compact ? 14 : 18)

                            if let pop = slot.precipitationProbabilityPercent, pop >= 20 {
                                Text("\(pop)%")
                                    .font(.system(size: 9, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(red: 0.50, green: 0.86, blue: 1.0))
                            }
                        }
                        .frame(height: compact ? 24 : 30)

                        Text(WeatherPresentationFormatter.degreeText(slot.temperatureCelsius, unit: temperatureUnit))
                            .font((compact ? Font.caption : Font.subheadline).weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(accessibilitySummary(for: slot))
                }
            }
        }
    }

    private func accessibilitySummary(for slot: HourlyForecast) -> String {
        let hour = WeatherPresentationFormatter.hourSlotLabelKST(for: slot.validAt, now: referenceDate)
        let condition = WeatherPresentationFormatter.conditionText(for: slot.condition)
        let temperature = WeatherPresentationFormatter.accessibilityDegreeText(slot.temperatureCelsius, unit: temperatureUnit)
        let precipitation = slot.precipitationProbabilityPercent.map { ", 강수확률 \($0)퍼센트" } ?? ""
        return "\(hour), \(condition), \(temperature)\(precipitation)"
    }
}

private struct WidgetDailyForecastRows: View {
    let days: [DailyForecast]
    let currentTemperature: Double?
    let referenceDate: Date
    let temperatureUnit: TemperatureUnit

    private var overallSpan: (min: Double, max: Double)? {
        var lows = days.compactMap { $0.minTemperature?.valueCelsius }
        var highs = days.compactMap { $0.maxTemperature?.valueCelsius }
        if let currentTemperature {
            lows.append(currentTemperature)
            highs.append(currentTemperature)
        }
        guard let minVal = lows.min(), let maxVal = highs.max() else { return nil }
        return (minVal, max(maxVal, minVal + 1.0))
    }

    var body: some View {
        VStack(spacing: 4) {
            ForEach(days) { day in
                let isToday = day.startOfDayKST == KMACalendar.startOfDayKST(for: referenceDate)
                let primaryCond = day.afternoon?.condition ?? day.allDayCondition ?? day.morning?.condition

                HStack(spacing: 8) {
                    Text(WeatherPresentationFormatter.dayRowTitleKST(for: day.startOfDayKST, now: referenceDate))
                        .font(.caption.weight(isToday ? .bold : .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, alignment: .leading)

                    HStack(spacing: 2) {
                        WidgetAdaptiveWeatherSymbol(
                            condition: primaryCond,
                            isDaytime: true,
                            font: .caption
                        )
                        if let pop = day.maxPrecipitationProbabilityPercent, pop >= 30 {
                            Text("\(pop)%")
                                .font(.system(size: 9, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Color(red: 0.50, green: 0.86, blue: 1.0))
                        }
                    }
                    .frame(width: 50, alignment: .leading)

                    Text(WeatherPresentationFormatter.degreeText(day.minTemperature?.valueCelsius, unit: temperatureUnit))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 34, alignment: .trailing)

                    WidgetCompactTemperatureBar(
                        dayMin: day.minTemperature?.valueCelsius,
                        dayMax: day.maxTemperature?.valueCelsius,
                        overallSpan: overallSpan,
                        currentTemperature: isToday ? currentTemperature : nil
                    )
                    .frame(height: 4)

                    Text(WeatherPresentationFormatter.degreeText(day.maxTemperature?.valueCelsius, unit: temperatureUnit))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 34, alignment: .trailing)
                }
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct WidgetCompactTemperatureBar: View {
    let dayMin: Double?
    let dayMax: Double?
    let overallSpan: (min: Double, max: Double)?
    let currentTemperature: Double?

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        GeometryReader { proxy in
            let totalWidth = max(1, proxy.size.width)
            let barHeight = max(4, proxy.size.height)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.2))
                    .frame(height: barHeight)

                if let span = overallSpan,
                   let dMin = dayMin,
                   let dMax = dayMax,
                   span.max > span.min {
                    let denom = span.max - span.min
                    let startRatio = min(max(0, (dMin - span.min) / denom), 1)
                    let endRatio = min(max(startRatio, (dMax - span.min) / denom), 1)
                    let width = min(totalWidth, max(barHeight, totalWidth * (endRatio - startRatio)))
                    let startX = min(totalWidth * startRatio, totalWidth - width)

                    Capsule()
                        .fill(
                            renderingMode == .fullColor
                                ? AnyShapeStyle(
                                    LinearGradient(
                                        colors: WeatherSceneTheme.temperatureBarColors(minCelsius: dMin, maxCelsius: dMax),
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                : AnyShapeStyle(Color.white.opacity(0.85))
                        )
                        .widgetAccentable()
                        .frame(width: width, height: barHeight)
                        .offset(x: startX)

                    if let currentTemperature {
                        let ratio = min(max(0, (currentTemperature - span.min) / denom), 1)
                        let dotSize = min(barHeight + 3, totalWidth)
                        let centerX = min(max(dotSize * 0.5, totalWidth * ratio), totalWidth - dotSize * 0.5)

                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1))
                            .frame(width: dotSize, height: dotSize)
                            .offset(x: centerX - dotSize * 0.5)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 위젯 렌더링 모드(`.fullColor` vs `.accented`/`.vibrant`)에 맞춰 팔레트 또는 강조 심볼로 전환하는 날씨 아이콘
struct WidgetAdaptiveWeatherSymbol: View {
    let condition: WeatherCondition?
    let isDaytime: Bool
    var font: Font = .body

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let descriptor = WeatherPresentationFormatter.symbol(for: condition, isDaytime: isDaytime)
        if renderingMode == .fullColor {
            Image(systemName: descriptor.systemName)
                .symbolRenderingMode(.palette)
                .foregroundStyle(descriptor.primaryColor, descriptor.secondaryColor)
                .font(font)
                .accessibilityHidden(true)
        } else {
            Image(systemName: descriptor.systemName)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.white)
                .widgetAccentable()
                .font(font)
                .accessibilityHidden(true)
        }
    }
}

private struct HomeWidgetFallbackStateView: View {
    let title: String
    let isCurrentLocation: Bool
    let icon: String
    let message: String
    let isCompact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                if isCurrentLocation {
                    Image(systemName: "location.fill")
                        .font(.caption2)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)

            Spacer(minLength: 4)

            Image(systemName: icon)
                .font(isCompact ? .title3 : .title2)
                .foregroundStyle(.white.opacity(0.9))
                .widgetAccentable()

            Text(message)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(isCompact ? 3 : 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
