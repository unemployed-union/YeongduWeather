import BackgroundTasks
import SwiftUI

@main
struct YeongduWeatherApp: App {
    @Environment(\.scenePhase) private var scenePhase

    private let repository: WeatherRepository
    private let locationsStore: SavedLocationsStore
    @State private var viewModel: WeatherAppViewModel
    @State private var kmaSettings = KMASettingsModel()

    init() {
        let repo = WeatherServiceFactory.makeRepository(accessMode: .readWrite)
        let locStore = SavedLocationsStore()
        let prefStore = WeatherPreferencesStore(accessMode: .readWrite)
        let locProvider = CoreLocationWeatherProvider()

        self.repository = repo
        self.locationsStore = locStore
        _viewModel = State(initialValue: WeatherAppViewModel(
            repository: repo,
            locationsStore: locStore,
            preferencesStore: prefStore,
            diagnosticsStore: .shared,
            locationProvider: locProvider
        ))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if kmaSettings.hasKey {
                    WeatherDashboardView(viewModel: viewModel)
                } else {
                    NavigationStack {
                        KMASetupView(settings: kmaSettings, isOnboarding: true)
                    }
                }
            }
                .environment(\.kmaSettings, kmaSettings)
                .onOpenURL { url in
                    guard kmaSettings.hasKey else { return }
                    Task { await viewModel.handleDeepLink(url) }
                }
                .onChange(of: kmaSettings.revision) { _, _ in
                    guard kmaSettings.hasKey else { return }
                    WeatherBackgroundRefreshManager.scheduleNextRefresh(preserveExistingRequest: true)
                    Task {
                        await repository.resetRateLimitCooldown()
                        await viewModel.refreshPage(viewModel.selectedPage, forceRefresh: true)
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        kmaSettings.reloadKeychainState()
                        if kmaSettings.hasKey {
                            WeatherBackgroundRefreshManager.scheduleNextRefresh(preserveExistingRequest: true)
                            Task { await viewModel.handleSceneBecameActive() }
                        }
                    case .background:
                        viewModel.flushPendingSelectionPersistence()
                        if kmaSettings.hasKey {
                            WeatherBackgroundRefreshManager.scheduleNextRefresh(preserveExistingRequest: true)
                        }
                    case .inactive:
                        viewModel.flushPendingSelectionPersistence()
                    @unknown default:
                        break
                    }
                }
        }
        .backgroundTask(.appRefresh(WeatherBackgroundRefreshManager.taskIdentifier)) {
            let now = Date()
            do {
                _ = try KMAKeychainStore().serviceKey()
            } catch KMACredentialError.missingServiceKey, KMACredentialError.emptyServiceKey {
                return
            } catch let credError as KMACredentialError {
                _ = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
                    after: now,
                    preserveExistingRequest: false,
                    scheduler: SystemBackgroundTaskScheduler(),
                    diagnosticsStore: .shared
                )
                WeatherRefreshDiagnosticsStore.shared.recordFailure(
                    actor: .backgroundTask,
                    code: credError.diagnosticCode,
                    reason: credError.diagnosticReason,
                    at: now
                )
                return
            } catch {
                _ = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
                    after: now,
                    preserveExistingRequest: false,
                    scheduler: SystemBackgroundTaskScheduler(),
                    diagnosticsStore: .shared
                )
                WeatherRefreshDiagnosticsStore.shared.recordFailure(
                    actor: .backgroundTask,
                    code: "KEYCHAIN_UNAVAILABLE",
                    reason: "기기 잠금 상태 등으로 인증키 접근 실패",
                    at: now
                )
                return
            }

            _ = await WeatherBackgroundRefreshManager.scheduleNextRefresh(
                after: now,
                preserveExistingRequest: false,
                scheduler: SystemBackgroundTaskScheduler(),
                diagnosticsStore: .shared
            )
            _ = await WeatherBackgroundRefreshManager.performRefresh(
                repository: repository,
                locationsStore: locationsStore
            )
        }
    }
}
