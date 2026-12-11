import SwiftUI

/// 상세 날씨 정보 적응형 카드 그리드 및 출처·시각 안내 푸터.
/// 큰 글자(접근성 Dynamic Type)에서는 1열로 접고, 기상청이 제공하지 않는 정밀 수치는 임의 생성하지 않는다.
public struct WeatherMetricsGridView: View {
    public let result: WeatherLoadResult
    private let onSelect: ((ForecastDetailTopic, Date?) -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.weatherPreferences) private var preferences

    public init(result: WeatherLoadResult) {
        self.result = result
        onSelect = nil
    }

    init(result: WeatherLoadResult, onSelect: @escaping (ForecastDetailTopic, Date?) -> Void) {
        self.result = result
        self.onSelect = onSelect
    }

    private var visibleCurrent: CurrentConditions? {
        result.freshness.visibleCurrentConditions
    }

    private var nextHourly: HourlyForecast? {
        result.freshness.upcomingHourlyForecasts.first
    }

    private var todayDaily: DailyForecast? {
        let todayStart = KMACalendar.startOfDayKST(for: result.freshness.evaluatedAt)
        return result.snapshot.daily.first(where: { $0.startOfDayKST == todayStart })
    }

    public var body: some View {
        VStack(spacing: WeatherLayoutTokens.cardSpacing) {
            metricRows
                .zIndex(1)

            if let outlook = result.snapshot.midTermOutlook {
                metricButton(.outlook) {
                    WeatherCardContainer(
                        systemImage: ForecastDetailTopic.outlook.icon,
                        title: ForecastDetailTopic.outlook.title,
                        trailingBadge: "\(WeatherPresentationFormatter.shortMonthDayKST(for: outlook.provenance.issuedAt)) 발표"
                    ) {
                        Text(outlook.summaryText)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .environment(\.weatherCardHasSuccessor, onSelect != nil)
                .zIndex(2)
            }

            if onSelect != nil {
                metricButton(.warnings) {
                    WeatherCardContainer(systemImage: ForecastDetailTopic.warnings.icon,
                                         title: ForecastDetailTopic.warnings.title, showsDivider: false) {
                        Text("최근 발표 통보문")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.92))
                    }
                }
                // The attribution footer separates the last metric from the optional air quality card.
                .environment(\.weatherCardHasSuccessor, false)
                .zIndex(3)
            }

            WeatherAttributionFooterView(result: result)
                .modifier(WeatherCardFoldFooter())
        }
    }

    private var metricRows: some View {
        let columnCount = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        let tiles = metricTiles
        return LazyVStack(spacing: WeatherLayoutTokens.cardSpacing) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: columnCount)), id: \.self) { start in
                WeatherMetricRowLayout(columns: columnCount) {
                    ForEach(tiles[start..<min(start + columnCount, tiles.count)], id: \.topic) { item in
                        metricButton(item.topic, time: item.time) {
                            item.tile.accessibilityElement(children: .combine)
                        }
                    }
                }
                .modifier(WeatherCardFoldRow())
                .environment(\.weatherCardHasSuccessor,
                             start + columnCount < tiles.count || result.snapshot.midTermOutlook != nil || onSelect != nil)
                .zIndex(Double(start))
            }
        }
    }

    private var metricTiles: [(topic: ForecastDetailTopic, time: Date?, tile: MetricTileView)] {
        var tiles: [(ForecastDetailTopic, Date?, MetricTileView)] = [
            (.wind, nil, windTile),
            (.humidity, nil, humidityTile),
            (.probability, nil, precipitationProbabilityTile),
            (.precipitation, nil, precipitationAmountTile)
        ]
        if let apparentTileData {
            tiles.append((.apparent, nil, apparentTemperatureTile(apparentTileData)))
        }
        tiles.append((.sunrise, nil, sunriseSunsetPlaceholderTile))
        if let snowTileData {
            tiles.append((.snow, snowTileData.validAt, snowfallTile(snowTileData)))
        }
        if let lightningTileData {
            tiles.append((.lightning, lightningTileData.validAt, lightningTile(lightningTileData)))
        }
        if let waveTileData {
            tiles.append((.wave, waveTileData.validAt, waveHeightTile(waveTileData)))
        }
        return tiles
    }

    @ViewBuilder
    private func metricButton<Content: View>(
        _ topic: ForecastDetailTopic, time: Date? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        if let onSelect {
            Button { onSelect(topic, time) } label: {
                content()
            }
            .buttonStyle(.plain)
            .accessibilityHint("상세 정보 열기")
            .accessibilityIdentifier("weather-metric-\(topic.rawValue)")
        } else {
            content()
        }
    }

    // MARK: - 개별 상세 카드

    private var precipitationProbabilityTile: MetricTileView {
        let nearestPop = nextHourly?.precipitationProbabilityPercent
        let todayMaxPop = todayDaily?.maxPrecipitationProbabilityPercent
        let headline = nearestPop.map { "\($0)%" } ?? todayMaxPop.map { "\($0)%" } ?? "데이터 없음"

        let detail: String = {
            if let todayMaxPop {
                return "오늘 최대 강수확률 \(todayMaxPop)%"
            }
            if let nextHourly, nearestPop != nil {
                return "\(WeatherPresentationFormatter.clockHMStringKST(for: nextHourly.validAt)) 시간별 예보"
            }
            return "강수확률 예보 정보 없음"
        }()

        return MetricTileView(
            systemImage: "umbrella.fill",
            title: "강수확률",
            primaryValue: headline,
            subtitle: nil,
            footnote: detail
        )
    }

    private var precipitationAmountTile: MetricTileView {
        let observed = visibleCurrent?.hourlyPrecipitation ?? .unavailable
        let upcoming = nextHourly?.hourlyPrecipitation ?? .unavailable

        let headline: String
        let subtitle: String?
        if observed.isAvailable {
            headline = WeatherPresentationFormatter.precipitationText(observed)
            subtitle = "최근 1시간 관측"
        } else if upcoming.isAvailable {
            headline = WeatherPresentationFormatter.precipitationText(upcoming)
            subtitle = "다음 시간 예보"
        } else {
            headline = "데이터 없음"
            subtitle = nil
        }

        let forecastWindow = result.freshness.upcomingHourlyForecasts.prefix {
            $0.validAt <= result.freshness.evaluatedAt.addingTimeInterval(12 * 3600)
        }
        let nextRainSlot = forecastWindow.first {
            switch $0.hourlyPrecipitation {
            case .none, .unavailable: return false
            default: return true
            }
        }
        let footnote: String = {
            if let slot = nextRainSlot {
                let timeLabel = WeatherPresentationFormatter.hourSlotLabelKST(
                    for: slot.validAt,
                    now: result.freshness.evaluatedAt
                )
                return "\(timeLabel) \(WeatherPresentationFormatter.precipitationText(slot.hourlyPrecipitation)) 예보"
            }
            if forecastWindow.contains(where: { $0.hourlyPrecipitation == PrecipitationAmount.none }) {
                return "제공된 1시간 강수량 예보에서 강수 없음"
            }
            return "향후 12시간 강수량 예보 자료 없음"
        }()

        return MetricTileView(
            systemImage: "drop.fill",
            title: "강수량",
            primaryValue: headline,
            subtitle: subtitle,
            footnote: footnote
        )
    }

    private var windTile: MetricTileView {
        let observedWind = visibleCurrent.flatMap { $0.wind.hasReportedValue ? $0.wind : nil }
        let activeWind = observedWind ?? nextHourly.flatMap { $0.wind.hasReportedValue ? $0.wind : nil }
        let speedText = activeWind.map {
            WeatherPresentationFormatter.windSpeedText($0.speed, unit: preferences.windSpeedUnit)
        } ?? "데이터 없음"
        let dirText = activeWind.map { WeatherPresentationFormatter.windDirectionSummary($0) }
        let vectorText = activeWind.flatMap {
            WeatherPresentationFormatter.windVectorComponentSummary($0, unit: preferences.windSpeedUnit)
        }
            ?? (observedWind != nil ? "초단기실황 관측 기준" : (activeWind == nil ? "풍향·풍속 자료 없음" : "단기·초단기예보 기준"))

        return MetricTileView(
            systemImage: "wind",
            title: "바람",
            primaryValue: speedText,
            subtitle: dirText,
            footnote: vectorText,
            directionDegrees: activeWind?.directionDegrees
        )
    }

    private var humidityTile: MetricTileView {
        let currentReh = visibleCurrent?.humidityPercent
        let forecastReh = nextHourly?.humidityPercent
        let value = currentReh ?? forecastReh
        let headline = value.map { "\($0)%" } ?? "데이터 없음"
        let footnote: String = {
            if currentReh != nil, let obs = visibleCurrent?.observedAt {
                return "\(WeatherPresentationFormatter.clockHMStringKST(for: obs)) 실황 관측 기준"
            }
            if forecastReh != nil, let valid = nextHourly?.validAt {
                return "\(WeatherPresentationFormatter.clockHMStringKST(for: valid)) 예보 기준"
            }
            return "상대습도 관측·예보 정보 없음"
        }()

        return MetricTileView(
            systemImage: "humidity.fill",
            title: "습도",
            primaryValue: headline,
            subtitle: nil,
            footnote: footnote
        )
    }

    private var apparentTileData: (headline: String, caption: String)? {
        if let current = visibleCurrent,
           let detail = WeatherPresentationFormatter.apparentTemperatureDetail(
               current.apparentTemperature,
               unit: preferences.temperatureUnit
           ) {
            return detail
        }
        if let hourly = nextHourly,
           let detail = WeatherPresentationFormatter.apparentTemperatureDetail(
               hourly.apparentTemperature,
               unit: preferences.temperatureUnit
           ) {
            return detail
        }
        return nil
    }

    private func apparentTemperatureTile(_ data: (headline: String, caption: String)) -> MetricTileView {
        MetricTileView(
            systemImage: "thermometer.medium",
            title: "체감온도",
            primaryValue: data.headline,
            subtitle: nil,
            footnote: data.caption
        )
    }

    private var sunriseSunsetPlaceholderTile: MetricTileView {
        let isDay = WeatherSceneTheme.isDaytimeKST(at: result.freshness.evaluatedAt)
        return MetricTileView(
            systemImage: isDay ? "sunset.fill" : "sunrise.fill",
            title: "일출 · 일몰",
            primaryValue: "데이터 없음",
            subtitle: "천문 자료 미연동",
            footnote: "기상청 예보 API는 출몰 시각을 제공하지 않으며 추후 천문 자료 연동 예정입니다."
        )
    }

    private typealias ForecastTile = (headline: String, footnote: String, validAt: Date)

    private var snowTileData: ForecastTile? {
        let nextSnow = result.freshness.upcomingHourlyForecasts.prefix {
            $0.validAt <= result.freshness.evaluatedAt.addingTimeInterval(24 * 3600)
        }.first {
            switch $0.hourlySnowfall {
            case .none, .unavailable: return false
            default: return true
            }
        }
        if let nextSnow {
            let time = WeatherPresentationFormatter.hourSlotLabelKST(for: nextSnow.validAt, now: result.freshness.evaluatedAt)
            return (
                WeatherPresentationFormatter.snowfallText(nextSnow.hourlySnowfall),
                "\(time) 1시간 신적설 예보",
                nextSnow.validAt
            )
        }
        return nil
    }

    private func snowfallTile(_ data: ForecastTile) -> MetricTileView {
        MetricTileView(
            systemImage: "snowflake",
            title: "1시간 신적설",
            primaryValue: data.headline,
            subtitle: nil,
            footnote: data.footnote
        )
    }

    private var lightningTileData: ForecastTile? {
        let ultraSlots = result.freshness.upcomingHourlyForecasts.filter { $0.primaryProvenance.product == .ultraShortForecast }
        if let strikeSlot = ultraSlots.first(where: { $0.condition.lightning?.isPresent == true }),
           let headline = strikeSlot.condition.lightning?.forecastText {
            let time = WeatherPresentationFormatter.hourSlotLabelKST(for: strikeSlot.validAt, now: result.freshness.evaluatedAt)
            return (headline, "\(time) 초단기 낙뢰 예보", strikeSlot.validAt)
        }
        if let slot = ultraSlots.first(where: { $0.condition.lightning == LightningStatus.none }) {
            return ("낙뢰 없음", "제공된 초단기예보 시각 기준", slot.validAt)
        }
        return nil
    }

    private func lightningTile(_ data: ForecastTile) -> MetricTileView {
        MetricTileView(
            systemImage: "bolt.fill",
            title: ForecastDetailTopic.lightning.title,
            primaryValue: data.headline,
            subtitle: nil,
            footnote: data.footnote
        )
    }

    private var waveTileData: ForecastTile? {
        if let slot = result.freshness.upcomingHourlyForecasts.first(where: { $0.waveHeightMeters != nil }),
           let wav = slot.waveHeightMeters {
            return (String(format: "%.1fm", wav), "해안·해상 격자 유의파고 예보", slot.validAt)
        }
        return nil
    }

    private func waveHeightTile(_ data: ForecastTile) -> MetricTileView {
        MetricTileView(
            systemImage: "water.waves",
            title: "유의파고",
            primaryValue: data.headline,
            subtitle: nil,
            footnote: data.footnote
        )
    }
}

private struct MetricTileView: View {
    let systemImage: String
    let title: String
    let primaryValue: String
    let subtitle: String?
    let footnote: String
    var directionDegrees: Double? = nil

    var body: some View {
        WeatherCardContainer(systemImage: systemImage, title: title, showsDivider: false) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text(primaryValue)
                        .font(primaryValue == "데이터 없음" ? .headline : .largeTitle.weight(.regular))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                        .layoutPriority(1)

                    if let directionDegrees {
                        Spacer(minLength: 0)
                        WindDirectionDial(degrees: directionDegrees)
                    }
                }

                if let subtitle {
                    Text(subtitle)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.88))
                }

                Spacer(minLength: 4)

                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(WeatherLayoutTokens.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: WeatherLayoutTokens.metricTileMinHeight - 56, alignment: .topLeading)
        }
    }
}

/// Keep both card bottoms aligned so a metric row releases both headings together.
private struct WeatherMetricRowLayout: Layout {
    let columns: Int
    private let spacing = WeatherLayoutTokens.cardSpacing

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let gaps = CGFloat(columns - 1) * spacing
        let width = proposal.width ?? ((subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0)
                                      * CGFloat(columns) + gaps)
        let columnProposal = ProposedViewSize(width: columnWidth(for: width), height: nil)
        let height = subviews.map { $0.sizeThatFits(columnProposal).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = columnWidth(for: bounds.width)
        let cell = ProposedViewSize(width: width, height: bounds.height)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (width + spacing), y: bounds.minY),
                          anchor: .topLeading, proposal: cell)
        }
    }

    private func columnWidth(for width: CGFloat) -> CGFloat {
        max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }
}

struct WindDirectionDial: View {
    let degrees: Double
    var tint: Color = .white
    var size: CGFloat = 39

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(tint.opacity(0.43), style: StrokeStyle(lineWidth: 2, dash: [1, 3]))
            Image(systemName: "location.north.fill")
                .font(.callout.weight(.semibold))
                .rotationEffect(.degrees(degrees + 180))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 기상청 데이터 출처 및 관측·발표·갱신 시각 안내 영역 (`PROJECT_SPEC.md`)
public struct WeatherAttributionFooterView: View {
    public let result: WeatherLoadResult

    public init(result: WeatherLoadResult) {
        self.result = result
    }

    public var body: some View {
        VStack(spacing: 4) {
            Text("데이터 출처: 대한민국 기상청 (공공데이터포털 동네예보·중기예보)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.82))

            HStack(spacing: 8) {
                if let obs = result.snapshot.current?.observedAt {
                    Text("실황 \(WeatherPresentationFormatter.clockHMStringKST(for: obs))")
                }
                Text("갱신 \(WeatherPresentationFormatter.clockHMStringKST(for: result.snapshot.generatedAt)) KST")
                Text("격자 (\(result.snapshot.grid.nx), \(result.snapshot.grid.ny))")
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.68))

            if result.snapshot.containsMockData {
                Text("현재 API 키 미설정 상태로 결정적 Mock 픽스처 데이터를 표시하고 있습니다.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
