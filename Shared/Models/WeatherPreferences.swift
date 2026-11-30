import Foundation
import SwiftUI

/// 온도 표시 단위 (내부 정규화 모델은 °C 고정, UI·위젯 경계에서만 변환)
public enum TemperatureUnit: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case celsius
    case fahrenheit

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    public var displayName: String {
        switch self {
        case .celsius: return "섭씨 (°C)"
        case .fahrenheit: return "화씨 (°F)"
        }
    }

    public func convert(fromCelsius celsius: Double) -> Double {
        switch self {
        case .celsius:
            return celsius
        case .fahrenheit:
            return celsius * 9.0 / 5.0 + 32.0
        }
    }
}

/// 풍속 표시 단위 (내부 정규화 모델은 m/s 고정, UI 경계에서만 변환)
public enum WindSpeedUnit: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case metersPerSecond
    case kilometersPerHour
    case milesPerHour
    case knots

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .metersPerSecond: return "m/s"
        case .kilometersPerHour: return "km/h"
        case .milesPerHour: return "mph"
        case .knots: return "kt"
        }
    }

    public var displayName: String {
        switch self {
        case .metersPerSecond: return "초속 미터 (m/s)"
        case .kilometersPerHour: return "시속 킬로미터 (km/h)"
        case .milesPerHour: return "시속 마일 (mph)"
        case .knots: return "노트 (kt)"
        }
    }

    public func convert(fromMetersPerSecond ms: Double) -> Double {
        switch self {
        case .metersPerSecond:
            return ms
        case .kilometersPerHour:
            return ms * 3.6
        case .milesPerHour:
            return ms * 2.2369362920544
        case .knots:
            return ms * 1.9438444924406
        }
    }
}

public enum CurrentLocationNameStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case neighborhood, municipality, full

    public var id: Self { self }
    public var title: String {
        switch self {
        case .neighborhood: String(localized: "읍·면·동")
        case .municipality: String(localized: "시·군")
        case .full: String(localized: "전체 지역명")
        }
    }
}

/// 앱과 위젯이 공유하는 사용자 표시 설정
public struct WeatherPreferences: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var temperatureUnit: TemperatureUnit
    public var windSpeedUnit: WindSpeedUnit
    /// 기존 파일과 기존 표시 방식은 선택하기 전까지 그대로 유지된다.
    public var currentLocationNameStyle: CurrentLocationNameStyle?

    public init(
        schemaVersion: Int = WeatherPreferences.currentSchemaVersion,
        temperatureUnit: TemperatureUnit = .celsius,
        windSpeedUnit: WindSpeedUnit = .metersPerSecond,
        currentLocationNameStyle: CurrentLocationNameStyle? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.temperatureUnit = temperatureUnit
        self.windSpeedUnit = windSpeedUnit
        self.currentLocationNameStyle = currentLocationNameStyle
    }

    public static let `default` = WeatherPreferences()
}

/// App Group 공유 경로(`Application Support/Preferences/v1/preferences.json`)에 사용자 설정을 저장하는 스토어
public struct WeatherPreferencesStore: Sendable {
    public enum AccessMode: Sendable, Equatable {
        case readWrite
        case readOnly
    }

    public static let relativePath = "Application Support/Preferences/v1/preferences.json"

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

    public func load() -> WeatherPreferences {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? KMAJSONCoding.makeDecoder().decode(WeatherPreferences.self, from: data),
              decoded.schemaVersion == WeatherPreferences.currentSchemaVersion else {
            return .default
        }
        return decoded
    }

    @discardableResult
    public func save(_ preferences: WeatherPreferences) throws -> WeatherPreferences {
        guard accessMode == .readWrite else {
            return preferences
        }
        let directory = fileURL.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let data = try KMAJSONCoding.makeEncoder(prettyPrinted: true).encode(preferences)
        let tempURL = directory.appendingPathComponent(".tmp_preferences_\(UUID().uuidString).json")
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

        return preferences
    }
}

private struct WeatherPreferencesEnvironmentKey: EnvironmentKey {
    static let defaultValue: WeatherPreferences = .default
}

public extension EnvironmentValues {
    var weatherPreferences: WeatherPreferences {
        get { self[WeatherPreferencesEnvironmentKey.self] }
        set { self[WeatherPreferencesEnvironmentKey.self] = newValue }
    }
}
