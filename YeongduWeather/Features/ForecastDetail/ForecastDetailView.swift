import Charts
import SwiftUI

struct ForecastDetailView: View {
    let request: ForecastDetailRequest
    let repository: WeatherRepository?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.weatherPreferences) private var preferences
    @State private var selectedDay: Date
    @State private var chartSelection: ForecastDetailChartSelection
    @State private var category: ForecastDetailTopic
    @State private var temperatureMetric: ForecastDetailMetric
    @State private var warnings = KMAWarningsState()
    @State private var hasOpenedWarnings: Bool
    @State private var history: WeatherDayHistory?
    @State private var historyRevision = 0
    @State private var hasOpenedToday = false
    @State private var isLoadingHistory = false

    private struct PageInput: Equatable {
        let requestID: UUID
        let category: ForecastDetailTopic
        let temperature: ForecastDetailMetric
        let reduceMotion: Bool
        let day: Date
        let preferences: WeatherPreferences
        let historyRevision: Int
    }

    init(request: ForecastDetailRequest, repository: WeatherRepository? = nil) {
        self.request = request
        self.repository = repository
        _selectedDay = State(initialValue: request.initialDay)
        _chartSelection = State(initialValue: ForecastDetailChartSelection(time: request.initialTime))
        _category = State(initialValue: request.initialTopic)
        _temperatureMetric = State(initialValue: request.initialTopic == .apparent ? .apparent : .temperature)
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
                            $0 == category || request.data.supports($0, preferences: preferences, history: history)
                        }) { option in
                            Button {
                                if category != option {
                                    category = option
                                    chartSelection.clear()
                                    if option == .temperature { temperatureMetric = .temperature }
                                    if option == .apparent { temperatureMetric = .apparent }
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
        // The sheet owns this snapshot. Leaving today's page must not restart its history flight.
        .task(id: hasOpenedToday) {
            guard hasOpenedToday, let repository, !request.data.isMock else { return }
            let day = request.data.today
            let grid = request.data.grid
            let cached = await repository.cachedDetailHistory(grid: grid, day: day)
            guard !Task.isCancelled else { return }
            applyHistory(cached)
            isLoadingHistory = true
            let refreshed = await repository.refreshDetailHistory(grid: grid, day: day)
            guard !Task.isCancelled else { return }
            applyHistory(refreshed)
            isLoadingHistory = false
        }
        .environment(\.calendar, KMACalendar.gregorianKST)
        .environment(\.timeZone, KMACalendar.kstTimeZone)
    }

    private func applyHistory(_ value: WeatherDayHistory) {
        // Retry metadata alone doesn't affect the chart.
        guard value.observations != (history?.observations ?? [:]) || value.forecasts != (history?.forecasts ?? []) else { return }
        history = value
        historyRevision += 1
    }

    @ViewBuilder
    private var sheetContent: some View {
        if category == .warnings && !request.data.isMock {
            KMAWarningsContent(state: warnings)
        } else {
            if category.hasDates {
                let dates = request.data.dateOptions.filter { request.data.day(at: $0, history: history).hasData }
                ForecastDayPager(day: $selectedDay, dates: dates, selection: chartSelection) { highlighted, select in
                    datePicker(dates: dates, selectedDay: highlighted, select: select)
                        .onChange(of: highlighted == request.data.today && category.primaryMetric != nil,
                                  initial: true) { _, today in
                            if today && !hasOpenedToday { hasOpenedToday = true }
                        }
                } page: { date in
                    let input = PageInput(requestID: request.id, category: category, temperature: temperatureMetric,
                                          reduceMotion: reduceMotion, day: date, preferences: preferences,
                                          historyRevision: date == request.data.today || temperatureMetric == .apparent
                                              ? historyRevision : 0)
                    ForecastPageContent(input: input) {
                        detailContent(for: request.data.day(at: date, history: history), selection: chartSelection)
                    }
                    .equatable()
                }
            } else {
                ScrollView {
                    detailContent(for: request.data.day(at: selectedDay, history: history), selection: chartSelection)
                }
            }
        }
    }

    private func detailContent(for day: ForecastDetailDay, selection: ForecastDetailChartSelection) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let primary = category.primaryMetric {
                if primary.isTemperature || (day.availability(for: primary, preferences: preferences) == .hourly
                    && !day.samples(for: primary, preferences: preferences).isEmpty) {
                    locationAndDate(for: day)
                        .padding(.horizontal, 14)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        locationAndDate(for: day)
                        summaryContent(for: day, metric: primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                }
                if day.hasData {
                    // Prepare the chart once per metric, even if ForEach queries a row twice.
                    let sections = category.metrics.filter {
                        category != .conditions || ![.snow, .wave].contains($0)
                            || day.availability(for: $0, preferences: preferences) != .unavailable
                    }.map { metric in
                        (metric: metric, content: metricSection(metric, on: day, selection: selection))
                    }
                    ForEach(sections, id: \.metric) { $0.content }
                } else {
                    ContentUnavailableView("날씨 데이터 없음", systemImage: "calendar.badge.exclamationmark",
                                           description: Text("이 날짜에 저장된 관측이나 예보가 없습니다."))
                }
            } else {
                nonChartContent(for: day)
            }
            information(for: day)
            if day.start == request.data.today, category.primaryMetric != nil {
                ForecastHistoryStatus(loading: $isLoadingHistory)
            }
        }
        .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
        .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 28)
    }

    private func datePicker(dates: [Date], selectedDay: Date, select: @escaping (Date) -> Void) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(request.data.dateOptions, id: \.self) { date in
                        let selected = selectedDay == date
                        let today = request.data.today == date
                        let available = dates.contains(date)
                        Button {
                            select(date)
                        } label: {
                            VStack(spacing: 4) {
                                Text(WeatherPresentationFormatter.koreanWeekdayKST(for: date)).font(.caption.weight(.medium))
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
                            .foregroundStyle(selected || today ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(!available)
                        .opacity(available ? 1 : 0.42)
                        .id(date)
                        .accessibilityLabel(WeatherPresentationFormatter.fullDateKST(for: date) + (today ? ", 오늘" : "") + (available ? "" : ", 데이터 없음"))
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

    private var effectivePrimaryMetric: ForecastDetailMetric? {
        category.primaryMetric.map { $0.isTemperature ? temperatureMetric : $0 }
    }

    private func locationAndDate(for day: ForecastDetailDay) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(request.locationName).font(.headline)
                Spacer(minLength: 8)
                Text(WeatherPresentationFormatter.fullDateKST(for: day.start)).font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(request.locationName).font(.headline)
                Text(WeatherPresentationFormatter.fullDateKST(for: day.start)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func summaryContent(for day: ForecastDetailDay, metric: ForecastDetailMetric) -> some View {
        let reading = request.data.representativeReading(
            for: metric, on: day, category: category, preferences: preferences
        )
        let value = reading.flatMap { metric.formattedValueText(in: $0, preferences: preferences) }
        let condition = reading.map { reading in
            let aligned = day.condition(at: reading.date)
            return aligned.representativeSummary != .unknown ? aligned : reading.condition
        } ?? day.representativeCondition
        let iconTime = reading?.date ?? day.start.addingTimeInterval(43_200)

        return VStack(alignment: .leading, spacing: 8) {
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
                        let direction = day.windDirection(at: reading.date)
                        windSummary(direction?.wind ?? reading.wind)
                        if let direction, direction.isObserved != reading.isObserved {
                            Text("풍향 \(direction.sourceLabel(for: .wind))").font(.caption).foregroundStyle(.secondary)
                        }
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
            }
            if request.data.isMock || request.data.isSaved {
                Text(request.data.isMock ? "예시 데이터" : "저장된 자료")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func extremaSummary(for day: ForecastDetailDay, metric: ForecastDetailMetric) -> some View {
        if metric == .temperature, let daily = day.daily,
           daily.minTemperature != nil || daily.maxTemperature != nil {
            let low = WeatherPresentationFormatter.degreeText(daily.minTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            let high = WeatherPresentationFormatter.degreeText(daily.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            Text("일 최고 \(high) · 최저 \(low)")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if metric == .apparent, let range = day.apparentTemperatureRange {
            let low = WeatherPresentationFormatter.degreeText(range.minCelsius, unit: preferences.temperatureUnit)
            let high = WeatherPresentationFormatter.degreeText(range.maxCelsius, unit: preferences.temperatureUnit)
            let prefix = range.hasFullDayCoverage ? "일" : "제공 시각 기준"
            Text("\(prefix) 최고 \(high) · 최저 \(low)")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            let values = day.samples(for: metric, preferences: preferences).map(\.value)
            if let low = values.min(), let high = values.max() {
                Text("제공 시각 기준 최고 \(metric.formattedNumericValue(high, preferences: preferences)) · 최저 \(metric.formattedNumericValue(low, preferences: preferences))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func metricSection(_ sectionMetric: ForecastDetailMetric, on day: ForecastDetailDay, selection: ForecastDetailChartSelection) -> some View {
        let metric = sectionMetric.isTemperature ? temperatureMetric : sectionMetric
        let samples = day.samples(for: metric, preferences: preferences)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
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
                    Text("제공 시각 기준 최대 \(metric.formattedNumericValue(high, preferences: preferences))").font(.subheadline)
                }
                if metric == .humidity, let low = samples.map(\.value).min(), let high = samples.map(\.value).max() {
                    Text("제공 시각 기준 \(metric.formattedNumericValue(low, preferences: preferences))~\(metric.formattedNumericValue(high, preferences: preferences))").font(.subheadline)
                }
                if metric == .apparent || (metric == .temperature && samples.isEmpty) {
                    summaryContent(for: day, metric: metric)
                }
                if metric == .apparent {
                    if let apparentRange = day.apparentTemperatureRange {
                        apparentTemperatureRange(apparentRange)
                    } else {
                        Text(metric.emptyStateMessage(on: day))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else if !samples.isEmpty {
                    let isPrimary = metric == effectivePrimaryMetric
                    ForecastDetailChartSummary(
                        day: day, samples: samples, metric: metric, selection: selection,
                        isPrimary: isPrimary, now: request.data.referenceDate, preferences: preferences,
                        representative: request.data.representativeReading(
                            for: metric, on: day, category: category, preferences: preferences
                        )
                    )
                    ForecastDetailChart(
                        day: day,
                        samples: samples,
                        metric: metric,
                        axis: ForecastDetailAxis(metric: metric, values: samples.map(\.value)),
                        unit: metric.unit(in: preferences),
                        now: request.data.referenceDate,
                        chartSelection: selection,
                        isPrimary: isPrimary
                    )
                    if isPrimary, metric.isTemperature { extremaSummary(for: day, metric: metric) }
                } else if metric == .temperature, let daily = day.daily,
                          daily.minTemperature != nil || daily.maxTemperature != nil {
                    dailyTemperatureRange(daily)
                } else {
                    Text(metric.emptyStateMessage(on: day))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .id(metric)
            .transition(.opacity)

            if sectionMetric.isTemperature {
                Picker("온도 종류", selection: Binding(
                    get: { temperatureMetric },
                    set: { value in
                        selection.clear()
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                            temperatureMetric = value
                        }
                    }
                )) {
                    Text("실제 온도").tag(ForecastDetailMetric.temperature)
                    Text("체감 온도").tag(ForecastDetailMetric.apparent)
                }
                .pickerStyle(.segmented)

                if day.hourly.isEmpty, let daily = day.daily {
                    halfDaySummary(daily)
                }
            }

            if [.precipitation, .snow, .wind].contains(metric) {
                supplementalValues(metric, day: day)
            }
            if category == .conditions || sectionMetric.isTemperature {
                Text(metric.explanation).font(.caption).foregroundStyle(.secondary).contentTransition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func dailyTemperatureRange(_ daily: DailyForecast) -> some View {
        temperatureRangeSection(
            title: "일별 기온 예보",
            lowCelsius: daily.minTemperature?.valueCelsius,
            highCelsius: daily.maxTemperature?.valueCelsius,
            overallSpan: request.data.temperatureSpan,
            footnote: "이 날짜에는 시간별 기온 예보가 제공되지 않습니다."
        )
    }

    private func apparentTemperatureRange(_ range: ApparentTemperatureRangeSummary) -> some View {
        temperatureRangeSection(
            title: range.sectionTitle,
            lowCelsius: range.minCelsius,
            highCelsius: range.maxCelsius,
            overallSpan: request.data.apparentTemperatureSpan(history: history),
            footnote: range.footnote
        )
    }

    private func temperatureRangeSection(
        title: String,
        lowCelsius: Double?,
        highCelsius: Double?,
        overallSpan: (min: Double, max: Double)?,
        footnote: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text("최저 \(WeatherPresentationFormatter.degreeText(lowCelsius, unit: preferences.temperatureUnit))")
                    if lowCelsius != nil, highCelsius != nil {
                        TemperatureRangeBarView(dayMin: lowCelsius, dayMax: highCelsius, overallSpan: overallSpan)
                            .frame(minWidth: 44, maxHeight: 6)
                            .accessibilityHidden(true)
                    }
                    Text("최고 \(WeatherPresentationFormatter.degreeText(highCelsius, unit: preferences.temperatureUnit))")
                }
                VStack(alignment: .leading) {
                    Text("최저 \(WeatherPresentationFormatter.degreeText(lowCelsius, unit: preferences.temperatureUnit))")
                    Text("최고 \(WeatherPresentationFormatter.degreeText(highCelsius, unit: preferences.temperatureUnit))")
                }
            }
            .font(.callout.monospacedDigit())
            Text(footnote)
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
        let rows = day.times.compactMap { time -> (Date, String)? in
            let observed = day.observations[time].map(ForecastDetailReading.observed)
            let forecast = day.forecastReading(at: time, for: metric) {
                metric.formattedValueText(in: $0, preferences: preferences) != nil
            }
            switch metric {
            case .precipitation:
                guard let reading = (observed?.precipitation.isAvailable == true ? observed : forecast),
                      metric.numericValue(in: reading, preferences: preferences) == nil else { return nil }
                return (time, WeatherPresentationFormatter.precipitationText(reading.precipitation) + " · " + reading.sourceLabel(for: metric))
            case .snow:
                guard let forecast, metric.numericValue(in: forecast, preferences: preferences) == nil,
                      let text = metric.formattedValueText(in: forecast, preferences: preferences) else { return nil }
                return (time, text)
            case .wind:
                let speed = observed.flatMap { $0.wind.speed != .unavailable ? $0 : nil }
                    ?? day.forecastReading(at: time, for: .wind) { $0.wind.speed != .unavailable }
                let direction = day.windDirection(at: time)
                let labels = [direction.map { WeatherPresentationFormatter.windDirectionSummary($0.wind) + " (\($0.sourceLabel(for: metric)))" },
                              speed.map { WeatherPresentationFormatter.windSpeedText($0.wind.speed, unit: preferences.windSpeedUnit) + " (\($0.sourceLabel(for: metric)))" }]
                    .compactMap { $0 }
                return labels.isEmpty ? nil : (time, labels.joined(separator: " · "))
            default:
                return nil
            }
        }
        if !rows.isEmpty {
            DisclosureGroup(metric == .wind ? "시간별 풍향·풍속" : "시간별 범위·정성 자료") {
                ForEach(rows, id: \.0) { row in
                    LabeledContent(WeatherPresentationFormatter.clockHMStringKST(for: row.0), value: row.1)
                        .font(.subheadline)
                }
            }
            .font(.subheadline)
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
            Text(WeatherPresentationFormatter.fullDateKST(for: day.start)).font(.headline)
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
            Text("발표 \(WeatherPresentationFormatter.timestampKST(for: outlook.provenance.issuedAt))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(outlook.summaryText).font(.body)
        } else {
            ContentUnavailableView("자료 미제공", systemImage: category.icon,
                                   description: Text(category.explanation))
        }
    }

    private func information(for day: ForecastDetailDay) -> some View {
        let sources = request.data.collectedProvenances(
            for: day,
            category: category,
            temperatureMetric: temperatureMetric,
            preferences: preferences
        )
        return VStack(alignment: .leading, spacing: 8) {
            if category != .temperature && category != .apparent && (category.primaryMetric != nil || category == .lightning || category == .outlook) {
                Text(category.explanation).font(.subheadline)
            }
            if category.primaryMetric == nil {
                LabeledContent("지역", value: request.locationName)
            }
            if !sources.isEmpty {
                let names = Set(sources.map(\.product.detailTitle)).sorted().joined(separator: " · ")
                LabeledContent("출처", value: request.data.isMock ? "예시 · \(names)" : "기상청 · \(names)")
                if let latest = sources.map(\.fetchedAt).max() {
                    LabeledContent("자료 수신", value: WeatherPresentationFormatter.timestampKST(for: latest))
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
                LabeledContent("날씨 스냅샷 생성", value: WeatherPresentationFormatter.timestampKST(for: request.data.updatedAt))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func timeLabel(for reading: ForecastDetailReading, metric: ForecastDetailMetric) -> String {
        let time = WeatherPresentationFormatter.clockHMStringKST(for: reading.date)
        let pastForecast = !reading.isObserved && reading.date < request.data.referenceDate ? " · 지난 시각" : ""
        return "\(time) \(reading.sourceLabel(for: metric))\(pastForecast)"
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


private struct ForecastDetailChartSummary: View {
    let day: ForecastDetailDay
    let samples: [ForecastDetailSample]
    let metric: ForecastDetailMetric
    let selection: ForecastDetailChartSelection
    let isPrimary: Bool
    let now: Date
    let preferences: WeatherPreferences
    let representative: ForecastDetailReading?

    var body: some View {
        let selected = selection.value(for: metric, samples: samples, isPrimary: isPrimary)
        let reading = selected?.nearest.reading ?? representative
        let time = selected?.point.id ?? reading?.date
        let iconTime = reading?.date ?? day.start
        let aligned = day.condition(at: iconTime)
        let condition = aligned.representativeSummary == .unknown ? reading?.condition : aligned
        let value = selected.map { formatted($0) }
            ?? reading.flatMap { metric.formattedValueText(in: $0, preferences: preferences) }
        let source = selected?.sourceLabel(for: metric) ?? reading?.sourceLabel(for: metric)
        let product = reading.map { $0.provenance(for: metric).product.detailTitle }
        let attribution: String? = if selected?.interval != nil {
            if let condition, condition.representativeSummary != .unknown {
                String(localized: "날씨 아이콘 \(WeatherPresentationFormatter.clockHMStringKST(for: iconTime)) 기준")
            } else { nil }
        } else {
            product
        }
        let subtitle = [source, attribution].compactMap { $0 }.joined(separator: " · ")

        VStack(spacing: 4) {
            // Fixed text rows scale with Dynamic Type and keep the chart still while scrubbing.
            Text("오전 12:00")
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let time {
                        Text(WeatherPresentationFormatter.clockHMStringKST(for: time)).lineLimit(1)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("0°")
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay {
                    HStack(spacing: 8) {
                        if let condition, condition.representativeSummary != .unknown {
                            WeatherConditionIconView(condition: condition,
                                isDaytime: WeatherSceneTheme.isDaytimeKST(at: iconTime), font: .title2)
                                .accessibilityLabel(WeatherPresentationFormatter.conditionText(for: condition))
                        }
                        Text(value ?? "—")
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityLabel(value.map { "\(metric.title) \($0)" } ?? String(localized: "수치 없음"))
                    }
                }
                .font(.largeTitle.weight(.medium).monospacedDigit())
                .foregroundStyle(.primary)
            Text("기상 자료\n기준 시각")
                .hidden()
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .overlay { Text(subtitle).lineLimit(2).multilineTextAlignment(.center) }
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("forecast-chart-summary-\(metric.rawValue)")
    }

    private func formatted(_ selected: ForecastDetailScrubValue) -> String {
        let value = selected.point.value.formatted(.number.precision(.fractionLength(0...1)))
        return value + (metric.isTemperature ? "°" : metric.unit(in: preferences))
    }
}

// Loading status must not change the vertical origin of the prepared charts.
private struct ForecastHistoryStatus: View {
    @Binding var loading: Bool

    var body: some View {
        if loading {
            ProgressView("오늘의 지난 시간 자료 확인 중")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ForecastPlotFrames: PreferenceKey {
    static var defaultValue: [CGRect] { [] }
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

// Keep the prepared chart values and axes when a neighbor becomes the active page.
// Selection and clock changes remain observed by their individual leaf views.
private struct ForecastPageContent<Input: Equatable & Sendable, Content: View>: View, Equatable {
    let input: Input
    @ViewBuilder let content: () -> Content

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.input == rhs.input }

    var body: some View { content() }
}

// Only this modifier observes continuous movement. Page construction depends on dates.
@Observable
private final class ForecastPageMotion {
    var x: CGFloat = 0
    @ObservationIgnored var presented: CGFloat = 0
    @ObservationIgnored var generation = 0
    // Only x should invalidate the page strip during motion. In particular, updating
    // the date picker before the animated write can discard its transaction.
    enum Phase {
        case idle
        case dragging(origin: CGFloat)
        case settling(destination: Date?)
    }
    @ObservationIgnored var phase: Phase = .idle
    @ObservationIgnored var plots: [CGRect] = []
}

private struct ForecastPageOffset: ViewModifier {
    let motion: ForecastPageMotion
    func body(content: Content) -> some View {
        content.modifier(ForecastPresentedOffset(x: motion.x, motion: motion))
    }
}

private struct ForecastPresentedOffset: ViewModifier, Animatable {
    nonisolated var x: CGFloat
    let motion: ForecastPageMotion
    nonisolated var animatableData: CGFloat {
        get { x }
        set { x = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(x: x).onChange(of: x) { _, value in motion.presented = value }
    }
}

/// Fail before recognition so the enclosing scroll view and sheet retain vertical pans.
/// The page uses a noninteractive background anchor. A plot handles only its own touches.
struct ForecastHorizontalPan: UIViewRepresentable {
    var pageContainsPlot: ((CGPoint) -> Bool)?
    let changed: (CGFloat, CGFloat) -> Void
    var ended: ((CGFloat, CGFloat) -> Void)?
    var cancelled: (() -> Void)?

    func makeUIView(context: Context) -> Anchor {
        Anchor(handler: self)
    }

    func updateUIView(_ view: Anchor, context: Context) { view.handler = self }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView, UIGestureRecognizerDelegate {
        var handler: ForecastHorizontalPan
        private var start = CGPoint.zero
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))

        init(handler: ForecastHorizontalPan) {
            self.handler = handler
            super.init(frame: .zero)
            isUserInteractionEnabled = handler.pageContainsPlot == nil
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard window != nil else { return }
            if handler.pageContainsPlot == nil {
                addGestureRecognizer(pan)
            } else {
                var ancestor = superview
                while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
                ancestor?.addGestureRecognizer(pan)
            }
        }

        func detach() { pan.view?.removeGestureRecognizer(pan) }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            start = touch.location(in: self)
            return bounds.contains(start) && handler.pageContainsPlot?(start) != true
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
            // UIKit may reset translation to zero at recognition, especially on fast flicks.
            let point = pan.location(in: self)
            return abs(point.x - start.x) > 1.6 * abs(point.y - start.y)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer && (scroll === pan.view || isDescendant(of: scroll))
        }

        @objc private func handlePan() {
            let distance = pan.location(in: self).x - start.x
            switch pan.state {
            case .began, .changed: handler.changed(distance, pan.location(in: self).x)
            case .ended: handler.ended?(distance, pan.velocity(in: self).x)
            case .cancelled, .failed: handler.cancelled?()
            default: break
            }
        }
    }
}

private struct ForecastDayPager<Header: View, Page: View>: View {
    @Binding var day: Date
    let dates: [Date]
    let selection: ForecastDetailChartSelection
    @ViewBuilder let header: (Date, @escaping (Date) -> Void) -> Header
    @ViewBuilder let page: (Date) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = ForecastPageMotion()
    @State private var jump: Date?
    @State private var width: CGFloat = 0

    private var pages: [Date] {
        guard !reduceMotion, width > 0 else { return [day] }
        return ForecastDaySwipe.pages(around: day, dates: dates, jump: jump)
    }

    var body: some View {
        VStack(spacing: 16) {
            header(day) { date in
                guard dates.contains(date) else { return }
                if case .dragging = motion.phase { return }
                if case .settling(let destination) = motion.phase, date == destination { return }
                if date == day { selection.clear() }
                if date != day, date != neighbor(date > day ? -width : width) { jump = date }
                finish(to: date == day ? nil : date, velocity: 0)
            }
            .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)

            ScrollView {
                // Keep each date in the same subtree across a commit. Only the selected
                // page contributes height and plot hit regions to the vertical scroll view.
                let window = pages
                let center = window.firstIndex(of: day) ?? 0
                ZStack(alignment: .top) {
                    ForEach(window, id: \.self) { date in
                        let active = date == day
                        page(date)
                            .coordinateSpace(name: "forecast-page")
                            .transformPreference(ForecastPlotFrames.self) { if !active { $0 = [] } }
                            .fixedSize(horizontal: false, vertical: true)
                            .visualEffect { view, geometry in
                                let frame = geometry.frame(in: .scrollView(axis: .vertical))
                                let height = geometry.bounds(of: .scrollView(axis: .vertical))?.height ?? 0
                                return view.offset(y: active ? 0 : max(0, min(-frame.minY, height - frame.maxY)))
                            }
                            .frame(height: active ? nil : 0, alignment: .top)
                            .offset(x: CGFloat((window.firstIndex(of: date) ?? center) - center) * width)
                            .allowsHitTesting(active)
                            .accessibilityHidden(!active)
                    }
                }
                .onPreferenceChange(ForecastPlotFrames.self) { motion.plots = $0 }
                .modifier(ForecastPageOffset(motion: motion))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .contentShape(Rectangle())
                .background {
                    ForecastHorizontalPan(
                        pageContainsPlot: { start in motion.plots.contains { $0.contains(start) } },
                        changed: { distance, _ in
                            var transaction = Transaction(animation: nil)
                            transaction.disablesAnimations = true
                            withTransaction(transaction) { drag(distance) }
                        },
                        ended: release,
                        cancelled: { release(0, 0) }
                    )
                }
            }
        }
    }

    private func drag(_ translation: CGFloat) {
        guard width > 0 else { return }
        let origin: CGFloat
        switch motion.phase {
        case .dragging(let start):
            origin = start
        case .idle, .settling:
            // Interrupt the old completion and continue from the visible position.
            motion.generation += 1
            var start = motion.presented
            if case .settling(let destination?) = motion.phase, dates.contains(destination) {
                // Rebase both directions on the committed page without moving the visible pair.
                start += destination > day ? width : -width
                jump = jump == nil ? nil : day
                select(destination)
            }
            origin = start
            motion.phase = .dragging(origin: start)
        }
        guard !reduceMotion else { return }
        let distance = origin + translation
        motion.x = ForecastDaySwipe.offset(distance, width: width, hasNeighbor: neighbor(distance) != nil)
    }

    private func neighbor(_ distance: CGFloat) -> Date? {
        if let jump, (jump > day) == (distance < 0) { return jump }
        return ForecastDaySwipe.target(from: day, dates: dates, translation: CGSize(width: distance, height: 0))
    }

    private func release(_ distance: CGFloat, _ velocity: CGFloat) {
        guard case .dragging = motion.phase else { return }
        // Project only the new gesture, excluding residual travel from a previous turn.
        let predicted = distance + velocity * 0.2
        let commit = ForecastDaySwipe.shouldCommit(distance: distance, predicted: predicted, width: width)
        finish(to: commit ? neighbor(distance) : nil, velocity: velocity)
    }

    private func select(_ date: Date) {
        selection.clear()
        day = date
    }

    private func finish(to destination: Date?, velocity: CGFloat) {
        motion.generation += 1
        let generation = motion.generation
        motion.phase = .settling(destination: destination)
        let end: CGFloat = destination.map { $0 > day ? -width : width } ?? 0
        let remaining = end - motion.presented
        let curve = ForecastDaySwipe.settling(remaining: remaining, velocity: velocity, width: width)
        let animation: Animation? = reduceMotion || abs(remaining) < 0.5 ? nil :
            .timingCurve(1.0 / 3, curve.controlY, 2.0 / 3, 1, duration: curve.seconds)
        withAnimation(animation, completionCriteria: .removed) {
            motion.x = reduceMotion ? 0 : end
        } completion: {
            guard generation == motion.generation else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if let destination, dates.contains(destination) { select(destination) }
                motion.phase = .idle
                motion.presented = 0
                motion.x = 0
                jump = nil
            }
        }
    }
}
