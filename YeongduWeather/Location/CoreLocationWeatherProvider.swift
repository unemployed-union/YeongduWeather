import CoreLocation
import Foundation

/// 현재 위치 권한 상태 요약
public enum LocationPermissionState: String, Codable, Equatable, Sendable {
    case notDetermined
    case restricted
    case denied
    case authorized
}

public enum CurrentLocationError: Error, Equatable, Sendable {
    case permissionDenied
    case permissionRestricted
    case locationServicesDisabled
    case timeout
    case invalidFix
    case outsideSupportedKoreaRegion
    case underlyingFailure(String)
}

/// 테스트 주입이 가능한 현재 위치 공급 프로토콜
@MainActor
public protocol CurrentLocationProviding: AnyObject {
    var permissionState: LocationPermissionState { get }
    var isReducedAccuracy: Bool { get }
    func refreshPermissionState()
    func requestCurrentLocation() async throws -> CurrentLocationWeatherContext
}

/// Core Location 사용 중(`WhenInUse`) 일회성 위치 어댑터.
/// - 최초 실행 시 자동으로 권한 팝업을 띄우지 않으며, 사용자가 현재 위치를 선택해 `requestCurrentLocation()`을 호출할 때만 권한을 요청한다.
/// - 원시 위·경도를 외부 날씨 서버로 전송하지 않고 기기 내에서 `KMAGridConverter`로 즉시 변환한다.
@MainActor
public final class CoreLocationWeatherProvider: NSObject, CurrentLocationProviding, @preconcurrency CLLocationManagerDelegate {
    private let manager: CLLocationManager
    private let clock: any WeatherClock
    private let requestTimeoutSeconds: TimeInterval
    private let maximumAcceptedFixAgeSeconds: TimeInterval

    public private(set) var permissionState: LocationPermissionState = .notDetermined
    public private(set) var isReducedAccuracy: Bool = false

    private var authContinuation: CheckedContinuation<LocationPermissionState, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    public init(
        clock: any WeatherClock = SystemWeatherClock(),
        requestTimeoutSeconds: TimeInterval = 12,
        maximumAcceptedFixAgeSeconds: TimeInterval = 10 * 60
    ) {
        self.manager = CLLocationManager()
        self.clock = clock
        self.requestTimeoutSeconds = requestTimeoutSeconds
        self.maximumAcceptedFixAgeSeconds = maximumAcceptedFixAgeSeconds
        super.init()
        self.manager.desiredAccuracy = kCLLocationAccuracyKilometer
        self.manager.delegate = self
        refreshPermissionState()
    }

    public func refreshPermissionState() {
        permissionState = Self.mapStatus(manager.authorizationStatus)
        isReducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
    }

    public func requestCurrentLocation() async throws -> CurrentLocationWeatherContext {
        refreshPermissionState()

        let activePermission: LocationPermissionState
        switch permissionState {
        case .notDetermined:
            activePermission = await requestAuthorizationIfNeeded()
        case .authorized, .denied, .restricted:
            activePermission = permissionState
        }

        switch activePermission {
        case .denied:
            throw CurrentLocationError.permissionDenied
        case .restricted:
            throw CurrentLocationError.permissionRestricted
        case .notDetermined:
            throw CurrentLocationError.permissionDenied
        case .authorized:
            break
        }

        let fix = try await fetchSingleLocationWithTimeout()
        let now = clock.now

        guard fix.horizontalAccuracy >= 0,
              fix.coordinate.latitude.isFinite,
              fix.coordinate.longitude.isFinite else {
            throw CurrentLocationError.invalidFix
        }

        // 너무 오래된 캐시 위치값이면서 정확도가 매우 낮은 경우 거부
        if now.timeIntervalSince(fix.timestamp) > maximumAcceptedFixAgeSeconds && fix.horizontalAccuracy > 5_000 {
            throw CurrentLocationError.invalidFix
        }

        let grid: GridCoordinate
        do {
            grid = try KMAGridConverter.grid(
                latitude: fix.coordinate.latitude,
                longitude: fix.coordinate.longitude
            )
        } catch {
            throw CurrentLocationError.outsideSupportedKoreaRegion
        }

        guard DomesticLocationCatalog.isLikelyWithinKoreaBounds(
            latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude
        ) else {
            throw CurrentLocationError.outsideSupportedKoreaRegion
        }

        let reduced = manager.accuracyAuthorization == .reducedAccuracy
        self.isReducedAccuracy = reduced

        let matchedCatalog = DomesticLocationCatalog.nearestCatalogMatch(for: grid)
        let geocodedName = await reverseGeocodeName(for: fix)
        let displayName = geocodedName ?? matchedCatalog?.displayName ?? "현재 위치"
        let midTerm = MidTermRegionCatalog.regionCode(forExactGrid: grid) ?? matchedCatalog?.midTermRegion

        let weatherLocation = WeatherLocation(
            id: LocationID(rawValue: "current.device.location"),
            displayName: displayName,
            administrativeCode: matchedCatalog?.administrativeCode,
            grid: grid,
            midTermRegion: midTerm
        )

        return CurrentLocationWeatherContext(
            location: weatherLocation,
            isReducedAccuracy: reduced,
            resolvedAt: now
        )
    }

    // MARK: - 내부 권한·일회성 위치 획득

    private func requestAuthorizationIfNeeded() async -> LocationPermissionState {
        if let existing = authContinuation {
            existing.resume(returning: permissionState)
            authContinuation = nil
        }
        return await withCheckedContinuation { continuation in
            self.authContinuation = continuation
            self.manager.requestWhenInUseAuthorization()
        }
    }

    private func fetchSingleLocationWithTimeout() async throws -> CLLocation {
        if let existing = locationContinuation {
            existing.resume(throwing: CancellationError())
            locationContinuation = nil
        }

        let timeoutSeconds = requestTimeoutSeconds
        let timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            guard !Task.isCancelled, let self, let pending = self.locationContinuation else { return }
            self.locationContinuation = nil
            pending.resume(throwing: CurrentLocationError.timeout)
        }
        defer { timeoutTask.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            self.locationContinuation = continuation
            self.manager.requestLocation()
        }
    }

    private func reverseGeocodeName(for location: CLLocation) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let geocoder = CLGeocoder()
                let koreanLocale = Locale(identifier: "ko_KR")
                guard let placemarks = try? await geocoder.reverseGeocodeLocation(location, preferredLocale: koreanLocale),
                      let first = placemarks.first else {
                    return nil
                }

                if let countryCode = first.isoCountryCode, countryCode.uppercased() != "KR" {
                    return nil
                }

                let parts = [first.administrativeArea, first.locality, first.subLocality]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }

                // 중복 토큰 제거 (예: "서울특별시 서울특별시 종로구" -> "서울특별시 종로구")
                var deduplicated: [String] = []
                for part in parts where !deduplicated.contains(part) {
                    deduplicated.append(part)
                }

                if deduplicated.count >= 2 {
                    return deduplicated.suffix(2).joined(separator: " ")
                }
                return deduplicated.first
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    // MARK: - CLLocationManagerDelegate

    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        refreshPermissionState()
        if permissionState != .notDetermined, let cont = authContinuation {
            authContinuation = nil
            cont.resume(returning: permissionState)
        }
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, let cont = locationContinuation else { return }
        locationContinuation = nil
        cont.resume(returning: latest)
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let cont = locationContinuation else { return }
        locationContinuation = nil

        if let clError = error as? CLError {
            switch clError.code {
            case .denied:
                cont.resume(throwing: CurrentLocationError.permissionDenied)
            case .locationUnknown:
                cont.resume(throwing: CurrentLocationError.invalidFix)
            default:
                cont.resume(throwing: CurrentLocationError.underlyingFailure(clError.localizedDescription))
            }
        } else {
            cont.resume(throwing: CurrentLocationError.underlyingFailure(error.localizedDescription))
        }
    }

    private static func mapStatus(_ status: CLAuthorizationStatus) -> LocationPermissionState {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .restricted:
            return .restricted
        case .denied:
            return .denied
        case .authorizedAlways, .authorizedWhenInUse:
            return .authorized
        @unknown default:
            return .notDetermined
        }
    }
}
