import Charts
import SwiftUI

@Observable
final class ForecastDetailChartSelection {
    var time: Date?
    var metric: ForecastDetailMetric?

    init(time: Date?) { self.time = time }

    func select(_ time: Date, metric: ForecastDetailMetric) {
        guard self.time != time || self.metric != metric else { return }
        self.time = time
        self.metric = metric
    }

    func clear() {
        time = nil
        metric = nil
    }

    func value(for metric: ForecastDetailMetric, samples: [ForecastDetailSample], isPrimary: Bool) -> ForecastDetailScrubValue? {
        guard self.metric == metric || (self.metric == nil && isPrimary), let time else { return nil }
        // Adjacent dates share the selection. Never snap a bar to a different day.
        guard let first = samples.first, KMACalendar.gregorianKST.isDate(first.id, inSameDayAs: time) else { return nil }
        return ForecastDetailScrubValue.resolve(at: time, samples: samples, interpolates: !metric.usesBars)
    }
}

private struct ChartPlotMetrics: Equatable {
    let frame: CGRect
    let xMin: CGFloat
    let xMax: CGFloat
    let yBottom: CGFloat
    let yTop: CGFloat

    func xPosition(for time: Date, in domain: ClosedRange<Date>) -> CGFloat {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        guard span > 0 else { return xMin }
        let fraction = CGFloat(time.timeIntervalSince(domain.lowerBound) / span)
        return xMin + fraction * (xMax - xMin)
    }

    func yPosition(for value: Double, in domain: ClosedRange<Double>) -> CGFloat {
        let span = domain.upperBound - domain.lowerBound
        guard span > 0 else { return yBottom }
        let fraction = CGFloat((value - domain.lowerBound) / span)
        return yBottom + fraction * (yTop - yBottom)
    }

    func time(atX localX: CGFloat, in domain: ClosedRange<Date>) -> Date {
        let clampedX = min(max(0, localX), frame.width)
        if clampedX <= xMin { return domain.lowerBound }
        if clampedX >= xMax { return domain.upperBound }
        let span = xMax - xMin
        guard span > 0 else { return domain.lowerBound }
        let fraction = Double((clampedX - xMin) / span)
        let duration = domain.upperBound.timeIntervalSince(domain.lowerBound)
        return domain.lowerBound.addingTimeInterval(duration * fraction)
    }
}

private struct ChartPlotMetricsKey: PreferenceKey {
    static var defaultValue: ChartPlotMetrics? { nil }
    static func reduce(value: inout ChartPlotMetrics?, nextValue: () -> ChartPlotMetrics?) {
        if let next = nextValue() { value = next }
    }
}

struct ForecastDetailChart: View, Equatable {
    let model: ForecastDetailChartModel
    let chartSelection: ForecastDetailChartSelection
    let isPrimary: Bool

    @ScaledMetric(relativeTo: .caption) private var plotHeight = 190.0
    @State private var plotMetrics: ChartPlotMetrics?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model == rhs.model && lhs.isPrimary == rhs.isPrimary
    }

    init(model: ForecastDetailChartModel, chartSelection: ForecastDetailChartSelection, isPrimary: Bool) {
        self.model = model
        self.chartSelection = chartSelection
        self.isPrimary = isPrimary
    }

    var body: some View {
        let clock = WeatherPresentationFormatter.weatherClock
        let domain = model.axis.domain
        let metric = model.metric
        let pastAreaStyle = LinearGradient(
            colors: [.teal.opacity(0.55 * 0.32), .blue.opacity(0.55 * 0.07)],
            startPoint: .top, endPoint: .bottom
        )
        let futureAreaStyle = LinearGradient(
            colors: [.teal.opacity(0.32), .blue.opacity(0.07)],
            startPoint: .top, endPoint: .bottom
        )
        let pastLineStyle = lineGradient(opacity: 0.55)
        let futureLineStyle = lineGradient(opacity: 1.0)

        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(model.gaps, id: \.lowerBound) { gap in
                    RectangleMark(
                        xStart: .value("자료 공백 시작", gap.lowerBound),
                        xEnd: .value("자료 공백 끝", gap.upperBound),
                        yStart: .value(metric.title, domain.lowerBound),
                        yEnd: .value(metric.title, domain.upperBound)
                    )
                    .foregroundStyle(Color.secondary.opacity(0.10))
                    .accessibilityHidden(true)
                }

                if metric.usesBars {
                    ForEach(model.positiveBarSamples) { sample in
                        BarMark(x: .value("시각", sample.id), y: .value(metric.title, sample.value), width: .fixed(7))
                            .foregroundStyle(metricColor.opacity(sample.id < model.now ? 0.4 : 0.75))
                    }
                } else {
                    // Fill regions share just one boundary coordinate, with no overlapping span.
                    ForEach(model.drawableGroups) { series in
                        let areaStyle = series.isPast ? pastAreaStyle : futureAreaStyle
                        let lineStyle = series.isPast ? pastLineStyle : futureLineStyle
                        ForEach(series.points) { point in
                            lineMarks(for: point, series: series, lowerBound: domain.lowerBound,
                                      areaStyle: areaStyle, lineStyle: lineStyle)
                        }
                    }
                    ForEach(model.isolated) { sample in
                        PointMark(x: .value("시각", sample.id), y: .value(metric.title, sample.value))
                            .symbolSize(CGSize(width: 6, height: 2.5))
                            .symbol { Capsule().frame(width: 6, height: 2.5) }
                            .foregroundStyle((metric.isTemperature ? temperatureColor(sample.value) : metricColor)
                                .opacity(sample.id < model.now ? 0.55 : 1))
                    }
                }

                if model.isNowInDay {
                    RuleMark(x: .value("현재 시각", model.now))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }

                if metric.isTemperature, let high = model.high, let low = model.low, high.value != low.value {
                    let span = domain.upperBound - domain.lowerBound
                    extremaMark(high, label: "최고", position: domain.upperBound - high.value < span * 0.12 ? .bottom : .top)
                    extremaMark(low, label: "최저", position: low.value - domain.lowerBound < span * 0.12 ? .top : .bottom)
                }
            }
            .chartXScale(domain: model.timeDomain, range: .plotDimension(padding: 8))
            .chartYScale(domain: domain)
            .chartXAxis {
                AxisMarks(values: model.xTicks) { tick in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    AxisTick()
                    if let date = tick.as(Date.self) {
                        let anchor: UnitPoint = date == model.dayStart ? .leading : (date == model.finalForecastHour ? .trailing : .center)
                        AxisValueLabel(anchor: anchor) {
                            Text(clock.hour.string(from: date))
                                .font(.caption2.monospacedDigit())
                        }
                    }
                }
            }
            .chartYAxis {
                if let ticks = model.axis.ticks {
                    AxisMarks(position: .trailing, values: ticks, content: yAxisMark)
                } else {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 5), content: yAxisMark)
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plot = proxy.plotFrame {
                        let frame = geometry[plot]
                        let metrics = ChartPlotMetrics(
                            frame: frame,
                            xMin: proxy.position(forX: model.timeDomain.lowerBound) ?? 8,
                            xMax: proxy.position(forX: model.timeDomain.upperBound) ?? max(8, frame.width - 8),
                            yBottom: proxy.position(forY: domain.lowerBound) ?? frame.height,
                            yTop: proxy.position(forY: domain.upperBound) ?? 0
                        )
                        Color.clear
                            .preference(key: ChartPlotMetricsKey.self, value: metrics)
                    }
                }
            }
            // 정적 벡터 차트만 원본 Retina 해상도 Metal 텍스처로 캐싱하여
            // 수평 스와이프 중 CGDrawingLayer 픽셀별 CPU 재래스터화를 방지한다.
            .drawingGroup()
            .onPreferenceChange(ChartPlotMetricsKey.self) { metrics in
                if plotMetrics != metrics { plotMetrics = metrics }
            }
            .overlay {
                if let metrics = plotMetrics {
                    conditionIcons(metrics: metrics)
                    ForecastDetailSelectionGuide(
                        selection: chartSelection,
                        metric: metric,
                        samples: model.samples,
                        isPrimary: isPrimary,
                        timeDomain: model.timeDomain,
                        yDomain: domain,
                        metrics: metrics
                    )
                    ForecastHorizontalPan(changed: { _, x in
                        select(at: metrics.time(atX: x, in: model.timeDomain), toggles: false)
                    })
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { event in
                        select(at: metrics.time(atX: event.location.x, in: model.timeDomain), toggles: true)
                    })
                    .frame(width: metrics.frame.width, height: metrics.frame.height)
                    .position(x: metrics.frame.midX, y: metrics.frame.midY)
                }
            }
            .frame(height: min(plotHeight, 280))
            .padding(.top, metric.isTemperature ? 26 : 0)
            .modifier(ForecastDetailChartAccessibility(selection: chartSelection, metric: metric, samples: model.samples,
                                                      isPrimary: isPrimary, unit: model.unit))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { legend(gaps: !model.gaps.isEmpty) }
                VStack(alignment: .leading, spacing: 4) { legend(gaps: !model.gaps.isEmpty) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func legend(gaps: Bool) -> some View {
        if model.hasPastSamples {
            Label("지난 시각", systemImage: "line.horizontal.dashed")
        }
        if model.hasFutureSamples {
            Label("이후 시각", systemImage: "minus")
        }
        if model.isNowInDay {
            Label("현재 시각", systemImage: "line.vertical")
        }
        if gaps {
            Label("수치 없음", systemImage: "square.dashed")
        }
    }

    @AxisMarkBuilder
    private func yAxisMark(_ tick: AxisValue) -> some AxisMark {
        AxisGridLine()
        if let value = tick.as(Double.self) {
            AxisValueLabel { Text(axisLabel(value)).font(.caption2.monospacedDigit()) }
        }
    }

    private func select(at time: Date, toggles: Bool) {
        let metric = model.metric
        let value = ForecastDetailScrubValue.resolve(at: time, samples: model.samples, interpolates: !metric.usesBars)
        let previous = chartSelection.value(for: metric, samples: model.samples, isPrimary: isPrimary)
        if let value, !(toggles && previous.map({ abs($0.point.id.timeIntervalSince(value.point.id)) <= 5 * 60 }) == true) {
            chartSelection.select(value.point.id, metric: metric)
        } else {
            chartSelection.clear()
        }
    }

    private func conditionIcons(metrics: ChartPlotMetrics) -> some View {
        ForEach(model.conditions, id: \.time) { reading in
            let x = metrics.xPosition(for: reading.time, in: model.timeDomain)
            WeatherConditionIconView(condition: reading.condition,
                isDaytime: WeatherSceneTheme.isDaytimeKST(at: reading.time), font: .footnote)
                .opacity(reading.time < model.now ? 0.55 : 1)
                .position(x: metrics.frame.minX + x, y: metrics.frame.minY - 12)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ChartContentBuilder
    private func lineMarks(
        for point: ForecastDetailPlotPoint,
        series: ForecastDetailSeries,
        lowerBound: Double,
        areaStyle: LinearGradient,
        lineStyle: LinearGradient
    ) -> some ChartContent {
        let metric = model.metric
        let time = PlottableValue.value("시각", point.id)
        let value = PlottableValue.value(metric.title, point.value)
        let group = PlottableValue.value("자료 구간", series.id.timeIntervalSinceReferenceDate)

        if metric.isTemperature {
            AreaMark(x: time, yStart: .value("기준", lowerBound), yEnd: value, series: group)
                .interpolationMethod(.linear)
                .foregroundStyle(areaStyle)
                .alignsMarkStylesWithPlotArea()
        }
        LineMark(x: time, y: value, series: group)
            .interpolationMethod(.linear)
            .lineStyle(StrokeStyle(lineWidth: metric.isTemperature ? 3 : 2.5, lineCap: .round, lineJoin: .round,
                                   dash: series.isPast ? [5, 5] : []))
            .foregroundStyle(lineStyle)
            .alignsMarkStylesWithPlotArea()
    }

    private func extremaMark(_ point: ForecastDetailSample, label: String, position: AnnotationPosition) -> some ChartContent {
        PointMark(x: .value("시각", point.id), y: .value(model.metric.title, point.value))
            .symbolSize(38)
            .foregroundStyle(temperatureColor(point.value))
            .annotation(position: position, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
    }

    private func lineGradient(opacity: Double) -> LinearGradient {
        let low = model.axis.domain.lowerBound
        let high = model.axis.domain.upperBound
        let colors = model.metric.isTemperature
            ? [temperatureColor(high), temperatureColor((high + low) / 2), temperatureColor(low)]
            : [metricColor, metricColor]
        return LinearGradient(colors: colors.map { $0.opacity(opacity) }, startPoint: .top, endPoint: .bottom)
    }

    private var metricColor: Color {
        switch model.metric {
        case .probability: .cyan
        case .precipitation: .blue
        case .wind: .teal
        case .humidity: .purple
        case .snow: .indigo
        case .wave: .blue
        case .temperature, .apparent: .teal
        }
    }

    private func temperatureColor(_ value: Double) -> Color {
        let celsius = model.unit == "°F" ? (value - 32) * 5 / 9 : value
        return WeatherSceneTheme.color(forTemperatureCelsius: celsius)
    }

    private func axisLabel(_ value: Double) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...1)))
        return number + (model.metric.isTemperature ? "°" : model.unit)
    }

}

private struct ForecastDetailSelectionGuide: View {
    let selection: ForecastDetailChartSelection
    let metric: ForecastDetailMetric
    let samples: [ForecastDetailSample]
    let isPrimary: Bool
    let timeDomain: ClosedRange<Date>
    let yDomain: ClosedRange<Double>
    let metrics: ChartPlotMetrics

    var body: some View {
        if let value = selection.value(for: metric, samples: samples, isPrimary: isPrimary) {
            let x = metrics.xPosition(for: value.point.id, in: timeDomain)
            let y = metrics.yPosition(for: value.point.value, in: yDomain)
            let frame = metrics.frame
            let top = frame.minY - (metric.isTemperature ? 23 : 0)
            Path { path in
                path.move(to: CGPoint(x: frame.minX + x, y: top))
                path.addLine(to: CGPoint(x: frame.minX + x, y: frame.maxY))
            }
            .stroke(.white.opacity(0.9), lineWidth: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            Circle()
                .fill(.white)
                .overlay { Circle().strokeBorder(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2) }
                .frame(width: 15, height: 15)
                .position(x: frame.minX + x, y: frame.minY + y)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct ForecastDetailChartAccessibility: ViewModifier {
    let selection: ForecastDetailChartSelection
    let metric: ForecastDetailMetric
    let samples: [ForecastDetailSample]
    let isPrimary: Bool
    let unit: String

    func body(content: Content) -> some View {
        let selected = selection.value(for: metric, samples: samples, isPrimary: isPrimary)
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(metric.title + " 시간별 차트")
            .accessibilityIdentifier("forecast-chart-\(metric.rawValue)")
            .accessibilityValue(valueLabel(selected))
            .accessibilityAction(named: Text("선택 해제")) { selection.clear() }
            .accessibilityAdjustableAction { direction in
                let time = selected?.point.id
                switch direction {
                case .increment:
                    if let point = samples.first(where: { $0.id > (time ?? .distantPast) }) { selection.select(point.id, metric: metric) }
                case .decrement:
                    if let point = samples.last(where: { $0.id < (time ?? .distantFuture) }) { selection.select(point.id, metric: metric) }
                @unknown default: break
                }
            }
    }

    private func valueLabel(_ selected: ForecastDetailScrubValue?) -> String {
        guard let selected else { return String(localized: "조절하여 제공 시각을 선택하세요") }
        let time = WeatherPresentationFormatter.clockHMStringKST(for: selected.point.id)
        let value = selected.point.value.formatted(.number.precision(.fractionLength(0...1)))
        return "\(time) \(selected.sourceLabel(for: metric)), \(value)\(metric.isTemperature ? "°" : unit)"
    }
}

extension View {
    func weatherChartScrubbing(onSelect: @escaping (Date) -> Void) -> some View {
        weatherChartScrubbing(onSelect: onSelect) { _, _ in EmptyView() }
    }

    func weatherChartScrubbing<Adornment: View>(
        timeDomain: ClosedRange<Date>? = nil,
        onTap: ((Date) -> Void)? = nil,
        onSelect: @escaping (Date) -> Void,
        @ViewBuilder plotAdornment: @escaping (ChartProxy, CGRect) -> Adornment
    ) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    let frame = geometry[plot]
                    let selectAtX: (CGFloat, (Date) -> Void) -> Void = { x, select in
                        if timeDomain == nil && !(0...frame.width).contains(x) { return }
                        let x = min(max(0, x), frame.width)
                        if let timeDomain, let left = proxy.position(forX: timeDomain.lowerBound), x <= left {
                            select(timeDomain.lowerBound)
                        } else if let timeDomain, let right = proxy.position(forX: timeDomain.upperBound), x >= right {
                            select(timeDomain.upperBound)
                        } else if let time: Date = proxy.value(atX: x) {
                            select(time)
                        }
                    }
                    plotAdornment(proxy, frame)
                    Group {
                        if timeDomain != nil {
                            ForecastHorizontalPan(changed: { _, x in selectAtX(x, onSelect) })
                        } else {
                            Rectangle().fill(.clear)
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 8).onChanged { event in
                                        guard abs(event.translation.width) > abs(event.translation.height) else { return }
                                        selectAtX(event.location.x, onSelect)
                                    }
                                )
                        }
                    }
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { event in selectAtX(event.location.x, onTap ?? onSelect) })
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }
}
