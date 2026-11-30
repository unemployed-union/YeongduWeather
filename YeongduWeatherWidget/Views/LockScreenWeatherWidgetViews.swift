import SwiftUI
import WidgetKit

// MARK: - 잠금 화면 Inline 위젯 (`accessoryInline`)

struct InlineAccessoryWeatherView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            let symbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST)
            let temp = WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: entry.temperatureUnit)
            let detail = weather.precipitationHeadline
                ?? WeatherPresentationFormatter.conditionText(for: weather.condition)
            let location = weather.isMockData ? "\(shortLocationName) 예시" : shortLocationName

            ViewThatFits {
                Label("\(location) \(temp) · \(detail)", systemImage: symbol.systemName)
                Label("\(location) \(temp)", systemImage: symbol.systemName)
            }

        case .needsLocationAuthorization:
            Label("날씨 · 위치 확인 필요", systemImage: "location.slash")

        case .needsAPIKey:
            Label("날씨 · API 키 설정", systemImage: "key")

        case .unavailable:
            Label("\(shortLocationName) · 데이터 없음", systemImage: "cloud")
        }
    }

    private var shortLocationName: String {
        let cleaned = entry.locationTitle
            .replacingOccurrences(of: "특별시", with: "")
            .replacingOccurrences(of: "광역시", with: "")
            .replacingOccurrences(of: "특별자치시", with: "")
            .replacingOccurrences(of: "특별자치도", with: "")
        let parts = cleaned.split(separator: " ")
        return parts.last.map(String.init) ?? cleaned
    }
}

// MARK: - 잠금 화면 Circular 위젯 (`accessoryCircular`)

struct CircularAccessoryWeatherView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            let symbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST)
            if let current = weather.temperatureCelsius,
               let low = weather.lowTemperatureCelsius,
               let high = weather.highTemperatureCelsius,
               high > low {
                let clamped = min(max(current, low), high)

                Gauge(value: clamped, in: low...high) {
                    Image(systemName: symbol.systemName)
                } currentValueLabel: {
                    Text(WeatherPresentationFormatter.degreeText(current, unit: entry.temperatureUnit))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.7)
                        .widgetAccentable()
                } minimumValueLabel: {
                    Text("\(Int(entry.temperatureUnit.convert(fromCelsius: low).rounded()))")
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                } maximumValueLabel: {
                    Text("\(Int(entry.temperatureUnit.convert(fromCelsius: high).rounded()))")
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                }
                .gaugeStyle(.accessoryCircular)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary(for: weather))
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 2) {
                        Image(systemName: symbol.systemName)
                            .font(.callout)
                            .widgetAccentable()
                        Text(WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: entry.temperatureUnit))
                            .font(.headline)
                            .monospacedDigit()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary(for: weather))
            }

        case .needsLocationAuthorization:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "location.slash")
                        .font(.callout)
                        .widgetAccentable()
                    Text("위치")
                        .font(.caption2.weight(.semibold))
                }
            }

        case .needsAPIKey:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "key")
                    Text("키 설정").font(.caption2)
                }
            }
            .accessibilityLabel("앱에서 기상청 API 키 등록")

        case .unavailable:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "cloud")
                        .font(.callout)
                    Text("--")
                        .font(.headline)
                }
            }
        }
    }

    private func summary(for weather: ProjectedWidgetWeather) -> String {
        let condition = WeatherPresentationFormatter.conditionText(for: weather.condition)
        let current = WeatherPresentationFormatter.accessibilityDegreeText(weather.temperatureCelsius, unit: entry.temperatureUnit)
        let high = WeatherPresentationFormatter.accessibilityDegreeText(weather.highTemperatureCelsius, unit: entry.temperatureUnit)
        let low = WeatherPresentationFormatter.accessibilityDegreeText(weather.lowTemperatureCelsius, unit: entry.temperatureUnit)
        let status = weather.isMockData ? ", 예시 데이터" : ""
        return "\(entry.locationTitle), \(condition), 현재 \(current), 최고 \(high), 최저 \(low)\(status)"
    }
}

// MARK: - 잠금 화면 Rectangular 위젯 (`accessoryRectangular`)

struct RectangularAccessoryWeatherView: View {
    let entry: WeatherWidgetEntry

    var body: some View {
        switch entry.contentState {
        case .loaded(let weather):
            let symbol = WeatherPresentationFormatter.symbol(for: weather.condition, isDaytime: entry.isDaytimeKST)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if entry.isCurrentLocation {
                        Image(systemName: "location.fill")
                            .font(.system(size: 10, weight: .bold))
                            .widgetAccentable()
                    }
                    Text(shortLocationTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Text(WeatherPresentationFormatter.degreeText(weather.temperatureCelsius, unit: entry.temperatureUnit))
                        .font(.title2.weight(.medium))
                        .monospacedDigit()
                        .widgetAccentable()
                }

                HStack(spacing: 4) {
                    Image(systemName: symbol.systemName)
                        .font(.caption)
                        .widgetAccentable()
                    Text(weather.precipitationHeadline ?? WeatherPresentationFormatter.conditionText(for: weather.condition))
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }

                Text("최고:\(WeatherPresentationFormatter.degreeText(weather.highTemperatureCelsius, unit: entry.temperatureUnit))  최저:\(WeatherPresentationFormatter.degreeText(weather.lowTemperatureCelsius, unit: entry.temperatureUnit))\(weather.isStaleOrSavedData ? " · 저장됨" : "")")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityHint(weather.isMockData ? "예시 데이터" : "")

        case .needsLocationAuthorization:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "location.slash.fill")
                        .widgetAccentable()
                    Text("나의 위치")
                        .font(.headline)
                }
                Text("탭하여 앱에서 위치 권한을")
                    .font(.caption)
                Text("허용하거나 지역을 선택하세요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .needsAPIKey:
            Label("앱에서 기상청 API 키를 등록해 주세요.", systemImage: "key")
                .font(.caption)

        case .unavailable(let message):
            VStack(alignment: .leading, spacing: 2) {
                Text(shortLocationTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var shortLocationTitle: String {
        entry.locationTitle
            .replacingOccurrences(of: "특별시", with: "")
            .replacingOccurrences(of: "광역시", with: "")
            .replacingOccurrences(of: "특별자치시", with: "")
            .replacingOccurrences(of: "특별자치도", with: "")
    }
}
