import Charts
import SwiftUI

struct ForecastDetailRequest: Identifiable {
    let id = UUID()
    let locationName: String
    let initialDay: Date
    let data: ForecastDetailData
}

struct ForecastDetailView: View {
    let request: ForecastDetailRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.weatherPreferences) private var preferences
    @State private var selectedDay: Date
    @State private var selectedTime: Date?
    @State private var selectedMetric: ForecastDetailMetric?
    @State private var category: Category = .conditions
    @State private var temperatureMetric: ForecastDetailMetric = .temperature

    init(request: ForecastDetailRequest) {
        self.request = request
        _selectedDay = State(initialValue: request.initialDay)
    }

    private enum Category: String, CaseIterable, Identifiable {
        case conditions, temperature, precipitation, wind, humidity, snow, wave
        var id: Self { self }

        var metrics: [ForecastDetailMetric] {
            switch self {
            case .conditions: [.temperature, .probability, .precipitation, .wind, .humidity, .snow, .wave]
            case .temperature: [.temperature]
            case .precipitation: [.probability, .precipitation]
            case .wind: [.wind]
            case .humidity: [.humidity]
            case .snow: [.snow]
            case .wave: [.wave]
            }
        }

        var title: String {
            switch self {
            case .conditions: "기상 상태"
            case .precipitation: "강수"
            default: metrics[0].title
            }
        }

        var icon: String {
            switch self {
            case .conditions: "cloud.sun"
            case .precipitation: "drop"
            default: metrics[0].icon
            }
        }
    }

    var body: some View {
        let day = request.data.day(at: selectedDay)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    datePicker
                    VStack(alignment: .leading, spacing: 16) {
                        summary(for: day)
                        if day.hasData {
                            ForEach(category.metrics.filter { $0 != .snow && $0 != .wave || hasMetric($0, on: day) }) { metric in
                                metricSection(metric, on: day)
                            }
                        } else {
                            ContentUnavailableView("날씨 데이터 없음", systemImage: "calendar.badge.exclamationmark",
                                                   description: Text("이 날짜에 저장된 관측이나 예보가 없습니다."))
                        }
                    }
                    .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
                }
                .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 28)
            }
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
                        ForEach(Category.allCases.filter { supports($0) || $0 == category }) { option in
                            Button {
                                category = option
                                selectedMetric = nil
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
        .environment(\.calendar, KMACalendar.gregorianKST)
        .environment(\.timeZone, KMACalendar.kstTimeZone)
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
        let metric = selectedMetric ?? (category.metrics[0] == .temperature ? temperatureMetric : category.metrics[0])
        let samples = day.samples(for: metric, preferences: preferences)
        let picked = selectedTime.flatMap { time in samples.first { $0.id == time } }
        let current: ForecastDetailReading? = day.start == request.data.today
            ? request.data.visibleCurrent.map(ForecastDetailReading.observed)
                ?? ForecastDetailSample.nearest(to: request.data.referenceDate, in: samples)?.reading
            : nil
        let reading = picked?.reading ?? selectedTime.flatMap { time in
            if let observation = day.observation, observation.observedAt == time { return .observed(observation) }
            return day.hourly.first { $0.validAt == time }.map(ForecastDetailReading.forecast)
        } ?? (selectedTime == nil ? current : nil)
        let value = reading.flatMap { metric.numericValue(in: $0, preferences: preferences) }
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
                        Text(formatted(value, metric: metric))
                            .font(.largeTitle.weight(.medium).monospacedDigit())
                            .accessibilityLabel("\(metric.title) \(formatted(value, metric: metric))")
                    }
                    if let condition {
                        WeatherConditionIconView(condition: condition,
                            isDaytime: WeatherSceneTheme.isDaytimeKST(at: iconTime), font: .title2)
                    }
                }
                if let reading {
                    Text("\(WeatherPresentationFormatter.conditionText(for: condition)) · \(timeLabel(for: reading))")
                        .font(.subheadline)
                    if value == nil {
                        Text("\(metric.title) 수치 없음").font(.caption).foregroundStyle(.secondary)
                    }
                    if metric == .apparent, let detail = WeatherPresentationFormatter.apparentTemperatureDetail(
                        reading.apparent, unit: preferences.temperatureUnit
                    ) {
                        Text(detail.caption).font(.caption).foregroundStyle(.secondary)
                    }
                    if metric == .wind, let direction = reading.wind.cardinalDirection {
                        Text(direction.koreanLabel + "풍").font(.subheadline)
                    }
                } else if let condition {
                    Text(WeatherPresentationFormatter.conditionText(for: condition) + " · 일별 요약")
                        .font(.subheadline)
                }
                if category == .conditions || category == .temperature {
                    extremaSummary(for: day)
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
    private func extremaSummary(for day: ForecastDetailDay) -> some View {
        if temperatureMetric == .temperature, let daily = day.daily,
           daily.minTemperature != nil || daily.maxTemperature != nil {
            let low = WeatherPresentationFormatter.degreeText(daily.minTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            let high = WeatherPresentationFormatter.degreeText(daily.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit)
            Text("일 최고 \(high) · 최저 \(low)")
                .font(.subheadline).foregroundStyle(.secondary)
        } else {
            let values = day.samples(for: temperatureMetric, preferences: preferences).map(\.value)
            if let low = values.min(), let high = values.max() {
                Text("제공 시각 기준 최고 \(formatted(high, metric: temperatureMetric)) · 최저 \(formatted(low, metric: temperatureMetric))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func metricSection(_ sectionMetric: ForecastDetailMetric, on day: ForecastDetailDay) -> some View {
        let metric = sectionMetric == .temperature ? temperatureMetric : sectionMetric
        let samples = day.samples(for: metric, preferences: preferences)
        return VStack(alignment: .leading, spacing: 12) {
            Text(metric.title).font(.headline).accessibilityAddTraits(.isHeader)
            if metric == .probability, let daily = day.daily?.maxPrecipitationProbabilityPercent {
                Text("일별 최대 강수확률 \(daily)%").font(.subheadline)
            }
            if !samples.isEmpty {
                ForecastDetailChart(
                    day: day,
                    samples: samples,
                    metric: metric,
                    unit: metric.unit(in: preferences),
                    now: request.data.referenceDate,
                    selection: selectedTime
                ) { point in
                    selectedTime = point.id
                    selectedMetric = metric
                }
                if metric.isTemperature {
                    Text("점은 제공 시각의 값입니다. 옅은 점선은 지나간 예보입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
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

                if temperatureMetric == .apparent {
                    Text("기상청 산출식 추정값이 포함될 수 있습니다. 입력이 부족하거나 산출 범위 밖인 시각은 비워 둡니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if day.hourly.isEmpty, let daily = day.daily {
                    halfDaySummary(daily)
                }
            }

            if [.precipitation, .snow, .wind].contains(metric) {
                supplementalValues(metric, day: day)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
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
                let direction = slot.wind.cardinalDirection.map { $0.koreanLabel + "풍 · " } ?? ""
                guard slot.wind.speed != .unavailable || !direction.isEmpty else { return nil }
                return (slot.validAt, direction + speed)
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
    }

    private func hasMetric(_ metric: ForecastDetailMetric, on day: ForecastDetailDay) -> Bool {
        if metric == .probability && day.daily?.maxPrecipitationProbabilityPercent != nil { return true }
        if metric == .snow && day.hourly.contains(where: { $0.hourlySnowfall.isAvailable }) { return true }
        if metric == .precipitation && (day.observation?.hourlyPrecipitation.isAvailable == true
            || day.hourly.contains(where: { $0.hourlyPrecipitation.isAvailable })) { return true }
        if metric == .wind && day.hourly.contains(where: { $0.wind.speed != .unavailable || $0.wind.directionDegrees != nil }) {
            return true
        }
        return !day.samples(for: metric, preferences: preferences).isEmpty
    }

    private func supports(_ category: Category) -> Bool {
        if category == .conditions || category == .temperature { return true }
        return request.data.dateOptions.contains { date in
            let day = request.data.day(at: date)
            return category.metrics.contains { hasMetric($0, on: day) }
        }
    }

    private func emptyMessage(_ metric: ForecastDetailMetric, day: ForecastDetailDay) -> String {
        if day.hourly.isEmpty && day.daily != nil && day.observation == nil {
            return "이 날짜에는 일별 예보만 제공됩니다."
        }
        return metric == .apparent ? "이 날짜의 체감온도 자료가 없습니다." : "시간별 수치 자료가 없습니다."
    }

    private func formatted(_ value: Double, metric: ForecastDetailMetric) -> String {
        if metric.isTemperature { return "\(Int(value.rounded()))°" }
        return value.formatted(.number.precision(.fractionLength(0...1))) + metric.unit(in: preferences)
    }

    private func timeLabel(for reading: ForecastDetailReading) -> String {
        let time = WeatherPresentationFormatter.clockHMStringKST(for: reading.date)
        if reading.isObserved { return "\(time) 관측" }
        return "\(time) 예보" + (reading.date < request.data.referenceDate ? " · 지난 시각" : "")
    }

    private func weekday(_ date: Date) -> String {
        ["일", "월", "화", "수", "목", "금", "토"][KMACalendar.gregorianKST.component(.weekday, from: date) - 1]
    }

    private func fullDate(_ date: Date) -> String {
        let parts = KMACalendar.components(for: date)
        return "\(parts.year ?? 0)년 \(parts.month ?? 0)월 \(parts.day ?? 0)일 \(weekday(date))요일"
    }
}
