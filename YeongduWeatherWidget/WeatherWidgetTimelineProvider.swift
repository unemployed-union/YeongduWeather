import WidgetKit

/// WidgetKit `AppIntentTimelineProvider` 구현체.
/// 내부 조립 로직은 `WeatherWidgetTimelineAssembler`에 위임하여 단위 테스트 가능성과 앱·위젯 일관성을 유지한다.
struct WeatherWidgetTimelineProvider: AppIntentTimelineProvider {
    typealias Entry = WeatherWidgetEntry
    typealias Intent = SelectWeatherLocationIntent

    static let sharedAssembler = WeatherWidgetTimelineAssembler.makeDefault()
    private let assembler: WeatherWidgetTimelineAssembler

    init(assembler: WeatherWidgetTimelineAssembler = WeatherWidgetTimelineProvider.sharedAssembler) {
        self.assembler = assembler
    }

    func placeholder(in context: Context) -> WeatherWidgetEntry {
        WeatherWidgetEntry.placeholder()
    }

    func snapshot(for configuration: SelectWeatherLocationIntent, in context: Context) async -> WeatherWidgetEntry {
        await assembler.buildSnapshotEntry(for: configuration, isPreview: context.isPreview)
    }

    func timeline(for configuration: SelectWeatherLocationIntent, in context: Context) async -> Timeline<WeatherWidgetEntry> {
        let plan = await assembler.buildTimelinePlan(for: configuration)
        return Timeline(
            entries: plan.entries,
            policy: .after(plan.suggestedNextReloadAt)
        )
    }
}

struct LockScreenWeatherTimelineProvider: AppIntentTimelineProvider {
    private let assembler = WeatherWidgetTimelineProvider.sharedAssembler

    func placeholder(in context: Context) -> WeatherWidgetEntry {
        WeatherWidgetEntry.placeholder().forLockScreen(.conditions, windSpeedUnit: .metersPerSecond)
    }

    func snapshot(for configuration: ConfigureLockScreenWeatherIntent, in context: Context) async -> WeatherWidgetEntry {
        let entry = await assembler.buildSnapshotEntry(
            for: SelectWeatherLocationIntent(location: configuration.location), isPreview: context.isPreview
        )
        return entry.forLockScreen(configuration.metric, windSpeedUnit: assembler.preferencesStore.load().windSpeedUnit)
    }

    func timeline(for configuration: ConfigureLockScreenWeatherIntent, in context: Context) async -> Timeline<WeatherWidgetEntry> {
        let plan = await assembler.buildTimelinePlan(for: SelectWeatherLocationIntent(location: configuration.location))
        let unit = assembler.preferencesStore.load().windSpeedUnit
        return Timeline(entries: plan.entries.map { $0.forLockScreen(configuration.metric, windSpeedUnit: unit) },
                        policy: .after(plan.suggestedNextReloadAt))
    }
}
