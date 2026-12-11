import SwiftUI

/// 메인 화면 상단 요약 영역(지역명, 현재 기온, 날씨 상태, 최고·최저 기온, 체감온도, 최신성 배지)
public struct WeatherHeroHeaderView: View {
    public let locationName: String
    public let isCurrentLocation: Bool
    public let isReducedAccuracy: Bool
    public let result: WeatherLoadResult

    @Environment(\.weatherPreferences) private var preferences
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureFontSize = WeatherLayoutTokens.heroTemperatureSize
    @Environment(\.weatherHeroScroll) private var scroll
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        locationName: String,
        isCurrentLocation: Bool = false,
        isReducedAccuracy: Bool = false,
        result: WeatherLoadResult
    ) {
        self.locationName = locationName
        self.isCurrentLocation = isCurrentLocation
        self.isReducedAccuracy = isReducedAccuracy
        self.result = result
    }

    private var visibleCurrent: CurrentConditions? {
        result.freshness.visibleCurrentConditions
    }

    private var primaryCondition: WeatherCondition? {
        visibleCurrent?.condition ?? result.freshness.upcomingHourlyForecasts.first?.condition
    }

    private var todayForecast: DailyForecast? {
        let todayStart = KMACalendar.startOfDayKST(for: result.freshness.evaluatedAt)
        return result.snapshot.daily.first(where: { $0.startOfDayKST == todayStart })
    }

    public var body: some View {
        VStack(spacing: 4) {
            let title = WeatherHeroLocationTitle(locationName: locationName, isCurrentLocation: isCurrentLocation,
                                                 isReducedAccuracy: isReducedAccuracy)
            if let scroll {
                WeatherHeroTitleAnchor(content: title, context: scroll)
            } else {
                title
            }

            expandedDetails
                .modifier(WeatherHeroDetailsFade(state: scroll?.state))
        }
        .padding(.top, 44)
        .padding(.bottom, 29)
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var expandedDetails: some View {
        VStack(spacing: 4) {
            Text(WeatherPresentationFormatter.degreeText(visibleCurrent?.temperatureCelsius, unit: preferences.temperatureUnit))
                .font(.system(size: temperatureFontSize, weight: .thin, design: .default))
                .tracking(-temperatureFontSize * 0.02)
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
                .lineLimit(1)

            Text(WeatherPresentationFormatter.conditionText(for: primaryCondition))
                .font(.title3.weight(.medium))
                .foregroundStyle(.white.opacity(0.95))

            if let today = todayForecast,
               today.maxTemperature != nil || today.minTemperature != nil {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text("최고: \(WeatherPresentationFormatter.degreeText(today.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
                    Text("최저: \(WeatherPresentationFormatter.degreeText(today.minTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
                }
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.95))
            }

            if visibleCurrent?.condition.skyProvenance != nil {
                Text("하늘 상태는 최신 유효 예보 기준")
                    .font(.caption2)
                    .foregroundStyle(WeatherLayoutTokens.secondaryText)
                    .padding(.top, 5)
            }

            if let current = visibleCurrent,
               let apparentText = WeatherPresentationFormatter.apparentTemperatureHeroText(current.apparentTemperature, unit: preferences.temperatureUnit) {
                Text(apparentText)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
            }

            statusBadgesRow
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var statusBadgesRow: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 6))
        layout {
            switch result.freshness.currentFreshness {
            case .stale:
                if let observedAt = result.snapshot.current?.observedAt {
                    badgePill(
                        icon: "clock.badge.exclamationmark",
                        text: "오래된 관측 · \(WeatherPresentationFormatter.clockHMStringKST(for: observedAt))"
                    )
                }
            case .expiredHidden:
                badgePill(
                    icon: "exclamationmark.triangle",
                    text: "관측 6시간 경과로 현재 기온 숨김"
                )
            case .fresh, .missing:
                EmptyView()
            }

            if result.freshness.showsSavedDataIndicator {
                badgePill(icon: "icloud.slash", text: "저장된 자료")
            }

            if result.snapshot.containsMockData {
                badgePill(icon: "sparkles.rectangle.stack", text: "예시 데이터(Mock)")
            }
        }
    }

    private func badgePill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.22)))
    }

    private var accessibilitySummary: String {
        var parts: [String] = []
        if isCurrentLocation {
            parts.append(isReducedAccuracy ? "나의 대략적 위치 \(locationName)" : "나의 위치 \(locationName)")
        } else {
            parts.append(locationName)
        }
        parts.append("현재 \(WeatherPresentationFormatter.accessibilityDegreeText(visibleCurrent?.temperatureCelsius, unit: preferences.temperatureUnit))")
        parts.append(WeatherPresentationFormatter.conditionText(for: primaryCondition))
        if visibleCurrent?.condition.skyProvenance != nil {
            parts.append("하늘 상태는 최신 유효 예보 기준")
        }
        if let today = todayForecast {
            if let hi = today.maxTemperature?.valueCelsius {
                parts.append("최고 \(WeatherPresentationFormatter.accessibilityDegreeText(hi, unit: preferences.temperatureUnit))")
            }
            if let lo = today.minTemperature?.valueCelsius {
                parts.append("최저 \(WeatherPresentationFormatter.accessibilityDegreeText(lo, unit: preferences.temperatureUnit))")
            }
        }
        if let current = visibleCurrent,
           let apparent = WeatherPresentationFormatter.apparentTemperatureHeroText(current.apparentTemperature, unit: preferences.temperatureUnit) {
            parts.append(apparent)
        }
        if result.freshness.showsSavedDataIndicator {
            parts.append("오프라인 또는 갱신 지연으로 저장된 자료 표시 중")
        }
        if result.snapshot.containsMockData {
            parts.append("예시 데이터")
        }
        if case .stale = result.freshness.currentFreshness,
           let observedAt = result.snapshot.current?.observedAt {
            parts.append("오래된 관측 \(WeatherPresentationFormatter.clockHMStringKST(for: observedAt))")
        }
        return parts.joined(separator: ", ")
    }
}


struct WeatherHeroLocationTitle: View {
    let locationName: String
    let isCurrentLocation: Bool
    let isReducedAccuracy: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var locationFontSize: CGFloat = 34

    var body: some View {
        VStack(spacing: 4) {
            if isCurrentLocation {
                HStack(spacing: 4) {
                    Image(systemName: "location.fill").font(.caption2)
                    Text(isReducedAccuracy ? "나의 위치 · 대략적 위치" : "나의 위치")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white.opacity(0.88))
                .accessibilityHidden(true)
            }

            Text(locationName)
                .font(.system(size: locationFontSize, weight: .regular))
                .tracking(-0.7)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
        }
    }
}

private struct WeatherHeroTitleAnchor: View {
    let content: WeatherHeroLocationTitle
    let context: WeatherHeroScrollContext

    var body: some View {
        let compactTop = context.compactTop
        content
            .opacity(context.state.hasMeasuredTitle ? 0 : 1)
            .onGeometryChange(for: WeatherHeaderMotion.self) { geometry in
                let minY = geometry.frame(in: .named(WeatherPageScrollSpace.viewport)).minY
                return WeatherHeaderMotion(titleMinY: max(minY, compactTop + WeatherHeaderMotion.restingGap - WeatherHeaderMotion.travel),
                                           compactTop: compactTop)
            } action: { motion in
                context.state.update(motion)
            }
    }
}

private struct WeatherHeroDetailsFade: ViewModifier {
    let state: WeatherHeaderScrollState?
    func body(content: Content) -> some View {
        let progress = state?.motion?.progress ?? 0
        content
            .opacity(max(0, 1 - progress / 0.62))
            .offset(y: WeatherHeaderMotion.titleCompensation * progress)
    }
}
