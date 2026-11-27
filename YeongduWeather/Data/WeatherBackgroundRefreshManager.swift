import BackgroundTasks
import Foundation
import WidgetKit

/// iOS `BackgroundTasks` 기반 날씨 백그라운드 갱신 관리자.
/// 시스템이 실행 시각을 보장하지 않으므로 보조 기회성 갱신(earliestBeginDate)으로만 사용한다.
public enum WeatherBackgroundRefreshManager {
    public static let taskIdentifier = "xyz.yeongdu.yeongduweather.refresh"
    public static let minimumEarliestBeginInterval: TimeInterval = 45 * 60

    public static func scheduleNextRefresh(after referenceDate: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = referenceDate.addingTimeInterval(minimumEarliestBeginInterval)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 백그라운드 갱신 시 실행되는 경량 동기화:
    /// 중복 격자를 제거한 상위 최대 3개 지역만 갱신하여 배터리·네트워크·API 호출량을 절약한다.
    public static func performRefresh(
        repository: WeatherRepository,
        locationsStore: SavedLocationsStore
    ) async -> Bool {
        let state = locationsStore.load()
        var candidateLocations: [WeatherLocation] = []

        if state.isCurrentLocationPageEnabled, let current = state.lastKnownCurrentLocation {
            candidateLocations.append(current.location)
        }

        if case .saved(let selectedID) = state.selectedPage,
           let selectedLoc = state.favorites.first(where: { $0.id == selectedID }) {
            candidateLocations.append(selectedLoc)
        }

        candidateLocations.append(contentsOf: state.favorites)

        var seenGrids = Set<GridCoordinate>()
        let uniqueTargets = candidateLocations.filter { seenGrids.insert($0.grid).inserted }.prefix(3)

        var refreshedAny = false
        for target in uniqueTargets {
            if Task.isCancelled { break }
            if let loaded = try? await repository.weather(for: target, forceRefresh: false),
               loaded.source == .network {
                refreshedAny = true
            }
        }

        await repository.pruneDiskSnapshots()
        if refreshedAny {
            await MainActor.run {
                WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetConstants.widgetKind)
            }
        }
        return refreshedAny
    }
}
