import SwiftUI

/// SwiftUI `#Preview`용 무인증 결정적 프리뷰 픽스처 공급기
@MainActor
public enum WeatherPreviewFixtures {
    private final class PreviewLocationProvider: CurrentLocationProviding {
        var permissionState: LocationPermissionState = .authorized
        var isReducedAccuracy: Bool = false

        func refreshPermissionState() {}

        func requestCurrentLocation() async throws -> CurrentLocationWeatherContext {
            CurrentLocationWeatherContext(
                location: DomesticLocationCatalog.defaultLocation,
                isReducedAccuracy: false,
                resolvedAt: sampleReferenceDate
            )
        }
    }

    public static let sampleReferenceDate: Date = {
        KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 14, minute: 20)!
    }()

    public static func makeDashboardViewModel() -> WeatherAppViewModel {
        let previewRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("YeongduWeatherPreviews", isDirectory: true)
        let clock = FixedWeatherClock(now: sampleReferenceDate)

        let repository = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures,
            accessMode: .readWrite,
            rootDirectoryURL: previewRoot,
            appGroupIdentifier: nil,
            clock: clock
        )

        let locationsStore = SavedLocationsStore(
            rootDirectoryURL: previewRoot,
            appGroupIdentifier: nil
        )

        let seoul = DomesticLocationCatalog.defaultLocation
        let busan = MidTermRegionCatalog.location(for: "kr.busan")!
        let jeju = MidTermRegionCatalog.location(for: "kr.jeju")!

        _ = try? locationsStore.save(SavedLocationsState(
            favorites: [seoul, busan, jeju],
            selectedPage: .saved(seoul.id),
            isCurrentLocationPageEnabled: false,
            lastKnownCurrentLocation: nil
        ))

        return WeatherAppViewModel(
            repository: repository,
            locationsStore: locationsStore,
            locationProvider: PreviewLocationProvider(),
            clock: clock
        )
    }
}
