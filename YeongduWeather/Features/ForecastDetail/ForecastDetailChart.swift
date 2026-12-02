import Charts
import SwiftUI

struct ForecastDetailChart: View {
    let day: ForecastDetailDay
    let samples: [ForecastDetailSample]
    let metric: ForecastDetailMetric
    let unit: String
    let now: Date
    let selection: Date?
    let onSelect: (ForecastDetailSample) -> Void

    @ScaledMetric(relativeTo: .caption) private var plotHeight = 190.0

    var body: some View {
        let domain = yDomain
        let groups = ForecastDetailSeries.make(from: samples, now: now)
        let gaps = ForecastDetailSeries.gaps(in: day.start..<day.end, samples: samples)
        let selected = samples.first { $0.id == selection }
        let high = samples.max { $0.value < $1.value }
        let low = samples.min { $0.value < $1.value }

        VStack(alignment: .leading, spacing: 8) {
            if metric.isTemperature { conditionStrip }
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

                ForEach(groups) { series in
                    ForEach(series.samples) { sample in
                        marks(for: sample, series: series, lowerBound: domain.lowerBound)
                    }
                }

                if day.start <= now && now < day.end {
                    RuleMark(x: .value("현재 시각", now))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }

                if metric.isTemperature, let high, let low, high.value != low.value {
                    extremaMark(high, label: "최고", position: .top)
                    extremaMark(low, label: "최저", position: .bottom)
                }

                if let selected {
                    RuleMark(x: .value("선택 시각", selected.id))
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                    PointMark(x: .value("선택 시각", selected.id), y: .value(metric.title, selected.value))
                        .symbolSize(90)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .chartXScale(domain: day.start...day.end)
            .chartPlotStyle { $0.clipped() }
            .chartYScale(domain: domain)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24].map { KMACalendar.addingHoursKST($0, to: day.start) }) { tick in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    AxisTick()
                    AxisValueLabel {
                        if let date = tick.as(Date.self) {
                            Text(date == day.end ? "24:00"
                                 : WeatherPresentationFormatter.hourSlotLabelKST(for: date, now: day.end))
                                .font(.caption2.monospacedDigit())
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 5)) { tick in
                    AxisGridLine()
                    AxisValueLabel {
                        if let value = tick.as(Double.self) {
                            Text(axisLabel(value)).font(.caption2.monospacedDigit())
                        }
                    }
                }
            }
            .weatherChartScrubbing { time in
                guard (day.start..<day.end).contains(time),
                      let point = ForecastDetailSample.nearest(to: time, in: samples) else { return }
                onSelect(point)
            }
            .frame(height: min(plotHeight, 280))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(metric.title + " 시간별 차트")
            .accessibilityIdentifier("forecast-chart-\(metric.rawValue)")
            .accessibilityValue(accessibilityValue(selected))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    if let point = samples.first(where: { $0.id > (selection ?? .distantPast) }) { onSelect(point) }
                case .decrement:
                    if let point = samples.last(where: { $0.id < (selection ?? .distantFuture) }) { onSelect(point) }
                @unknown default:
                    break
                }
            }

            if let selected {
                Text(accessibilityValue(selected))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("forecast-chart-selected-time-\(metric.rawValue)")
            }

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
        if let reading = samples.first(where: { $0.reading.isObserved })?.reading {
            Label(reading.sourceLabel(for: metric), systemImage: "diamond.fill")
        }
        if metric == .apparent {
            if let calculatedReading = samples.first(where: { !$0.reading.isObserved && !$0.reading.apparent.isAirTemperatureFallback })?.reading {
                Label(calculatedReading.sourceLabel(for: metric), systemImage: "circle.fill")
            }
            if samples.contains(where: { !$0.reading.isObserved && $0.reading.apparent.isAirTemperatureFallback }) {
                Label("실제 기온 대체", systemImage: "circle.dotted")
            }
        } else if let reading = samples.first(where: { !$0.reading.isObserved })?.reading {
            Label(reading.sourceLabel(for: metric), systemImage: "circle")
        }
        if day.start <= now && now < day.end {
            Label("현재 시각", systemImage: "line.vertical")
        }
        if gaps {
            Label("수치 없음", systemImage: "square.dashed")
        }
    }

    private var conditionStrip: some View {
        // Use only the available readings nearest each time, at most one per 3-hour sector.
        let readings = Dictionary(grouping: samples) { Int($0.id.timeIntervalSince(day.start) / 10_800) }
        return HStack(spacing: 0) {
            ForEach(0..<8) { sector in
                Group {
                    if let sample = readings[sector]?.first {
                        WeatherConditionIconView(condition: sample.reading.condition,
                            isDaytime: WeatherSceneTheme.isDaytimeKST(at: sample.id), font: .footnote)
                            .opacity(!sample.reading.isObserved && sample.id < now ? 0.6 : 1)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 22)
            }
        }
        .padding(.trailing, 28)
        .accessibilityHidden(true)
    }

    private var yDomain: ClosedRange<Double> {
        if metric.isPercentage { return 0...100 }
        let low = samples.map(\.value).min() ?? 0
        let high = samples.map(\.value).max() ?? 0
        if metric.isTemperature {
            return (floor(low / 5) * 5 - 5)...(ceil(high / 5) * 5 + 5)
        }
        return 0...max(1, ceil(high * 1.12))
    }

    @ChartContentBuilder
    private func marks(for sample: ForecastDetailSample, series: ForecastDetailSeries, lowerBound: Double) -> some ChartContent {
        let time = PlottableValue.value("시각", sample.id)
        let value = PlottableValue.value(metric.title, sample.value)
        let color = metric.isTemperature ? temperatureColor(sample.value) : metricColor
        let opacity = series.isPastForecast ? 0.48 : 1.0
        let group = PlottableValue.value("자료 구간", series.id.timeIntervalSinceReferenceDate)

        if metric.usesBars && sample.value > 0 {
            BarMark(x: time, y: value, width: .fixed(7))
                .foregroundStyle(color.opacity(opacity * 0.75))
        } else if !metric.usesBars && series.samples.count > 1 {
            if metric.isTemperature {
                AreaMark(x: time, yStart: .value("기준", lowerBound), yEnd: value, series: group)
                    .foregroundStyle(
                        LinearGradient(colors: [.teal.opacity(opacity * 0.26), .blue.opacity(opacity * 0.04)],
                                       startPoint: .top, endPoint: .bottom)
                    )
            }
            LineMark(x: time, y: value, series: group)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: series.isPastForecast ? [4, 4] : []))
                .foregroundStyle(lineGradient(opacity: opacity))
                .alignsMarkStylesWithPlotArea()
        }

        if sample.reading.isObserved {
            PointMark(x: time, y: value)
                .symbol(.diamond)
                .symbolSize(48)
                .foregroundStyle(color.opacity(opacity))
                .accessibilityLabel(sample.reading.sourceLabel(for: metric))
                .accessibilityValue("\(WeatherPresentationFormatter.clockHMStringKST(for: sample.id)) \(axisLabel(sample.value))")
        } else if metric == .apparent && sample.reading.apparent.isAirTemperatureFallback {
            PointMark(x: time, y: value)
                .symbol(.circle.strokeBorder(lineWidth: 1.5))
                .symbolSize(24)
                .foregroundStyle(color.opacity(opacity))
                .accessibilityLabel(sample.reading.sourceLabel(for: metric))
                .accessibilityValue("\(WeatherPresentationFormatter.clockHMStringKST(for: sample.id)) \(axisLabel(sample.value))")
        } else {
            PointMark(x: time, y: value)
                .symbol(.circle)
                .symbolSize(15)
                .foregroundStyle(color.opacity(opacity))
                .accessibilityLabel(sample.reading.sourceLabel(for: metric))
                .accessibilityValue("\(WeatherPresentationFormatter.clockHMStringKST(for: sample.id)) \(axisLabel(sample.value))")
        }
    }

    private func extremaMark(_ point: ForecastDetailSample, label: String, position: AnnotationPosition) -> some ChartContent {
        PointMark(x: .value("시각", point.id), y: .value(metric.title, point.value))
            .symbolSize(38)
            .foregroundStyle(temperatureColor(point.value))
            .annotation(position: position, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
    }

    private func lineGradient(opacity: Double) -> LinearGradient {
        let low = yDomain.lowerBound
        let high = yDomain.upperBound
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

    private func accessibilityValue(_ selected: ForecastDetailSample?) -> String {
        guard let selected else { return "조절하여 제공 시각을 선택하세요" }
        let label = selected.reading.sourceLabel(for: metric)
        return "\(WeatherPresentationFormatter.clockHMStringKST(for: selected.id)) \(label), \(axisLabel(selected.value))"
    }
}


extension View {
    func weatherChartScrubbing(onSelect: @escaping (Date) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    let frame = geometry[plot]
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { event in select(event.location.x, width: frame.width, proxy: proxy, onSelect: onSelect) })
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 8).onChanged { event in
                                guard abs(event.translation.width) > abs(event.translation.height) else { return }
                                select(event.location.x, width: frame.width, proxy: proxy, onSelect: onSelect)
                            }
                        )
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }

    private func select(_ x: CGFloat, width: CGFloat, proxy: ChartProxy, onSelect: (Date) -> Void) {
        guard x >= 0, x < width, let time: Date = proxy.value(atX: x) else { return }
        onSelect(time)
    }
}
