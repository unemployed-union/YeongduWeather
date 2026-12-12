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

struct ForecastDetailChart: View {
    let day: ForecastDetailDay
    let samples: [ForecastDetailSample]
    let metric: ForecastDetailMetric
    let axis: ForecastDetailAxis
    let unit: String
    let now: Date
    let chartSelection: ForecastDetailChartSelection
    let isPrimary: Bool

    private let timeDomain: ClosedRange<Date>
    private let groups: [ForecastDetailSeries]
    private let gaps: [Range<Date>]
    private let isolated: [ForecastDetailSample]
    private let high: ForecastDetailSample?
    private let low: ForecastDetailSample?
    private let conditions: [(time: Date, condition: WeatherCondition)]

    @ScaledMetric(relativeTo: .caption) private var plotHeight = 190.0

    init(day: ForecastDetailDay, samples: [ForecastDetailSample], metric: ForecastDetailMetric,
         axis: ForecastDetailAxis, unit: String, now: Date, chartSelection: ForecastDetailChartSelection,
         isPrimary: Bool) {
        self.day = day
        self.samples = samples
        self.metric = metric
        self.axis = axis
        self.unit = unit
        self.now = now
        self.chartSelection = chartSelection
        self.isPrimary = isPrimary
        let domain = day.chartTimeDomain(samples: samples, now: now)
        timeDomain = domain
        groups = metric.usesBars ? [] : ForecastDetailSeries.make(from: samples, now: now)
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
        // Choose the icon once per interval, independently from numeric scrubbing.
        let timedConditions = metric.isTemperature ? day.timedConditions : []
        let sectors = Dictionary(grouping: timedConditions) { Int($0.time.timeIntervalSince(day.start) / 10_800) }
        conditions = (0..<8).compactMap { sector in
            let center = day.start.addingTimeInterval(Double(sector) * 10_800 + 5_400)
            return sectors[sector]?.min(by: { abs($0.time.timeIntervalSince(center)) < abs($1.time.timeIntervalSince(center)) })
        }
    }

    var body: some View {
        let clock = WeatherPresentationFormatter.weatherClock
        let domain = axis.domain
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(gaps, id: \.lowerBound) { gap in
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
                    ForEach(samples.filter { $0.value > 0 }) { sample in
                        BarMark(x: .value("시각", sample.id), y: .value(metric.title, sample.value), width: .fixed(7))
                            .foregroundStyle(metricColor.opacity(sample.id < now ? 0.4 : 0.75))
                    }
                } else {
                    // Fill regions share just one boundary coordinate, with no overlapping span.
                    ForEach(groups.filter { $0.points.count > 1 }) { series in
                        ForEach(series.points) { point in
                            lineMarks(for: point, series: series, lowerBound: domain.lowerBound)
                        }
                    }
                    ForEach(isolated) { sample in
                        PointMark(x: .value("시각", sample.id), y: .value(metric.title, sample.value))
                            .symbolSize(CGSize(width: 6, height: 2.5))
                            .symbol { Capsule().frame(width: 6, height: 2.5) }
                            .foregroundStyle((metric.isTemperature ? temperatureColor(sample.value) : metricColor)
                                .opacity(sample.id < now ? 0.55 : 1))
                    }
                }

                if day.start <= now && now < day.end {
                    RuleMark(x: .value("현재 시각", now))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }

                if metric.isTemperature, let high, let low, high.value != low.value {
                    let span = domain.upperBound - domain.lowerBound
                    extremaMark(high, label: "최고", position: domain.upperBound - high.value < span * 0.12 ? .bottom : .top)
                    extremaMark(low, label: "최저", position: low.value - domain.lowerBound < span * 0.12 ? .top : .bottom)
                }
            }
            .chartXScale(domain: timeDomain, range: .plotDimension(padding: 8))
            .chartYScale(domain: domain)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23].map { KMACalendar.addingHoursKST($0, to: day.start) }) { tick in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    AxisTick()
                    if let date = tick.as(Date.self) {
                        let anchor: UnitPoint = date == day.start ? .leading : (date == day.finalForecastHour ? .trailing : .center)
                        AxisValueLabel(anchor: anchor) {
                            Text(clock.hour.string(from: date))
                                .font(.caption2.monospacedDigit())
                        }
                    }
                }
            }
            .chartYAxis {
                if let ticks = axis.ticks {
                    AxisMarks(position: .trailing, values: ticks, content: yAxisMark)
                } else {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 5), content: yAxisMark)
                }
            }
            .weatherChartScrubbing(timeDomain: timeDomain, onTap: { select(at: $0, toggles: true) }) { time in
                select(at: time, toggles: false)
            } plotAdornment: { proxy, frame in
                conditionIcons(proxy: proxy, frame: frame)
                ForecastDetailSelectionGuide(selection: chartSelection, metric: metric, samples: samples,
                                             isPrimary: isPrimary, proxy: proxy, frame: frame)
            }
            .frame(height: min(plotHeight, 280))
            .padding(.top, metric.isTemperature ? 26 : 0)
            .modifier(ForecastDetailChartAccessibility(selection: chartSelection, metric: metric, samples: samples,
                                                      isPrimary: isPrimary, unit: unit))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { legend(gaps: !gaps.isEmpty) }
                VStack(alignment: .leading, spacing: 4) { legend(gaps: !gaps.isEmpty) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func legend(gaps: Bool) -> some View {
        if samples.contains(where: { $0.id < now }) {
            Label("지난 시각", systemImage: "line.horizontal.dashed")
        }
        if samples.contains(where: { $0.id >= now }) {
            Label("이후 시각", systemImage: "minus")
        }
        if day.start <= now && now < day.end {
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
        let value = ForecastDetailScrubValue.resolve(at: time, samples: samples, interpolates: !metric.usesBars)
        let previous = chartSelection.value(for: metric, samples: samples, isPrimary: isPrimary)
        if let value, !(toggles && previous.map({ abs($0.point.id.timeIntervalSince(value.point.id)) <= 5 * 60 }) == true) {
            chartSelection.select(value.point.id, metric: metric)
        } else {
            chartSelection.clear()
        }
    }

    private func conditionIcons(proxy: ChartProxy, frame: CGRect) -> some View {
        ForEach(conditions, id: \.time) { reading in
            if let x = proxy.position(forX: reading.time) {
                WeatherConditionIconView(condition: reading.condition,
                    isDaytime: WeatherSceneTheme.isDaytimeKST(at: reading.time), font: .footnote)
                    .opacity(reading.time < now ? 0.55 : 1)
                    .position(x: frame.minX + x, y: frame.minY - 12)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ChartContentBuilder
    private func lineMarks(for point: ForecastDetailPlotPoint, series: ForecastDetailSeries, lowerBound: Double) -> some ChartContent {
        let time = PlottableValue.value("시각", point.id)
        let value = PlottableValue.value(metric.title, point.value)
        let opacity = series.isPast ? 0.55 : 1.0
        let group = PlottableValue.value("자료 구간", series.id.timeIntervalSinceReferenceDate)

        if metric.isTemperature {
            AreaMark(x: time, yStart: .value("기준", lowerBound), yEnd: value, series: group)
                .interpolationMethod(.linear)
                .foregroundStyle(
                    LinearGradient(colors: [.teal.opacity(opacity * 0.32), .blue.opacity(opacity * 0.07)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .alignsMarkStylesWithPlotArea()
        }
        LineMark(x: time, y: value, series: group)
            .interpolationMethod(.linear)
            .lineStyle(StrokeStyle(lineWidth: metric.isTemperature ? 3 : 2.5, lineCap: .round, lineJoin: .round,
                                   dash: series.isPast ? [5, 5] : []))
            .foregroundStyle(lineGradient(opacity: opacity))
            .alignsMarkStylesWithPlotArea()
    }

    private func extremaMark(_ point: ForecastDetailSample, label: String, position: AnnotationPosition) -> some ChartContent {
        PointMark(x: .value("시각", point.id), y: .value(metric.title, point.value))
            .symbolSize(38)
            .foregroundStyle(temperatureColor(point.value))
            .annotation(position: position, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
    }

    private func lineGradient(opacity: Double) -> LinearGradient {
        let low = axis.domain.lowerBound
        let high = axis.domain.upperBound
        let colors = metric.isTemperature
            ? [temperatureColor(high), temperatureColor((high + low) / 2), temperatureColor(low)]
            : [metricColor, metricColor]
        return LinearGradient(colors: colors.map { $0.opacity(opacity) }, startPoint: .top, endPoint: .bottom)
    }

    private var metricColor: Color {
        switch metric {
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
        let celsius = unit == "°F" ? (value - 32) * 5 / 9 : value
        return WeatherSceneTheme.color(forTemperatureCelsius: celsius)
    }

    private func axisLabel(_ value: Double) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...1)))
        return number + (metric.isTemperature ? "°" : unit)
    }

}

private struct ForecastDetailSelectionGuide: View {
    let selection: ForecastDetailChartSelection
    let metric: ForecastDetailMetric
    let samples: [ForecastDetailSample]
    let isPrimary: Bool
    let proxy: ChartProxy
    let frame: CGRect

    var body: some View {
        if let value = selection.value(for: metric, samples: samples, isPrimary: isPrimary),
           let x = proxy.position(forX: value.point.id), let y = proxy.position(forY: value.point.value) {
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
                        .preference(key: ForecastPlotFrames.self, value: timeDomain == nil ? [] : [
                            frame.offsetBy(dx: geometry.frame(in: .named("forecast-page")).minX,
                                           dy: geometry.frame(in: .named("forecast-page")).minY)
                        ])
                }
            }
        }
    }
}
