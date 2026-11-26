import SwiftUI

@main
struct YeongduWeatherApp: App {
    var body: some Scene {
        WindowGroup {
            ContentUnavailableView(
                "YeongduWeather",
                systemImage: "cloud.sun",
                description: Text("날씨 데이터 연결 준비 중")
            )
        }
    }
}
