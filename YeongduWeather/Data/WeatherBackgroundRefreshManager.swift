import BackgroundTasks
import Foundation
import WidgetKit

public enum PendingBackgroundRefreshState: Equatable, Sendable {
    case none
    case pending(earliestBeginDate: Date?)
}

/// `BGTaskScheduler` 호출을 추상화하여 스케줄링 성공·오류 코드·중복 제출 방지를 검증 가능하게 한다.
public protocol BackgroundTaskScheduling: Sendable {
    func pendingRefreshState(for identifier: String) async -> PendingBackgroundRefreshState
    func submitRefresh(identifier: String, earliestBeginDate: Date) throws
}

public struct SystemBackgroundTaskScheduler: BackgroundTaskScheduling {
    public init() {}

    public func pendingRefreshState(for identifier: String) async -> PendingBackgroundRefreshState {
        let requests = await BGTaskScheduler.shared.pendingTaskRequests()
        guard let matched = requests.first(where: { $0.identifier == identifier }) else {
            return .none
        }
        return .pending(earliestBeginDate: matched.earliestBeginDate)
    }

    public func submitRefresh(identifier: String, earliestBeginDate: Date) throws {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = earliestBeginDate
        try BGTaskScheduler.shared.submit(request)
    }
}

/// iOS `BackgroundTasks` 기반 날씨 백그라운드 갱신 관리자.
/// 시스템이 실행 시각을 보장하지 않으므로 보조 기회성 갱신(earliestBeginDate)으로만 사용한다.
public enum WeatherBackgroundRefreshManager {
    public static let taskIdentifier = "xyz.yeongdu.yeongduweather.refresh"
    public static let minimumEarliestBeginInterval: TimeInterval = 45 * 60

    public static func scheduleNextRefresh(
        after referenceDate: Date = Date(),
        preserveExistingRequest: Bool = true
    ) {
        Task {
            _ = await scheduleNextRefresh(
                after: referenceDate,
                preserveExistingRequest: preserveExistingRequest,
                scheduler: SystemBackgroundTaskScheduler(),
                diagnosticsStore: .shared
            )
        }
    }

    @discardableResult
    public static func scheduleNextRefresh(
        after referenceDate: Date = Date(),
        preserveExistingRequest: Bool = true,
        scheduler: any BackgroundTaskScheduling,
        diagnosticsStore: WeatherRefreshDiagnosticsStore = .shared
    ) async -> Bool {
        let targetDate = referenceDate.addingTimeInterval(minimumEarliestBeginInterval)

        // 이미 큐에 대기 중인 동일 작업이 있고 실행 가능 시각이 더 늦지 않다면,
        // 반복 제출로 earliestBeginDate가 계속 뒤로 밀리지 않도록 기존 요청을 유지한다.
        if preserveExistingRequest,
           case .pending(let existingEarliest) = await scheduler.pendingRefreshState(for: taskIdentifier),
           existingEarliest == nil || existingEarliest! <= targetDate {
            diagnosticsStore.recordBackgroundScheduleResult(
                attemptedAt: referenceDate,
                succeeded: true,
                earliestBeginDate: existingEarliest ?? targetDate,
                errorCode: nil,
                failureReason: nil
            )
            return true
        }

        do {
            try scheduler.submitRefresh(identifier: taskIdentifier, earliestBeginDate: targetDate)
            diagnosticsStore.recordBackgroundScheduleResult(
                attemptedAt: referenceDate,
                succeeded: true,
                earliestBeginDate: targetDate,
                errorCode: nil,
                failureReason: nil
            )
            return true
        } catch {
            let mapped = describeScheduleError(error)
            diagnosticsStore.recordBackgroundScheduleResult(
                attemptedAt: referenceDate,
                succeeded: false,
                earliestBeginDate: nil,
                errorCode: mapped.code,
                failureReason: mapped.reason
            )
            return false
        }
    }

    /// 백그라운드 갱신 시 실행되는 경량 동기화:
    /// 중복 격자를 제거한 상위 최대 3개 지역만 갱신하여 배터리·네트워크·API 호출량을 절약한다.
    public static func performRefresh(
        repository: WeatherRepository,
        locationsStore: SavedLocationsStore,
        diagnosticsStore: WeatherRefreshDiagnosticsStore = .shared,
        clock: any WeatherClock = SystemWeatherClock()
    ) async -> Bool {
        let startedAt = clock.now
        diagnosticsStore.recordBackgroundTaskExecuted(at: startedAt)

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
            if Task.isCancelled {
                diagnosticsStore.recordFailure(
                    actor: .backgroundTask,
                    code: "BGTask_EXPIRED",
                    reason: "백그라운드 작업 만료로 비동기 요청 취소됨",
                    at: clock.now
                )
                break
            }

            do {
                let loaded = try await repository.weather(for: target, forceRefresh: false)
                switch loaded.source {
                case .network:
                    refreshedAny = true
                    if !loaded.snapshot.containsMockData {
                        diagnosticsStore.recordAPISuccess(actor: .backgroundTask, at: clock.now)
                    }
                case .cachedFallbackAfterFailure(let serviceError):
                    diagnosticsStore.recordServiceError(serviceError, actor: .backgroundTask, at: clock.now)
                case .memoryCache, .diskCache:
                    break
                }
            } catch is CancellationError {
                diagnosticsStore.recordFailure(
                    actor: .backgroundTask,
                    code: "BGTask_EXPIRED",
                    reason: "백그라운드 작업 만료로 비동기 요청 취소됨",
                    at: clock.now
                )
                break
            } catch let serviceError as WeatherServiceError {
                diagnosticsStore.recordServiceError(serviceError, actor: .backgroundTask, at: clock.now)
            } catch {
                diagnosticsStore.recordFailure(
                    actor: .backgroundTask,
                    code: "BGTask_REFRESH_ERR",
                    reason: "백그라운드 날씨 조회 실패",
                    at: clock.now
                )
            }
        }

        if !Task.isCancelled {
            await repository.pruneDiskSnapshots()
        }

        if refreshedAny {
            await MainActor.run {
                SystemWidgetReloadNotifier.reloadWidgetTimelines()
            }
        }
        return refreshedAny
    }

    public static func describeScheduleError(_ error: Error) -> (code: String, reason: String) {
        let nsError = error as NSError
        if nsError.domain == BGTaskScheduler.errorDomain,
           let code = BGTaskScheduler.Error.Code(rawValue: nsError.code) {
            switch code {
            case .unavailable:
                return ("BGTask_unavailable", "백그라운드 앱 새로고침 비활성 또는 시뮬레이터 미지원")
            case .tooManyPendingTaskRequests:
                return ("BGTask_tooManyPending", "대기 중인 백그라운드 작업 요청 한도 초과")
            case .notPermitted:
                return ("BGTask_notPermitted", "백그라운드 모드(fetch) 또는 작업 식별자 설정 불일치")
            @unknown default:
                return ("BGTask_\(nsError.code)", "백그라운드 작업 예약 거부됨")
            }
        }
        return ("BGTask_\(nsError.code)", "백그라운드 작업 예약 오류")
    }
}
