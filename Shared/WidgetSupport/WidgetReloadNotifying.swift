import Foundation
import WidgetKit

/// 공유 스냅샷 또는 저장 지역 변경 시 WidgetKit 타임라인 갱신을 요청하는 추상화
@MainActor
public protocol WidgetReloadNotifying: AnyObject {
    func notifyWeatherWidgetsNeedsReload()
}

/// 과도한 연속 리로드 요청을 짧게 병합하여 OS 위젯 갱신 예산을 보호하는 기본 구현체
@MainActor
public final class SystemWidgetReloadNotifier: WidgetReloadNotifying {
    private let minimumIntervalSeconds: TimeInterval
    private var lastReloadRequestedAt: Date?
    private var pendingDebounceTask: Task<Void, Never>?

    public init(minimumIntervalSeconds: TimeInterval = 2.0) {
        self.minimumIntervalSeconds = minimumIntervalSeconds
    }

    static func reloadWidgetTimelines() {
        WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetConstants.widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WeatherWidgetConstants.lockScreenWidgetKind)
    }

    public func notifyWeatherWidgetsNeedsReload() {
        let now = Date()
        if let last = lastReloadRequestedAt, now.timeIntervalSince(last) < minimumIntervalSeconds {
            guard pendingDebounceTask == nil else { return }
            let remaining = max(0.2, minimumIntervalSeconds - now.timeIntervalSince(last))
            pendingDebounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.pendingDebounceTask = nil
                self.lastReloadRequestedAt = Date()
                Self.reloadWidgetTimelines()
            }
            return
        }

        lastReloadRequestedAt = now
        Self.reloadWidgetTimelines()
    }
}
