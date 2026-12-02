import Foundation

/// 앱과 위젯이 공통 참조하는 위젯 식별자 및 딥 링크 상수
public enum WeatherWidgetConstants {
    public static let widgetKind = "YeongduWeather"
    public static let lockScreenWidgetKind = "YeongduWeather.LockScreen"
    public static let urlScheme = "yeongduweather"
    public static let urlHost = "weather"
}

/// 위젯 탭 시 앱의 해당 지역 화면으로 이동하기 위한 딥 링크 계약 (`ARCHITECTURE.md` 준수)
public enum WeatherDeepLink: Equatable, Hashable, Sendable {
    case currentLocation
    case location(LocationID)

    public var url: URL {
        var components = URLComponents()
        components.scheme = WeatherWidgetConstants.urlScheme
        components.host = WeatherWidgetConstants.urlHost

        switch self {
        case .currentLocation:
            components.queryItems = [
                URLQueryItem(name: "target", value: "current"),
            ]
        case .location(let id):
            components.queryItems = [
                URLQueryItem(name: "target", value: "location"),
                URLQueryItem(name: "id", value: id.rawValue),
            ]
        }

        return components.url ?? URL(string: "\(WeatherWidgetConstants.urlScheme)://\(WeatherWidgetConstants.urlHost)")!
    }

    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == WeatherWidgetConstants.urlScheme,
              components.host?.lowercased() == WeatherWidgetConstants.urlHost else {
            return nil
        }

        let items = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )

        switch items["target"] {
        case "current":
            self = .currentLocation
        case "location":
            guard let rawID = items["id"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawID.isEmpty,
                  rawID.count <= 128 else {
                return nil
            }
            self = .location(LocationID(rawValue: rawID))
        default:
            return nil
        }
    }

    /// 잠금 화면 위젯 등에서 요청한 상세 지표 쿼리(`metric=...`)를 해석한다.
    public static func requestedMetric(from url: URL) -> LockScreenWeatherMetric? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == WeatherWidgetConstants.urlScheme,
              components.host?.lowercased() == WeatherWidgetConstants.urlHost,
              let rawMetric = components.queryItems?.first(where: { $0.name == "metric" })?.value else {
            return nil
        }
        return LockScreenWeatherMetric(rawValue: rawMetric)
    }
}
