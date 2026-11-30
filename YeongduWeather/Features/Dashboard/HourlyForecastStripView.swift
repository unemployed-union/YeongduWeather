import SwiftUI

/// 가로 스크롤 시간별 예보 카드 (`HourlyForecastStrip`)
public struct HourlyForecastStripView: View {
    public let forecasts: [HourlyForecast]
    public let referenceDate: Date
    private let onSelect: ((Date?) -> Void)?

    public init(
        forecasts: [HourlyForecast],
        referenceDate: Date,
        onSelect: ((Date?) -> Void)? = nil
    ) {
        self.forecasts = forecasts
        self.referenceDate = referenceDate
        self.onSelect = onSelect
    }

    private var displayedSlots: [HourlyForecast] {
        Array(forecasts.prefix(28))
    }

    public var body: some View {
        WeatherCardContainer(systemImage: "clock", title: "시간별 예보", onSelectHeader: onSelect.map { select in
            { select(nil) }
        }) {
            if displayedSlots.isEmpty {
                Text("표시할 유효 시간별 예보가 없습니다.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.vertical, 8)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(displayedSlots) { slot in
                            if let onSelect {
                                Button { onSelect(slot.validAt) } label: {
                                    HourlySlotColumnView(slot: slot, referenceDate: referenceDate)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("이 시각의 상세 정보 열기")
                                .accessibilityIdentifier("weather-hourly-slot")
                            } else {
                                HourlySlotColumnView(slot: slot, referenceDate: referenceDate)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct HourlySlotColumnView: View {
    let slot: HourlyForecast
    let referenceDate: Date

    @Environment(\.weatherPreferences) private var preferences
    @ScaledMetric(relativeTo: .subheadline) private var columnWidth: CGFloat = 58
    @ScaledMetric(relativeTo: .title3) private var iconHeight: CGFloat = 27

    private var isDaytime: Bool {
        WeatherSceneTheme.isDaytimeKST(at: slot.validAt)
    }

    private var hourLabel: String {
        WeatherPresentationFormatter.hourSlotLabelKST(for: slot.validAt, now: referenceDate)
    }

    private var shouldShowPop: Bool {
        guard let pop = slot.precipitationProbabilityPercent else { return false }
        return pop >= 10
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(hourLabel)
                .font(.subheadline.weight(hourLabel == "지금" ? .semibold : .medium))
                .foregroundStyle(hourLabel == "지금" ? Color.white : WeatherLayoutTokens.secondaryText)
                .lineLimit(1)
                .fixedSize()

            VStack(spacing: 1) {
                WeatherConditionIconView(
                    condition: slot.condition,
                    isDaytime: isDaytime,
                    font: .title3
                )
                .frame(height: iconHeight)

                if shouldShowPop, let pop = slot.precipitationProbabilityPercent {
                    Text("\(pop)%")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 0.29, green: 0.84, blue: 1.0))
                } else {
                    Text(" ")
                        .font(.caption2)
                        .accessibilityHidden(true)
                }
            }

            Text(WeatherPresentationFormatter.degreeText(slot.temperatureCelsius, unit: preferences.temperatureUnit))
                .font(.body.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .frame(minWidth: columnWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var accessibilityLabelText: String {
        var components = [
            hourLabel,
            WeatherPresentationFormatter.conditionText(for: slot.condition),
        ]
        if let pop = slot.precipitationProbabilityPercent, pop > 0 {
            components.append("강수확률 \(pop)퍼센트")
        }
        components.append(WeatherPresentationFormatter.accessibilityDegreeText(slot.temperatureCelsius, unit: preferences.temperatureUnit))
        return components.joined(separator: ", ")
    }
}
