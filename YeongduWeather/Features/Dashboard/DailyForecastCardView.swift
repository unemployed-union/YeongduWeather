import SwiftUI

/// 최대 10일 수준의 일별 예보 카드 및 기온 범위 막대 그래프(오늘 현재 기온 위치 점 표시 포함)
public struct DailyForecastCardView: View {
    public let forecasts: [DailyForecast]
    public let currentTemperatureCelsius: Double?
    public let referenceDate: Date
    public let onSelectDate: ((Date) -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        forecasts: [DailyForecast],
        currentTemperatureCelsius: Double?,
        referenceDate: Date,
        onSelectDate: ((Date) -> Void)? = nil
    ) {
        self.forecasts = forecasts
        self.currentTemperatureCelsius = currentTemperatureCelsius
        self.referenceDate = referenceDate
        self.onSelectDate = onSelectDate
    }

    private var displayedDays: [DailyForecast] {
        Array(forecasts.prefix(10))
    }

    private var overallTemperatureSpan: (min: Double, max: Double)? {
        var temperatures = displayedDays.flatMap {
            [$0.minTemperature?.valueCelsius, $0.maxTemperature?.valueCelsius].compactMap { $0 }
        }
        if let currentTemperatureCelsius {
            temperatures.append(currentTemperatureCelsius)
        }
        guard let minVal = temperatures.min(), let maxVal = temperatures.max() else {
            return nil
        }
        return (minVal, max(maxVal, minVal + 1.0))
    }

    private var containsRegionalMidTerm: Bool {
        displayedDays.contains {
            switch $0.resolution {
            case .grid5km:
                return false
            case .regionalMidTerm, .mergedGridAndRegional:
                return true
            }
        }
    }

    public var body: some View {
        let span = overallTemperatureSpan
        let today = KMACalendar.startOfDayKST(for: referenceDate)
        WeatherCardContainer(
            systemImage: "calendar",
            title: displayedDays.isEmpty ? "일별 예보" : "\(displayedDays.count)일 예보",
            showsDivider: false
        ) {
            if displayedDays.isEmpty {
                Text("표시할 일별 예보가 없습니다.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(displayedDays.enumerated()), id: \.element.id) { index, day in
                        if index > 0 {
                            Rectangle()
                                .fill(.white.opacity(0.18))
                                .frame(height: 0.5)
                                .accessibilityHidden(true)
                        }
                        let row = DailyForecastRowView(
                            day: day,
                            isToday: day.startOfDayKST == today,
                            currentTemperatureCelsius: currentTemperatureCelsius,
                            overallSpan: span,
                            referenceDate: referenceDate,
                            usesStackedAccessibilityLayout: dynamicTypeSize.isAccessibilitySize
                        )
                        if let onSelectDate {
                            Button {
                                onSelectDate(day.startOfDayKST)
                            } label: {
                                row
                                    .frame(minHeight: 46)
                                    .padding(.vertical, 3)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("날짜별 상세 날씨 열기")
                            .accessibilityIdentifier("daily-forecast-\(day.dateKST)")
                        } else {
                            row.frame(minHeight: 46).padding(.vertical, 3)
                        }
                    }
                }

                if containsRegionalMidTerm {
                    Text("중기 구간은 기상청 광역 육상예보 및 대표 도시 기온예보 기준으로 표시됩니다.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                        .padding(.top, 4)
                }
            }
        }
    }
}

private struct DailyForecastRowView: View {
    let day: DailyForecast
    let isToday: Bool
    let currentTemperatureCelsius: Double?
    let overallSpan: (min: Double, max: Double)?
    let referenceDate: Date
    let usesStackedAccessibilityLayout: Bool

    @Environment(\.weatherPreferences) private var preferences

    private var dayTitle: String {
        WeatherPresentationFormatter.dayRowTitleKST(for: day.startOfDayKST, now: referenceDate)
    }

    private var hasDistinctHalfDays: Bool {
        guard let am = day.morning?.condition.representativeSummary,
              let pm = day.afternoon?.condition.representativeSummary else {
            return false
        }
        return am != pm
    }

    private var primaryCondition: WeatherCondition? {
        day.afternoon?.condition ?? day.allDayCondition ?? day.morning?.condition
    }

    var body: some View {
        Group {
            if usesStackedAccessibilityLayout {
                stackedBody
            } else {
                compactRowBody
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private var compactRowBody: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 1) {
                Text(dayTitle)
                    .font(.body.weight(isToday ? .semibold : .medium))
                    .foregroundStyle(.white)
                Text(WeatherPresentationFormatter.shortMonthDayKST(for: day.startOfDayKST))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.65))
            }
            .frame(width: 43, alignment: .leading)

            conditionIconsCluster
                .frame(width: 58, alignment: .center)

            Text(WeatherPresentationFormatter.degreeText(day.minTemperature?.valueCelsius, unit: preferences.temperatureUnit))
                .font(.body.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(WeatherLayoutTokens.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 42, alignment: .trailing)

            TemperatureRangeBarView(
                dayMin: day.minTemperature?.valueCelsius,
                dayMax: day.maxTemperature?.valueCelsius,
                overallSpan: overallSpan,
                currentTemperature: isToday ? currentTemperatureCelsius : nil
            )
            .frame(height: 6)

            Text(WeatherPresentationFormatter.degreeText(day.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit))
                .font(.body.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 34, alignment: .leading)
        }
    }

    private var stackedBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(dayTitle) (\(WeatherPresentationFormatter.shortMonthDayKST(for: day.startOfDayKST)))")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                conditionIconsCluster
            }

            HStack(spacing: 10) {
                Text("최저 \(WeatherPresentationFormatter.degreeText(day.minTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
                    .foregroundStyle(.white.opacity(0.78))
                Spacer()
                Text("최고 \(WeatherPresentationFormatter.degreeText(day.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
                    .foregroundStyle(.white)
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()

            TemperatureRangeBarView(
                dayMin: day.minTemperature?.valueCelsius,
                dayMax: day.maxTemperature?.valueCelsius,
                overallSpan: overallSpan,
                currentTemperature: isToday ? currentTemperatureCelsius : nil
            )
            .frame(height: 8)
        }
    }

    @ViewBuilder
    private var conditionIconsCluster: some View {
        VStack(spacing: 2) {
            if hasDistinctHalfDays, let am = day.morning?.condition, let pm = day.afternoon?.condition {
                HStack(spacing: 3) {
                    WeatherConditionIconView(condition: am, isDaytime: true, font: .subheadline)
                    Text("/")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                    WeatherConditionIconView(condition: pm, isDaytime: true, font: .subheadline)
                }
            } else {
                WeatherConditionIconView(condition: primaryCondition, isDaytime: true, font: .body)
            }

            if let pop = day.maxPrecipitationProbabilityPercent, pop >= 20 {
                Text("\(pop)%")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.29, green: 0.84, blue: 1.0))
            }
        }
    }

    private var accessibilityDescription: String {
        var parts = ["\(dayTitle) \(WeatherPresentationFormatter.shortMonthDayKST(for: day.startOfDayKST))"]
        if hasDistinctHalfDays, let am = day.morning?.condition, let pm = day.afternoon?.condition {
            parts.append("오전 \(WeatherPresentationFormatter.conditionText(for: am)), 오후 \(WeatherPresentationFormatter.conditionText(for: pm))")
        } else {
            parts.append(WeatherPresentationFormatter.conditionText(for: primaryCondition))
        }
        if let pop = day.maxPrecipitationProbabilityPercent, pop > 0 {
            parts.append("최대 강수확률 \(pop)퍼센트")
        }
        parts.append("최저 \(WeatherPresentationFormatter.accessibilityDegreeText(day.minTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
        parts.append("최고 \(WeatherPresentationFormatter.accessibilityDegreeText(day.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
        if isToday, let currentTemperatureCelsius {
            parts.append("현재 \(WeatherPresentationFormatter.accessibilityDegreeText(currentTemperatureCelsius, unit: preferences.temperatureUnit))")
        }
        return parts.joined(separator: ", ")
    }
}

/// 일별 최저~최고 기온 범위 막대 및 오늘 현재 기온 점 표시 뷰
public struct TemperatureRangeBarView: View {
    public let dayMin: Double?
    public let dayMax: Double?
    public let overallSpan: (min: Double, max: Double)?
    public let currentTemperature: Double?

    public init(
        dayMin: Double?,
        dayMax: Double?,
        overallSpan: (min: Double, max: Double)?,
        currentTemperature: Double? = nil
    ) {
        self.dayMin = dayMin
        self.dayMax = dayMax
        self.overallSpan = overallSpan
        self.currentTemperature = currentTemperature
    }

    public var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let totalWidth = max(1, size.width)
            let barHeight = max(4, size.height - 6)
            let barY = (size.height - barHeight) * 0.5
            let cornerRadius = barHeight * 0.5

            let trackRect = CGRect(x: 0, y: barY, width: totalWidth, height: barHeight)
            context.fill(
                Path(roundedRect: trackRect, cornerRadius: cornerRadius),
                with: .color(Color.black.opacity(0.22))
            )

            if let span = overallSpan,
               let dMin = dayMin,
               let dMax = dayMax,
               span.max > span.min {
                let denom = span.max - span.min
                let startRatio = min(max(0, (dMin - span.min) / denom), 1)
                let endRatio = min(max(startRatio, (dMax - span.min) / denom), 1)
                let activeWidth = min(totalWidth, max(barHeight, totalWidth * (endRatio - startRatio)))
                let startX = min(totalWidth * startRatio, totalWidth - activeWidth)
                let activeRect = CGRect(x: startX, y: barY, width: activeWidth, height: barHeight)
                let colors = WeatherSceneTheme.temperatureBarColors(minCelsius: dMin, maxCelsius: dMax)

                context.fill(
                    Path(roundedRect: activeRect, cornerRadius: cornerRadius),
                    with: .linearGradient(
                        Gradient(colors: colors),
                        startPoint: CGPoint(x: startX, y: size.height * 0.5),
                        endPoint: CGPoint(x: startX + activeWidth, y: size.height * 0.5)
                    )
                )
            }

            if let span = overallSpan, span.max > span.min, let currentTemperature {
                let denom = span.max - span.min
                let currentRatio = min(max(0, (currentTemperature - span.min) / denom), 1)
                let dotDiameter = min(barHeight + 4, totalWidth)
                let dotCenterX = min(max(dotDiameter * 0.5, totalWidth * currentRatio), totalWidth - dotDiameter * 0.5)
                let dotRect = CGRect(
                    x: dotCenterX - dotDiameter * 0.5,
                    y: (size.height - dotDiameter) * 0.5,
                    width: dotDiameter,
                    height: dotDiameter
                )
                let dotPath = Path(ellipseIn: dotRect)
                context.fill(dotPath, with: .color(.white))
                context.stroke(dotPath, with: .color(Color.black.opacity(0.55)), lineWidth: 1.6)
            }
        }
        .padding(.vertical, -3)
        .accessibilityHidden(true)
    }
}
