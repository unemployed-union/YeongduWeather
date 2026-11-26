import SwiftUI
import WidgetKit

@main
struct YeongduWeatherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "YeongduWeather", provider: PlaceholderProvider()) { _ in
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "cloud.sun")
                    .font(.title2)
                    .accessibilityHidden(true)
                Text("날씨 데이터 연결 준비 중")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("YeongduWeather")
        .description("선택한 지역의 날씨를 확인합니다.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PlaceholderEntry: TimelineEntry {
    let date: Date
}

private struct PlaceholderProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlaceholderEntry {
        PlaceholderEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlaceholderEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlaceholderEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}
