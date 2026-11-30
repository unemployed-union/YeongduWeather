import Foundation

public struct CurrentLocationAdministrativeName: Codable, Equatable, Sendable {
    private let parts: [String]
    let legacy: String

    init?(administrativeArea: String?, locality: String?, subLocality: String?) {
        let suffixes = ["도", "시", "군", "구", "읍", "면", "동", "가"]
        let fields = [administrativeArea, locality, subLocality].compactMap { field -> [String]? in
            let tokens = field?.split(whereSeparator: \.isWhitespace).map(String.init).filter { token in
                token.count > 1 && token.contains(where: \.isLetter) && suffixes.contains { token.hasSuffix($0) }
            } ?? []
            return tokens.isEmpty ? nil : tokens
        }
        var parts: [String] = []
        for token in fields.joined() where !parts.contains(token) {
            parts.append(token)
        }
        guard !parts.isEmpty else { return nil }
        self.parts = parts
        var legacyFields: [String] = []
        for field in fields.map({ $0.joined(separator: " ") }) where !legacyFields.contains(field) {
            legacyFields.append(field)
        }
        legacy = legacyFields.suffix(2).joined(separator: " ")
    }

    func displayName(for style: CurrentLocationNameStyle) -> String {
        let municipality = parts.last { $0.hasSuffix("시") || $0.hasSuffix("군") }
        let district = parts.last { $0.hasSuffix("구") }
        let neighborhood = parts.last { name in ["읍", "면", "동", "가"].contains { name.hasSuffix($0) } }
        switch style {
        case .neighborhood: return neighborhood ?? district ?? municipality ?? parts.first ?? legacy
        case .municipality: return municipality ?? district ?? parts.first ?? legacy
        case .full: return parts.joined(separator: " ")
        }
    }
}

/// 정밀 GPS 좌표 이력을 남기지 않고 기상청 격자와 표시 이름만 보관하는 현재 위치 스냅샷
public struct CurrentLocationWeatherContext: Codable, Equatable, Sendable {
    public let location: WeatherLocation
    public let isReducedAccuracy: Bool
    public let resolvedAt: Date
    public let administrativeName: CurrentLocationAdministrativeName?

    public init(location: WeatherLocation, isReducedAccuracy: Bool, resolvedAt: Date,
                administrativeName: CurrentLocationAdministrativeName? = nil) {
        self.location = location
        self.isReducedAccuracy = isReducedAccuracy
        self.resolvedAt = resolvedAt
        self.administrativeName = administrativeName
    }

    public func displayName(for style: CurrentLocationNameStyle?) -> String {
        guard let style else { return location.displayName }
        let name = administrativeName ?? CurrentLocationAdministrativeName(
            administrativeArea: nil, locality: location.displayName, subLocality: nil
        )
        return name?.displayName(for: style) ?? location.displayName
    }
}

/// 대시보드 페이지 선택 식별자
public enum WeatherPageSelection: Codable, Hashable, Sendable {
    case currentLocation
    case saved(LocationID)
}

/// 즐겨찾기 지역 목록, 재정렬 순서, 현재 위치 활성화 여부, 마지막 선택 페이지 복원 상태를 영구 저장한다.
/// 정밀 GPS 좌표 이력은 저장하지 않으며 격자·표시 이름 스냅샷만 보관한다.
public struct SavedLocationsState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var favorites: [WeatherLocation]
    public var selectedPage: WeatherPageSelection
    public var isCurrentLocationPageEnabled: Bool
    public var lastKnownCurrentLocation: CurrentLocationWeatherContext?

    public init(
        schemaVersion: Int = SavedLocationsState.currentSchemaVersion,
        favorites: [WeatherLocation],
        selectedPage: WeatherPageSelection,
        isCurrentLocationPageEnabled: Bool = false,
        lastKnownCurrentLocation: CurrentLocationWeatherContext? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.favorites = favorites
        self.selectedPage = selectedPage
        self.isCurrentLocationPageEnabled = isCurrentLocationPageEnabled
        self.lastKnownCurrentLocation = lastKnownCurrentLocation
    }

    public static func initialDefault() -> SavedLocationsState {
        let defaultCity = DomesticLocationCatalog.defaultLocation
        return SavedLocationsState(
            favorites: [defaultCity],
            selectedPage: .saved(defaultCity.id),
            isCurrentLocationPageEnabled: false,
            lastKnownCurrentLocation: nil
        )
    }
}

public struct SavedLocationsStore: Sendable {
    public enum AccessMode: Sendable, Equatable {
        case readWrite
        case readOnly
    }

    public static let relativePath = "Application Support/Locations/v1/saved_locations.json"

    public let fileURL: URL
    public let accessMode: AccessMode

    public init(
        rootDirectoryURL: URL? = nil,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier,
        accessMode: AccessMode = .readWrite
    ) {
        let baseURL: URL = {
            if let rootDirectoryURL {
                return rootDirectoryURL
            }
            if let appGroupIdentifier,
               let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
                return groupURL
            }
            return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        }()
        self.fileURL = baseURL.appendingPathComponent(Self.relativePath, isDirectory: false)
        self.accessMode = accessMode
    }

    public func load() -> SavedLocationsState {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? KMAJSONCoding.makeDecoder().decode(SavedLocationsState.self, from: data),
              decoded.schemaVersion == SavedLocationsState.currentSchemaVersion else {
            return .initialDefault()
        }
        return Self.normalized(decoded)
    }

    @discardableResult
    public func save(_ state: SavedLocationsState) throws -> SavedLocationsState {
        let normalizedState = Self.normalized(state)
        guard accessMode == .readWrite else {
            return normalizedState
        }
        let directory = fileURL.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let data = try KMAJSONCoding.makeEncoder(prettyPrinted: true).encode(normalizedState)
        let tempURL = directory.appendingPathComponent(".tmp_saved_locations_\(UUID().uuidString).json")
        try data.write(to: tempURL, options: .atomic)

        do {
            if fm.fileExists(atPath: fileURL.path) {
                _ = try fm.replaceItemAt(fileURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: fileURL)
            }
        } catch {
            try? fm.removeItem(at: tempURL)
            throw error
        }

        return normalizedState
    }

    public static func normalized(_ raw: SavedLocationsState) -> SavedLocationsState {
        var state = raw
        // 중복 LocationID 제거 (순서 유지)
        var seen = Set<LocationID>()
        state.favorites = state.favorites.filter { seen.insert($0.id).inserted }

        // 현재 위치 페이지도 없고 즐겨찾기도 완전히 비어 있으면 기본 지역 복구
        if state.favorites.isEmpty && !state.isCurrentLocationPageEnabled {
            let fallback = DomesticLocationCatalog.defaultLocation
            state.favorites = [fallback]
            state.selectedPage = .saved(fallback.id)
            return state
        }

        switch state.selectedPage {
        case .currentLocation:
            if !state.isCurrentLocationPageEnabled {
                if let first = state.favorites.first {
                    state.selectedPage = .saved(first.id)
                }
            }
        case .saved(let id):
            if !state.favorites.contains(where: { $0.id == id }) {
                if state.isCurrentLocationPageEnabled {
                    state.selectedPage = .currentLocation
                } else if let first = state.favorites.first {
                    state.selectedPage = .saved(first.id)
                }
            }
        }

        return state
    }
}
