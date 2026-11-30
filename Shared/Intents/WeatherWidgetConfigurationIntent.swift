import AppIntents
import Foundation
import WidgetKit

/// 위젯 설정(Edit Widget)에서 선택 가능한 위치 엔티티 ('나의 위치' 또는 국내 지정 지역)
public struct WidgetLocationOptionEntity: AppEntity, Hashable, Sendable {
    public static let currentLocationID = "current"

    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "날씨 위치")
    public static let defaultQuery = WidgetLocationEntityQuery()

    public let id: String
    public let title: String
    public let subtitle: String

    public init(id: String, title: String, subtitle: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
    }

    public init(weatherLocation: WeatherLocation, isFavorite: Bool = false) {
        self.id = weatherLocation.id.rawValue
        self.title = weatherLocation.displayName
        let regionText = weatherLocation.midTermRegion?.landRegionName
            ?? "격자 (\(weatherLocation.grid.nx), \(weatherLocation.grid.ny))"
        self.subtitle = isFavorite ? "즐겨찾기 · \(regionText)" : regionText
    }

    public static var currentLocationOption: WidgetLocationOptionEntity {
        WidgetLocationOptionEntity(
            id: currentLocationID,
            title: "나의 위치",
            subtitle: "현재 위치한 지역의 기상청 날씨"
        )
    }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: title),
            subtitle: LocalizedStringResource(stringLiteral: subtitle),
            image: .init(systemName: id == Self.currentLocationID ? "location.fill" : "mappin.and.ellipse")
        )
    }
}

/// App Group의 저장 지역 목록 및 국내 행정구역 카탈로그를 검색·제공하는 AppEntity 쿼리
public struct WidgetLocationEntityQuery: EntityStringQuery {
    public init() {}

    public func entities(for identifiers: [WidgetLocationOptionEntity.ID]) async throws -> [WidgetLocationOptionEntity] {
        let savedState = SavedLocationsStore(accessMode: .readOnly).load()
        let favoritesByID = Dictionary(uniqueKeysWithValues: savedState.favorites.map { ($0.id.rawValue, $0) })

        return identifiers.compactMap { id in
            if id == WidgetLocationOptionEntity.currentLocationID {
                return .currentLocationOption
            }
            if let fav = favoritesByID[id] {
                return WidgetLocationOptionEntity(weatherLocation: fav, isFavorite: true)
            }
            if let catalogLoc = DomesticLocationCatalog.location(for: LocationID(rawValue: id)) {
                return WidgetLocationOptionEntity(weatherLocation: catalogLoc, isFavorite: false)
            }
            return nil
        }
    }

    public func suggestedEntities() async throws -> [WidgetLocationOptionEntity] {
        let savedState = SavedLocationsStore(accessMode: .readOnly).load()
        var results: [WidgetLocationOptionEntity] = [.currentLocationOption]
        var seenIDs: Set<String> = [WidgetLocationOptionEntity.currentLocationID]

        for favorite in savedState.favorites {
            if seenIDs.insert(favorite.id.rawValue).inserted {
                results.append(WidgetLocationOptionEntity(weatherLocation: favorite, isFavorite: true))
            }
        }

        for location in DomesticLocationCatalog.allLocations.prefix(15) {
            if seenIDs.insert(location.id.rawValue).inserted {
                results.append(WidgetLocationOptionEntity(weatherLocation: location, isFavorite: false))
            }
        }

        return results
    }

    public func entities(matching string: String) async throws -> [WidgetLocationOptionEntity] {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await suggestedEntities()
        }

        let savedState = SavedLocationsStore(accessMode: .readOnly).load()
        let favoriteIDs = Set(savedState.favorites.map(\.id))

        var results: [WidgetLocationOptionEntity] = []
        if ["나의", "현재", "위치", "나의 위치", "현재 위치"].contains(where: { $0.contains(trimmed) || trimmed.contains($0) }) {
            results.append(.currentLocationOption)
        }

        for match in DomesticLocationCatalog.search(query: trimmed).prefix(25) {
            results.append(WidgetLocationOptionEntity(
                weatherLocation: match,
                isFavorite: favoriteIDs.contains(match.id)
            ))
        }
        return results
    }

    public func defaultResult() async -> WidgetLocationOptionEntity? {
        .currentLocationOption
    }
}

/// 위젯 설정에서 해석된 최종 대상 위치 구분
public enum WidgetConfigurationTarget: Equatable, Hashable, Sendable {
    case currentLocation
    case designatedLocation(LocationID)
}

/// 구성형 날씨 위젯 Intent (`AppIntentConfiguration` 연동)
public struct SelectWeatherLocationIntent: WidgetConfigurationIntent {
    public static let title: LocalizedStringResource = "날씨 위치 선택"
    public static let description = IntentDescription("위젯에 표시할 지역(나의 위치 또는 지정 지역)을 선택합니다.")

    @Parameter(title: "위치")
    public var location: WidgetLocationOptionEntity?

    public init() {
        self.location = .currentLocationOption
    }

    public init(location: WidgetLocationOptionEntity?) {
        self.location = location
    }

    public var resolvedTarget: WidgetConfigurationTarget {
        guard let location, location.id != WidgetLocationOptionEntity.currentLocationID else {
            return .currentLocation
        }
        return .designatedLocation(LocationID(rawValue: location.id))
    }
}

/// 잠금 화면 위젯별로 저장되는 표시 항목.
public enum LockScreenWeatherMetric: String, AppEnum, Sendable {
    case conditions, temperature, apparent, probability, humidity, wind, hourly, daily

    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "기상 정보")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .conditions: "현재 날씨", .temperature: "기온 범위", .apparent: "체감온도",
        .probability: "강수확률", .humidity: "습도", .wind: "바람",
        .hourly: "시간별 예보", .daily: "일별 예보"
    ]

    public var title: String {
        switch self {
        case .conditions: String(localized: "현재 날씨")
        case .temperature: String(localized: "기온 범위")
        case .apparent: String(localized: "체감온도")
        case .probability: String(localized: "강수확률")
        case .humidity: String(localized: "습도")
        case .wind: String(localized: "바람")
        case .hourly: String(localized: "시간별 예보")
        case .daily: String(localized: "일별 예보")
        }
    }

    public var symbol: String {
        switch self {
        case .conditions: "cloud.sun"
        case .temperature, .apparent: "thermometer.medium"
        case .probability: "umbrella"
        case .humidity: "humidity"
        case .wind: "wind"
        case .hourly: "clock"
        case .daily: "calendar"
        }
    }
}

public struct ConfigureLockScreenWeatherIntent: WidgetConfigurationIntent {
    public static let title: LocalizedStringResource = "잠금 화면 날씨"
    public static let description = IntentDescription("위젯마다 지역과 표시할 기상 정보를 선택합니다.")

    @Parameter(title: "위치")
    public var location: WidgetLocationOptionEntity?

    @Parameter(title: "기상 정보", default: .conditions)
    public var metric: LockScreenWeatherMetric

    public init() {}
}
