import Charts
import SwiftUI

struct ForecastDetailView: View {
    let request: ForecastDetailRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.weatherPreferences) private var preferences
    @State private var selectedDay: Date
    @State private var selectedTime: Date?
    @State private var selectedMetric: ForecastDetailMetric?
    @State private var category: ForecastDetailTopic
    @State private var temperatureMetric: ForecastDetailMetric = .temperature
    @State private var warnings = KMAWarningsState()
    @State private var hasOpenedWarnings: Bool

    init(request: ForecastDetailRequest) {
        self.request = request
        _selectedDay = State(initialValue: request.initialDay)
        _selectedTime = State(initialValue: request.initialTime)
        _category = State(initialValue: request.initialTopic)
        _hasOpenedWarnings = State(initialValue: request.initialTopic == .warnings)
    }

    var body: some View {
        NavigationStack {
            sheetContent
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(category.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("forecast-detail-close")
                }
                ToolbarItem(placement: .principal) {
                    Label(category.title, systemImage: category.icon)
                        .labelStyle(.titleAndIcon)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        ForEach(ForecastDetailTopic.allCases.filter {
                            $0 == category || request.data.supports($0, preferences: preferences)
                        }) { option in
                            Button {
                                if category != option {
                                    category = option
                                    selectedTime = nil
                                    selectedMetric = nil
                                    if option == .warnings { hasOpenedWarnings = true }
                                }
                            } label: {
                                Label(option.title, systemImage: option == category ? "checkmark" : option.icon)
                            }
                        }
                    } label: {
                        Label("기상 정보 종류", systemImage: "line.3.horizontal.decrease")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("forecast-detail-metric-menu")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task(id: hasOpenedWarnings) {
            if hasOpenedWarnings && !request.data.isMock { await warnings.loadIfNeeded() }
        }
        .environment(\.calendar, KMACalendar.gregorianKST)
        .environment(\.timeZone, KMACalendar.kstTimeZone)
    }

    @ViewBuilder
    private var sheetContent: some View {
        if category == .warnings && !request.data.isMock {
            KMAWarningsContent(state: warnings)
        } else {
            let day = request.data.day(at: selectedDay)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if category.hasDates { datePicker }
                    VStack(alignment: .leading, spacing: 16) {
                        if category.primaryMetric != nil {
                            summary(for: day)
                            if day.hasData {
                                ForEach(category.metrics.filter {
                                    category != .conditions || ![.snow, .wave].contains($0)
                                        || day.availability(for: $0, preferences: preferences) != .unavailable
                                }) { metric in
                                    metricSection(metric, on: day)
                                }
                            } else {
                                ContentUnavailableView("날씨 데이터 없음", systemImage: "calendar.badge.exclamationmark",
                                                       description: Text("이 날짜에 저장된 관측이나 예보가 없습니다."))
                            }
                        } else {
                            nonChartContent(for: day)
                        }
                        information(for: day)
                    }
                    .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
                }
                .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 28)
            }
        }
    }

    private var datePicker: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(request.data.dateOptions, id: \.self) { date in
                        let selected = selectedDay == date
                        let today = request.data.today == date
                        let available = request.data.day(at: date).hasData
                        Button {
                            selectedDay = date
                            selectedTime = nil
                            selectedMetric = nil
                        } label: {
                            VStack(spacing: 4) {
                                Text(weekday(date)).font(.caption.weight(.medium))
                                Text(KMACalendar.gregorianKST.component(.day, from: date), format: .number)
                                    .font(.callout.weight(.semibold).monospacedDigit())
                                    .padding(6)
                                    .frame(minWidth: 38, minHeight: 38)
                                    .background(selected ? Color.accentColor : .clear, in: Circle())
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .overlay {
                                        if today && !selected { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) }
                                    }
                            }
                            .frame(minWidth: 46, minHeight: 58)
                            .foregroundStyle(today ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(!available)
                        .opacity(available ? 1 : 0.42)
                        .id(date)
                        .accessibilityLabel(fullDate(date) + (today ? ", 오늘" : "") + (available ? "" : ", 데이터 없음"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("forecast-date-\(KMACalendar.isoDateStringKST(for: date))")
                    }
                }
                .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedDay, initial: true) { previous, date in
                withAnimation(reduceMotion || previous == date ? nil : .easeInOut(duration: 0.22)) {
                    reader.scrollTo(date, anchor: .center)
                }
            }
        }
    }

    private func summary(for day: ForecastDetailDay) -> some View {
        let baseMetric = category.primaryMetric ?? .temperature
        let metric = selectedMetric ?? (baseMetric == .temperature ? temperatureMetric : baseMetric)
        let samples = day.samples(for: metric, preferences: preferences)
        let picked = selectedTime.flatMap { time in samples.first { $0.id == time } }
        let representative = representativeReading(for: metric, on: day)
        let reading = picked?.reading ?? selectedTime.flatMap { time in
            if let observation = day.observation, observation.observedAt == time { return .observed(observation) }
            return day.hourly.first { $0.validAt == time }.map(ForecastDetailReading.forecast)
        } ?? representative
        let value = reading.flatMap { valueText(for: metric, in: $0) }
        let condition = reading?.condition ?? day.representativeCondition
        let iconTime = reading?.date ?? day.start.addingTimeInterval(43_200)

        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(request.locationName).font(.headline)
                    Spacer(minLength: 8)
                    Text(fullDate(day.start)).font(.subheadline).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.locationName).font(.headline)
                    Text(fullDate(day.start)).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if day.hasData {
                HStack(spacing: 9) {
                    if let value {
                        Text(value)
                            .font(.largeTitle.weight(.medium).monospacedDigit())
                            .accessibilityLabel("\(metric.title) \(value)")
                    }
                    if let condition, category == .conditions {
                        WeatherConditionIconView(condition: condition,
                            isDaytime: WeatherSceneTheme.isDaytimeKST(at: iconTime), font: .title2)
                    }
                }
                if let reading {
                    if category == .conditions {
                        Text(WeatherPresentationFormatter.conditionText(for: condition)).font(.subheadline)
                        if reading.isObserved, let sky = condition?.skyProvenance, sky.product != .ultraShortNowcast {
                            Text("하늘 상태 \(sky.product.detailTitle)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(timeLabel(for: reading, metric: metric)).font(.subheadline)
                    if value == nil {
                        Text("\(metric.title) 수치 없음").font(.caption).foregroundStyle(.secondary)
                    }
                    if metric == .apparent {
                        if let detail = WeatherPresentationFormatter.apparentTemperatureDetail(
                            reading.apparent, unit: preferences.temperatureUnit
                        ) {
                            Text(detail.caption).font(.caption).foregroundStyle(.secondary)
                        } else if let unavailableReason = WeatherPresentationFormatter.apparentTemperatureUnavailableReason(reading.apparent) {
                            Text(unavailableReason).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if metric == .wind {
                        windSummary(reading.wind)
                    }
                    if value != nil {
                        let sources = Set(reading.sources(for: metric).map(\.product.detailTitle)).sorted()
                        Text(sources.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                } else if let maximum = day.daily?.maxPrecipitationProbabilityPercent, metric == .probability {
                    Text("\(maximum)%").font(.largeTitle.weight(.medium).monospacedDigit())
                    Text("일별 최대 강수확률 · 예보").font(.subheadline)
                } else if let condition, category == .conditions {
                    Text(WeatherPresentationFormatter.conditionText(for: condition) + " · 일별 요약")
                        .font(.subheadline)
                }
                if category == .conditions || baseMetric.isTemperature {
                    extremaSummary(for: day, metric: baseMetric == .apparent ? .apparent : temperatureMetric)
                }
            }
            if request.data.isMock || request.data.isSaved {
                Text(request.data.isMock ? "예시 데이터" : "저장된 자료")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func extremaSummary(for day: ForecastDetailDay, metric: ForecastDetailMetric) -> some View {
        if metric == .temperature, let daily = day.daily,
           daily.minTemperature != nil || daily.maxTemperature != nil {
            let low = WeatherPresentationFormatter.degreeText(daily.minTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            let high = WeatherPresentationFormatter.degreeText(daily.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            Text("일 최고 \(high) · 최저 \(low)")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            let values = day.samples(for: metric, preferences: preferences).map(\.value)
            if let low = values.min(), let high = values.max() {
                Text("제공 시각 기준 최고 \(formatted(high, metric: metric)) · 최저 \(formatted(low, metric: metric))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func metricSection(_ sectionMetric: ForecastDetailMetric, on day: ForecastDetailDay) -> some View {
        let metric = sectionMetric == .temperature ? temperatureMetric : sectionMetric
        let samples = day.samples(for: metric, preferences: preferences)
        return VStack(alignment: .leading, spacing: 12) {
            Text(metric.title).font(.headline).accessibilityAddTraits(.isHeader)
            if metric == .probability, let daily = day.daily {
                if let maximum = daily.maxPrecipitationProbabilityPercent {
                    LabeledContent("일별 최대 강수확률", value: "\(maximum)%").font(.subheadline)
                }
                if samples.isEmpty {
                    let halves = [("오전", daily.morning), ("오후", daily.afternoon)].compactMap { label, forecast in
                        forecast?.precipitationProbabilityPercent.map { (label, $0) }
                    }
                    ForEach(halves, id: \.0) { label, probability in
                        LabeledContent(label) {
                            ProgressView(value: Double(probability), total: 100) {
                                Text("\(probability)%").monospacedDigit()
                            }
                            .tint(.cyan)
                        }
                        .font(.subheadline)
                    }
                }
            }
            if let high = samples.map(\.value).max(), metric == .wind || metric == .wave {
                Text("제공 시각 기준 최대 \(formatted(high, metric: metric))").font(.subheadline)
            }
            if metric == .humidity, let low = samples.map(\.value).min(), let high = samples.map(\.value).max() {
                Text("제공 시각 기준 \(formatted(low, metric: metric))~\(formatted(high, metric: metric))").font(.subheadline)
            }
            if !samples.isEmpty {
                ForecastDetailChart(
                    day: day,
                    samples: samples,
                    metric: metric,
                    unit: metric.unit(in: preferences),
                    now: request.data.referenceDate,
                    selection: selectedMetric == nil || selectedMetric == metric ? selectedTime : nil
                ) { point in
                    selectedTime = point.id
                    selectedMetric = metric
                }
                if metric == .apparent {
                    Text("기상청 산출식을 적용하며, 적용 범위를 벗어난 경우 실제 기온을 대체 추정값으로 사용합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if metric.isTemperature {
                    Text("점은 제공 시각의 값입니다. 옅은 점선은 지나간 예보입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if metric == .temperature, let daily = day.daily,
                      daily.minTemperature != nil || daily.maxTemperature != nil {
                dailyTemperatureRange(daily)
            } else {
                Text(emptyMessage(metric, day: day))
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            if sectionMetric == .temperature {
                Picker("온도 종류", selection: $temperatureMetric) {
                    Text("실제 온도").tag(ForecastDetailMetric.temperature)
                    Text("체감 온도").tag(ForecastDetailMetric.apparent)
                }
                .pickerStyle(.segmented)
                .onChange(of: temperatureMetric) { _, _ in selectedMetric = nil }

                if day.hourly.isEmpty, let daily = day.daily {
                    halfDaySummary(daily)
                }
            }

            if [.precipitation, .snow, .wind].contains(metric) {
                supplementalValues(metric, day: day)
            }
            if category == .conditions { Text(metric.explanation).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func dailyTemperatureRange(_ daily: DailyForecast) -> some View {
        let low = daily.minTemperature?.valueCelsius
        let high = daily.maxTemperature?.valueCelsius
        return VStack(alignment: .leading, spacing: 8) {
            Text("일별 기온 예보").font(.subheadline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text("최저 \(WeatherPresentationFormatter.degreeText(low, unit: preferences.temperatureUnit))")
                    if low != nil, high != nil {
                        TemperatureRangeBarView(dayMin: low, dayMax: high, overallSpan: request.data.temperatureSpan)
                            .frame(minWidth: 44, maxHeight: 6)
                            .accessibilityHidden(true)
                    }
                    Text("최고 \(WeatherPresentationFormatter.degreeText(high, unit: preferences.temperatureUnit))")
                }
                VStack(alignment: .leading) {
                    Text("최저 \(WeatherPresentationFormatter.degreeText(low, unit: preferences.temperatureUnit))")
                    Text("최고 \(WeatherPresentationFormatter.degreeText(high, unit: preferences.temperatureUnit))")
                }
            }
            .font(.callout.monospacedDigit())
            Text("이 날짜에는 시간별 기온 예보가 제공되지 않습니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func halfDaySummary(_ daily: DailyForecast) -> some View {
        if let morning = daily.morning { halfDayRow("오전", forecast: morning) }
        if let afternoon = daily.afternoon { halfDayRow("오후", forecast: afternoon) }
    }

    private func halfDayRow(_ title: String, forecast: HalfDayForecast) -> some View {
        let probability = forecast.precipitationProbabilityPercent.map { " · 강수확률 \($0)%" } ?? ""
        return Text("\(title) · \(WeatherPresentationFormatter.conditionText(for: forecast.condition))\(probability)")
            .font(.subheadline)
    }

    @ViewBuilder
    private func supplementalValues(_ metric: ForecastDetailMetric, day: ForecastDetailDay) -> some View {
        let rows = day.hourly.compactMap { slot -> (Date, String)? in
            switch metric {
            case .precipitation:
                guard slot.hourlyPrecipitation.isAvailable,
                      metric.numericValue(in: .forecast(slot), preferences: preferences) == nil else { return nil }
                return (slot.validAt, WeatherPresentationFormatter.precipitationText(slot.hourlyPrecipitation))
            case .snow:
                guard slot.hourlySnowfall.isAvailable,
                      metric.numericValue(in: .forecast(slot), preferences: preferences) == nil else { return nil }
                return (slot.validAt, WeatherPresentationFormatter.snowfallText(slot.hourlySnowfall))
            case .wind:
                let speed = WeatherPresentationFormatter.windSpeedText(slot.wind.speed, unit: preferences.windSpeedUnit)
                guard slot.wind.hasReportedValue else { return nil }
                return (slot.validAt, WeatherPresentationFormatter.windDirectionSummary(slot.wind) + " · " + speed)
            default:
                return nil
            }
        }
        if !rows.isEmpty {
            DisclosureGroup(metric == .wind ? "시간별 풍향·풍속 예보" : "시간별 범위·정성 예보") {
                ForEach(rows, id: \.0) { row in
                    LabeledContent(WeatherPresentationFormatter.clockHMStringKST(for: row.0), value: row.1)
                        .font(.subheadline)
                }
            }
            .font(.subheadline)
        }
        if metric == .precipitation, let observation = day.observation,
           observation.hourlyPrecipitation.isAvailable,
           metric.numericValue(in: .observed(observation), preferences: preferences) == nil {
            LabeledContent("\(WeatherPresentationFormatter.clockHMStringKST(for: observation.observedAt)) 관측",
                           value: WeatherPresentationFormatter.precipitationText(observation.hourlyPrecipitation))
                .font(.subheadline)
        }
    }

    private func representativeReading(for metric: ForecastDetailMetric, on day: ForecastDetailDay) -> ForecastDetailReading? {
        let today = day.start == request.data.today
        if today, let current = request.data.visibleCurrent {
            let reading = ForecastDetailReading.observed(current)
            if valueText(for: metric, in: reading) != nil { return reading }
        }
        let target = today ? request.data.referenceDate : day.start.addingTimeInterval(43_200)
        let readings = day.hourly.map(ForecastDetailReading.forecast)
            + (today ? [] : day.observation.map { [.observed($0)] } ?? [])
        let usable = readings.filter { valueText(for: metric, in: $0) != nil }
        let nearest = usable.min { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }
        if !today { return nearest }
        if let nearest, abs(nearest.date.timeIntervalSince(target)) <= 3600 { return nearest }
        if category == .conditions, let current = request.data.visibleCurrent { return .observed(current) }
        return nil
    }

    private func valueText(for metric: ForecastDetailMetric, in reading: ForecastDetailReading) -> String? {
        if let value = metric.numericValue(in: reading, preferences: preferences) {
            return formatted(value, metric: metric)
        }
        switch metric {
        case .precipitation where reading.precipitation.isAvailable:
            return WeatherPresentationFormatter.precipitationText(reading.precipitation)
        case .wind where reading.wind.speed != .unavailable:
            return WeatherPresentationFormatter.windSpeedText(reading.wind.speed, unit: preferences.windSpeedUnit)
        case .wind where reading.wind.directionDegrees != nil:
            return WeatherPresentationFormatter.windDirectionSummary(reading.wind)
        case .snow:
            if case .forecast(let slot) = reading, slot.hourlySnowfall.isAvailable {
                return WeatherPresentationFormatter.snowfallText(slot.hourlySnowfall)
            }
            return nil
        default: return nil
        }
    }

    private func windSummary(_ wind: WindVector) -> some View {
        HStack(spacing: 12) {
            if let degrees = wind.directionDegrees {
                WindDirectionDial(degrees: degrees, tint: .primary, size: 54)
            }
            VStack(alignment: .leading, spacing: 4) {
                if wind.directionDegrees != nil {
                    Text(WeatherPresentationFormatter.windDirectionSummary(wind)).font(.subheadline)
                }
                if let components = WeatherPresentationFormatter.windVectorComponentSummary(wind, unit: preferences.windSpeedUnit) {
                    Text(components).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func nonChartContent(for day: ForecastDetailDay) -> some View {
        if category == .lightning {
            Text(fullDate(day.start)).font(.headline)
            let rows = day.hourly.filter { $0.condition.lightning?.forecastText != nil }
            if rows.isEmpty {
                ContentUnavailableView("낙뢰 예보 없음", systemImage: category.icon,
                                       description: Text("선택한 날짜에 제공된 낙뢰 자료가 없습니다."))
            } else {
                ForEach(rows) { slot in
                    LabeledContent(WeatherPresentationFormatter.clockHMStringKST(for: slot.validAt),
                                   value: slot.condition.lightning?.forecastText ?? "")
                }
            }
        } else if category == .outlook, let outlook = request.data.outlook {
            Text("발표 \(timestamp(outlook.provenance.issuedAt))").font(.subheadline).foregroundStyle(.secondary)
            Text(outlook.summaryText).font(.body)
        } else {
            ContentUnavailableView("자료 미제공", systemImage: category.icon,
                                   description: Text(category.explanation))
        }
    }

    private func information(for day: ForecastDetailDay) -> some View {
        let sources = provenances(for: day)
        return VStack(alignment: .leading, spacing: 8) {
            if category.primaryMetric != nil || category == .lightning || category == .outlook {
                Text(category.explanation).font(.subheadline)
            }
            if category.primaryMetric == nil {
                LabeledContent("지역", value: request.locationName)
            }
            if !sources.isEmpty {
                let names = Set(sources.map(\.product.detailTitle)).sorted().joined(separator: " · ")
                LabeledContent("출처", value: request.data.isMock ? "예시 · \(names)" : "기상청 · \(names)")
                if let latest = sources.map(\.fetchedAt).max() {
                    LabeledContent("자료 수신", value: timestamp(latest))
                }
            }
            if category.hasDates {
                if let daily = day.daily, category == .conditions || category == .temperature || category == .probability {
                    switch daily.resolution {
                    case .grid5km:
                        LabeledContent("일별 예보 범위", value: "5 km 격자")
                    case .regionalMidTerm:
                        LabeledContent("일별 예보 범위", value: "중기 예보 구역")
                    case .mergedGridAndRegional:
                        LabeledContent("일별 예보 범위", value: "5 km 격자 · 중기 예보 구역")
                    }
                }
                LabeledContent("날씨 스냅샷 생성", value: timestamp(request.data.updatedAt))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func provenances(for day: ForecastDetailDay) -> [DataProvenance] {
        switch category {
        case .outlook: return request.data.outlook.map { [$0.provenance] } ?? []
        case .lightning:
            return day.hourly.filter { $0.condition.lightning?.forecastText != nil }.map(\.primaryProvenance)
        default:
            let metrics = category.metrics.map { $0 == .temperature ? temperatureMetric : $0 }
            var dailySources: [DataProvenance] = []
            if let daily = day.daily {
                if metrics.contains(.temperature) {
                    dailySources += [daily.minTemperature?.provenance, daily.maxTemperature?.provenance].compactMap { $0 }
                }
                if metrics.contains(.probability) || category == .conditions {
                    dailySources += daily.provenances.filter {
                        $0.product == .midTermLandForecast || $0.product == .shortTermForecast
                    }
                }
            }
            let skySource = category == .conditions ? day.observation?.condition.skyProvenance.map { [$0] } ?? [] : []
            let readings = day.hourly.map(ForecastDetailReading.forecast)
                + (day.observation.map { [.observed($0)] } ?? [])
            return dailySources + skySource + metrics.flatMap { metric in
                readings.filter { valueText(for: metric, in: $0) != nil }.flatMap { $0.sources(for: metric) }
            }
        }
    }

    private func timestamp(_ date: Date) -> String {
        "\(KMACalendar.isoDateStringKST(for: date)) \(WeatherPresentationFormatter.clockHMStringKST(for: date)) KST"
    }

    private func emptyMessage(_ metric: ForecastDetailMetric, day: ForecastDetailDay) -> String {
        if day.hourly.isEmpty && day.daily != nil && day.observation == nil {
            if metric == .apparent {
                return "중기예보 구간에는 시간별 기온·풍속·습도가 제공되지 않아 체감온도를 표시하지 않습니다."
            }
            return "이 날짜에는 일별 예보만 제공됩니다."
        }
        return metric == .apparent ? "이 날짜의 체감온도 자료가 없습니다." : "시간별 수치 자료가 없습니다."
    }

    private func formatted(_ value: Double, metric: ForecastDetailMetric) -> String {
        if metric.isTemperature { return "\(Int(value.rounded()))°" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + metric.unit(in: preferences)
    }

    private func timeLabel(for reading: ForecastDetailReading, metric: ForecastDetailMetric) -> String {
        let time = WeatherPresentationFormatter.clockHMStringKST(for: reading.date)
        let pastForecast = !reading.isObserved && reading.date < request.data.referenceDate ? " · 지난 시각" : ""
        return "\(time) \(reading.sourceLabel(for: metric))\(pastForecast)"
    }

    private func weekday(_ date: Date) -> String {
        ["일", "월", "화", "수", "목", "금", "토"][KMACalendar.gregorianKST.component(.weekday, from: date) - 1]
    }

    private func fullDate(_ date: Date) -> String {
        let parts = KMACalendar.components(for: date)
        return "\(parts.year ?? 0)년 \(parts.month ?? 0)월 \(parts.day ?? 0)일 \(weekday(date))요일"
    }
}

#if DEBUG
#Preview("바람 상세 · 서울") {
    ForecastDetailPreview()
}

private struct ForecastDetailPreview: View {
    @State private var model = WeatherPreviewFixtures.makeDashboardViewModel()
    @State private var request: ForecastDetailRequest?

    var body: some View {
        Color(uiColor: .systemBackground)
            .sheet(item: $request) { ForecastDetailView(request: $0) }
            .task {
                let location = DomesticLocationCatalog.defaultLocation
                await model.performInitialLoadIfNeeded()
                guard let result = model.weatherResult(for: location) else { return }
                let data = ForecastDetailData(result: result)
                request = ForecastDetailRequest(locationName: location.displayName, initialDay: data.today,
                                                data: data, initialTopic: .wind)
            }
    }
}
#endif
