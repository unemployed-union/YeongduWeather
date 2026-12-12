import Charts
import SwiftUI

struct AirQualityCard: View {
    let target: AirQualityLocation
    let title: String
    let isSelected: Bool
    @Environment(\.airKoreaSettings) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var result = AirQualityResult()
    @State private var showsDetail = false

    private struct Refresh: Hashable {
        let target: AirQualityLocation
        let configuration: AirKoreaConfiguration
        let revision: Int
        let active: Bool
    }

    var body: some View {
        if let settings, settings.configuration.enabled {
            let refresh = Refresh(target: target, configuration: settings.configuration,
                                  revision: settings.revision, active: isSelected && scenePhase == .active)
            Button { showsDetail = true } label: {
                WeatherCardContainer(systemImage: "aqi.medium", title: "미세먼지") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(result.snapshot?.current?.grade?.title ?? "현재 자료 없음")
                            .font(.title2.weight(.semibold))
                        if let reading = result.snapshot?.current {
                            ForEach(AirPollutant.allCases) { pollutant in
                                HStack {
                                    Text(pollutant.symbol)
                                    Spacer()
                                    Text(concentrationText(reading[pollutant], pollutant: pollutant))
                                }
                                .font(.subheadline.monospacedDigit())
                                if let value = reading[pollutant] {
                                    AirQualityGradeBar(pollutant: pollutant, concentration: value)
                                }
                            }
                        }
                        if let snapshot = result.snapshot, let latest = snapshot.latest {
                            Text("\(AirQualityPresentation.timestamp(latest.id)) 관측\(snapshot.isStale ? " · 오래된 자료" : "")")
                            Text("\(snapshot.match.station.name) 측정소 · \(AirQualityPresentation.distance(snapshot.match.distanceKm)) · 1시간 농도 기준")
                        }
                        if let issue = result.issue {
                            Text(issue.message)
                        } else if result.snapshot == nil {
                            Text("에어코리아 관측 자료 확인 중")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.white)
                    .accessibilityElement(children: .combine)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("미세먼지 상세 열기")
            .accessibilityIdentifier("air-quality-card")
            .sheet(isPresented: $showsDetail) {
                AirQualityDetailView(title: title, region: target.region, result: result,
                                     configuration: refresh.configuration)
            }
            .task(id: refresh) {
                guard refresh.active else { return }
                if let cached = await AirKoreaRepository.shared.cached(for: refresh.target), !Task.isCancelled {
                    result = AirQualityResult(snapshot: cached)
                }
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                let updated = await AirKoreaRepository.shared.airQuality(for: refresh.target, configuration: refresh.configuration)
                guard !Task.isCancelled else { return }
                result = updated
            }
        }
    }
}

private struct AirQualityGradeBar: View {
    let pollutant: AirPollutant
    let concentration: Int

    var body: some View {
        GeometryReader { geometry in
            let bounds = [0] + pollutant.thresholds.map { $0 + 1 } + [(pollutant.thresholds.last ?? 0) * 2 + 1]
            let index = pollutant.grade(for: concentration).rawValue
            let fraction = Double(concentration - bounds[index]) / Double(bounds[index + 1] - bounds[index])
            let position = (Double(index) + min(1, max(0, fraction))) / 4
            HStack(spacing: 0) {
                ForEach(AirQualityGrade.allCases) { grade in Rectangle().fill(grade.color) }
            }
            .clipShape(Capsule())
            .overlay(alignment: .leading) {
                Circle()
                    .fill(.white)
                    .overlay { Circle().strokeBorder(.black.opacity(0.45), lineWidth: 1) }
                    .frame(width: 9, height: 9)
                    .offset(x: max(0, geometry.size.width - 9) * position)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct AirQualityDetailView: View {
    let title: String
    let region: String?
    let result: AirQualityResult
    let configuration: AirKoreaConfiguration

    @Environment(\.dismiss) private var dismiss
    @State private var pollutant: AirPollutant = .pm10
    @State private var selection: Date?
    @State private var forecasts: [AirQualityForecast] = []
    @State private var forecastsLoaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(title).font(.title3.weight(.semibold))
                    Picker("측정 항목", selection: $pollutant) {
                        ForEach(AirPollutant.allCases) { item in Text(item.title).tag(item) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("air-quality-pollutant")

                    observationSection
                    forecastSection
                    gradeSection
                    sourceSection
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("미세먼지")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .principal) {
                    Label("미세먼지", systemImage: "aqi.medium")
                        .labelStyle(.titleAndIcon)
                        .font(.headline)
                }
            }
        }
        .presentationDetents([.large])
        .task(id: pollutant) {
            selection = nil
            forecasts = []
            forecastsLoaded = false
            guard region != nil else { return }
            let selected = pollutant
            let cached = await AirKoreaRepository.shared.cachedForecast(for: selected)
            guard !Task.isCancelled else { return }
            forecasts = cached
            let updated = await AirKoreaRepository.shared.forecast(for: selected, configuration: configuration)
            guard !Task.isCancelled else { return }
            forecasts = updated
            forecastsLoaded = true
        }
    }

    private var observationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let snapshot = result.snapshot
            let readings = snapshot?.recent ?? []
            let points = readings.compactMap { reading in reading[pollutant].map { AirQualityPoint(id: reading.id, value: $0) } }
            let reading = selection.flatMap { selected in readings.first { $0.id == selected } } ?? snapshot?.current
            Text(concentrationText(reading?[pollutant], pollutant: pollutant))
                .font(.title2.weight(.semibold))
            if let reading {
                Text("\(AirQualityPresentation.timestamp(reading.id)) 관측 · 1시간 농도 기준")
                    .foregroundStyle(.secondary)
            }
            Text("최근 24시간 관측").font(.headline)
            if let snapshot, !points.isEmpty {
                Text("최저 \(points.map(\.value).min() ?? 0) · 최고 \(points.map(\.value).max() ?? 0) ㎍/㎥")
                    .font(.subheadline)
                AirQualityObservationChart(points: points, pollutant: pollutant, now: snapshot.evaluatedAt, selection: $selection)
            } else {
                Text("표시할 관측 자료가 없습니다.").foregroundStyle(.secondary)
            }
        }
    }

    private var forecastSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("지역별 예보").font(.headline)
            if let region {
                Text("\(region) 권역 · 일평균 농도 예보").font(.subheadline).foregroundStyle(.secondary)
                let days = forecastRows(for: region)
                if days.isEmpty {
                    Text(forecastsLoaded ? "제공된 예보가 없습니다." : "예보 확인 중")
                        .foregroundStyle(.secondary)
                }
                ForEach(days, id: \.day) { row in
                    LabeledContent(AirQualityPresentation.day(row.day), value: row.label)
                }
                if days.contains(where: \.weekly) {
                    Text("주간 예보의 낮음·높음은 제공처의 두 단계 등급입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("이 위치의 예보 권역을 확인할 수 없습니다.").foregroundStyle(.secondary)
            }
        }
    }

    private func forecastRows(for region: String) -> [(day: Date, label: String, weekly: Bool)] {
        let today = KMACalendar.startOfDayKST(for: .now)
        let tomorrow = KMACalendar.addingDaysKST(1, to: today)
        var seen: Set<Date> = []
        var rows = forecasts.compactMap { item -> (day: Date, label: String, weekly: Bool)? in
            guard let reportingRegion = item.reportingRegion(for: region),
                  let grade = item.grade(for: reportingRegion), seen.insert(item.id).inserted else { return nil }
            let label = reportingRegion == region ? grade : "\(reportingRegion) · \(grade)"
            return (item.id, label, item.isWeekly)
        }
        guard forecastsLoaded else { return rows }
        for day in [today, tomorrow] where !seen.contains(day) {
            rows.append((day, "자료 없음", false))
        }
        return rows.sorted { $0.day < $1.day }
    }

    private var gradeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("국내 농도 등급 기준").font(.headline)
            let ends = pollutant.thresholds
            let labels = ["0–\(ends[0])", "\(ends[0] + 1)–\(ends[1])",
                          "\(ends[1] + 1)–\(ends[2])", "\(ends[2] + 1) 이상"]
            ForEach(AirQualityGrade.allCases) { grade in
                LabeledContent {
                    Text(labels[grade.rawValue] + " ㎍/㎥")
                } label: {
                    Label(grade.title, systemImage: "circle.fill").foregroundStyle(grade.color)
                }
            }
        }
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let snapshot = result.snapshot {
                Text("\(snapshot.match.station.name) 측정소 · \(AirQualityPresentation.distance(snapshot.match.distanceKm))")
                Text(snapshot.match.station.address)
                if !snapshot.match.station.network.isEmpty { Text(snapshot.match.station.network + " 측정망") }
                if let latest = snapshot.latest {
                    Text("최종 관측 \(AirQualityPresentation.timestamp(latest.id))\(snapshot.isStale ? " · 오래된 자료" : "")")
                }
            }
            if let issue = result.issue { Text(issue.message) }
            Link("출처 · 한국환경공단 에어코리아", destination: URL(string: "https://www.airkorea.or.kr/")!)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

private struct AirQualityPoint: Identifiable {
    let id: Date
    let value: Int
}

private struct AirQualityObservationChart: View {
    let points: [AirQualityPoint]
    let pollutant: AirPollutant
    let now: Date
    @Binding var selection: Date?

    private var groups: [[AirQualityPoint]] {
        var groups: [[AirQualityPoint]] = []
        for point in points {
            if let previous = groups.last?.last, point.id.timeIntervalSince(previous.id) <= 3600 {
                groups[groups.count - 1].append(point)
            } else {
                groups.append([point])
            }
        }
        return groups
    }

    var body: some View {
        let clock = WeatherPresentationFormatter.weatherClock
        Chart {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                ForEach(group) { point in
                    if group.count > 1 {
                        LineMark(x: .value("관측 시각", point.id), y: .value(pollutant.symbol, point.value),
                                 series: .value("관측 구간", index))
                            .foregroundStyle(.teal)
                    }
                    PointMark(x: .value("관측 시각", point.id), y: .value(pollutant.symbol, point.value))
                        .foregroundStyle(pollutant.grade(for: point.value).color)
                        .symbolSize(point.id == selection ? 80 : 22)
                        .accessibilityLabel(AirQualityPresentation.timestamp(point.id))
                        .accessibilityValue("\(point.value) ㎍/㎥")
                }
            }
            if let selection {
                RuleMark(x: .value("선택 시각", selection)).lineStyle(.init(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartXScale(domain: now.addingTimeInterval(-86_400)...now, range: .plotDimension(padding: 0))
        .chartYScale(domain: 0...max(5, Double(points.map(\.value).max() ?? 0) * 1.12))
        .chartXAxis {
            let hour = KMACalendar.gregorianKST.dateInterval(of: .hour, for: now)?.start ?? now
            AxisMarks(values: (0...4).map { hour.addingTimeInterval(Double($0 - 4) * 21_600) }) { tick in
                AxisGridLine()
                if let time = tick.as(Date.self) {
                    let anchor: UnitPoint = tick.index == 0 ? .leading : (tick.index == 4 ? .trailing : .center)
                    AxisValueLabel(anchor: anchor) {
                        Text(clock.hourMinute.string(from: time))
                    }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .trailing) }
        .weatherChartScrubbing { time in
            if let point = points.min(by: { abs($0.id.timeIntervalSince(time)) < abs($1.id.timeIntervalSince(time)) }),
               abs(point.id.timeIntervalSince(time)) <= 1800 {
                selection = point.id
            }
        }
        .frame(height: 190)
        .accessibilityLabel("\(pollutant.title) 최근 24시간 관측 차트")
        .accessibilityIdentifier("air-quality-chart")
    }
}

private func concentrationText(_ value: Int?, pollutant: AirPollutant) -> String {
    guard let value else { return "자료 없음" }
    return "\(value) ㎍/㎥ · \(pollutant.grade(for: value).title)"
}

private extension AirQualityGrade {
    var color: Color {
        switch self {
        case .good: .blue
        case .moderate: .green
        case .poor: .orange
        case .veryPoor: .red
        }
    }
}

private enum AirQualityPresentation {
    static func timestamp(_ date: Date) -> String {
        day(date) + " " + WeatherPresentationFormatter.clockHMStringKST(for: date)
    }

    static func day(_ date: Date) -> String {
        WeatherPresentationFormatter.shortMonthDayKST(for: date)
    }

    static func distance(_ kilometers: Double) -> String {
        "약 " + kilometers.formatted(.number.precision(.fractionLength(1))) + " km"
    }
}
