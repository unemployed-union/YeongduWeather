import AppIntents
import SwiftUI
import WidgetKit

/// 패밀리별 레이아웃을 분기하고 딥 링크·배경을 연결하는 루트 위젯 뷰
struct YeongduWeatherWidgetEntryView: View {
    let entry: WeatherWidgetEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallWeatherWidgetView(entry: entry)
            case .systemMedium:
                MediumWeatherWidgetView(entry: entry)
            case .systemLarge, .systemExtraLarge:
                LargeWeatherWidgetView(entry: entry)
            case .accessoryInline:
                InlineAccessoryWeatherView(entry: entry)
            case .accessoryCircular:
                CircularAccessoryWeatherView(entry: entry)
            case .accessoryRectangular:
                RectangularAccessoryWeatherView(entry: entry)
            default:
                SmallWeatherWidgetView(entry: entry)
            }
        }
        .widgetURL(entry.deepLinkURL)
        .containerBackground(for: .widget) {
            switch family {
            case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge:
                WidgetAtmosphericBackground(entry: entry)
            case .accessoryInline, .accessoryCircular, .accessoryRectangular:
                Color.clear
            default:
                WidgetAtmosphericBackground(entry: entry)
            }
        }
    }
}

struct YeongduWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WeatherWidgetConstants.widgetKind,
            intent: SelectWeatherLocationIntent.self,
            provider: WeatherWidgetTimelineProvider()
        ) { entry in
            YeongduWeatherWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("날씨")
        .description("현재 위치 또는 지정한 국내 지역의 기상청 실황과 시간별·일별 예보를 확인합니다.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryInline,
            .accessoryCircular,
            .accessoryRectangular,
        ])
    }
}

struct YeongduLockScreenWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WeatherWidgetConstants.lockScreenWidgetKind,
                               intent: ConfigureLockScreenWeatherIntent.self,
                               provider: LockScreenWeatherTimelineProvider()) { entry in
            ConfiguredLockScreenWeatherView(entry: entry)
        }
        .configurationDisplayName("잠금 화면 날씨")
        .description("지역별 현재 날씨, 기온, 강수확률, 바람, 습도와 예보 중 위젯에 표시할 정보를 선택합니다.")
        .supportedFamilies([.accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct YeongduWeatherWidgetBundle: WidgetBundle {
    var body: some Widget {
        YeongduWeatherWidget()
        YeongduLockScreenWeatherWidget()
    }
}

// MARK: - 6종 위젯 패밀리 모두에 대한 SwiftUI Preview

private enum WidgetPreviewSamples {
    static let dayDate = KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 13, minute: 30)!
    static let rainyNightDate = KMACalendar.makeDateKST(year: 2026, month: 11, day: 27, hour: 21, minute: 0)!

    static var clearDayEntry: WeatherWidgetEntry {
        WeatherWidgetEntry.placeholder(at: dayDate)
    }

    static var rainyEntry: WeatherWidgetEntry {
        let base = WeatherWidgetEntry.placeholder(at: rainyNightDate)
        guard let sample = base.projectedWeather else { return base }
        let rainCond = WeatherCondition(sky: .overcast, precipitation: .rain)
        let rainyProjected = ProjectedWidgetWeather(
            temperatureCelsius: 6.0,
            isForecastDerivedTemperature: false,
            condition: rainCond,
            highTemperatureCelsius: 9.0,
            lowTemperatureCelsius: 3.0,
            precipitationHeadline: nil,
            hourlySlots: sample.hourlySlots,
            dailyForecasts: sample.dailyForecasts,
            isStaleOrSavedData: true,
            isMockData: true,
            dataTimestamp: rainyNightDate
        )
        return WeatherWidgetEntry(
            date: rainyNightDate,
            locationTitle: "부산 해운대구",
            isCurrentLocation: true,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.currentLocation.url,
            contentState: .loaded(rainyProjected)
        )
    }

    static var freezingSleetEntry: WeatherWidgetEntry {
        let base = WeatherWidgetEntry.placeholder(at: dayDate)
        guard let sample = base.projectedWeather else { return base }
        let sleetCondition = WeatherCondition(sky: .overcast, precipitation: .rainSnow)
        let projected = ProjectedWidgetWeather(
            temperatureCelsius: -12.0,
            isForecastDerivedTemperature: false,
            condition: sleetCondition,
            highTemperatureCelsius: -10.0,
            lowTemperatureCelsius: -18.0,
            precipitationHeadline: nil,
            hourlySlots: sample.hourlySlots,
            dailyForecasts: sample.dailyForecasts,
            isStaleOrSavedData: false,
            isMockData: true,
            dataTimestamp: dayDate
        )
        return WeatherWidgetEntry(
            date: dayDate,
            locationTitle: "강원 대관령",
            isCurrentLocation: false,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.location("kr.gangwon.gangneung").url,
            contentState: .loaded(projected)
        )
    }

    static var longConditionPartialEntry: WeatherWidgetEntry {
        let base = WeatherWidgetEntry.placeholder(at: dayDate)
        guard let sample = base.projectedWeather else { return base }
        let stormCondition = WeatherCondition(
            sky: .partlyCloudy,
            precipitation: .rain,
            lightning: .strikes(kiloamperesPerSquareKm: 1.5)
        )
        let projected = ProjectedWidgetWeather(
            temperatureCelsius: 14.0,
            isForecastDerivedTemperature: false,
            condition: stormCondition,
            highTemperatureCelsius: 17.0,
            lowTemperatureCelsius: nil,
            precipitationHeadline: "강수 8.5mm",
            hourlySlots: sample.hourlySlots,
            dailyForecasts: sample.dailyForecasts,
            isStaleOrSavedData: true,
            isMockData: true,
            dataTimestamp: dayDate
        )
        return WeatherWidgetEntry(
            date: dayDate,
            locationTitle: "제주 서귀포시",
            isCurrentLocation: true,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.currentLocation.url,
            contentState: .loaded(projected)
        )
    }

    static var expiredWeatherEntry: WeatherWidgetEntry {
        let expiredProjected = ProjectedWidgetWeather(
            temperatureCelsius: nil,
            isForecastDerivedTemperature: false,
            condition: nil,
            highTemperatureCelsius: 12.0,
            lowTemperatureCelsius: 4.0,
            precipitationHeadline: nil,
            hourlySlots: [],
            dailyForecasts: [],
            isStaleOrSavedData: true,
            isMockData: true,
            dataTimestamp: nil
        )
        return WeatherWidgetEntry(
            date: dayDate,
            locationTitle: "서울특별시",
            isCurrentLocation: false,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.location("kr.seoul").url,
            contentState: .loaded(expiredProjected)
        )
    }

    static var unavailableEntry: WeatherWidgetEntry {
        WeatherWidgetEntry(
            date: dayDate,
            locationTitle: "서울특별시",
            isCurrentLocation: false,
            isReducedAccuracy: false,
            deepLinkURL: WeatherDeepLink.location("kr.seoul").url,
            contentState: .unavailable(message: "탭하여 다시 시도")
        )
    }
}

#Preview("홈 Small", as: .systemSmall) {
    YeongduWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry
    WidgetPreviewSamples.rainyEntry
}

#Preview("홈 Medium", as: .systemMedium) {
    YeongduWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry
    WidgetPreviewSamples.rainyEntry
}

#Preview("홈 Large", as: .systemLarge) {
    YeongduWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry
    WidgetPreviewSamples.rainyEntry
}

#Preview("잠금 화면 Inline", as: .accessoryInline) {
    YeongduWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry
    WidgetPreviewSamples.rainyEntry
}

#Preview("잠금 화면 Circular", as: .accessoryCircular) {
    YeongduWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry
    WidgetPreviewSamples.rainyEntry
}

#Preview("잠금 화면 Rectangular", as: .accessoryRectangular) {
    YeongduWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry
    WidgetPreviewSamples.rainyEntry
    WidgetPreviewSamples.freezingSleetEntry
    WidgetPreviewSamples.longConditionPartialEntry
    WidgetPreviewSamples.expiredWeatherEntry
    WidgetPreviewSamples.unavailableEntry
}

#Preview("잠금 화면 선택형 · Inline", as: .accessoryInline) {
    YeongduLockScreenWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.conditions, windSpeedUnit: .metersPerSecond)
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.probability, windSpeedUnit: .metersPerSecond)
}

#Preview("잠금 화면 선택형 · Circular", as: .accessoryCircular) {
    YeongduLockScreenWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.temperature, windSpeedUnit: .metersPerSecond)
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.humidity, windSpeedUnit: .metersPerSecond)
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.wind, windSpeedUnit: .kilometersPerHour)
}

#Preview("잠금 화면 선택형 · Rectangular", as: .accessoryRectangular) {
    YeongduLockScreenWeatherWidget()
} timeline: {
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.conditions, windSpeedUnit: .metersPerSecond)
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.hourly, windSpeedUnit: .metersPerSecond)
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.daily, windSpeedUnit: .metersPerSecond)
    WidgetPreviewSamples.clearDayEntry.forLockScreen(.probability, windSpeedUnit: .metersPerSecond)
}
