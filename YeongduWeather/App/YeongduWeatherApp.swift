import BackgroundTasks
import SwiftUI

@main
struct YeongduWeatherApp: App {
    @Environment(\.scenePhase) private var scenePhase

    private let repository: WeatherRepository
    private let locationsStore: SavedLocationsStore
    @State private var viewModel: WeatherAppViewModel
    @State private var kmaSettings = KMASettingsModel()
    @State private var airSettings = AirKoreaSettings()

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
                .environment(\.airKoreaSettings, airSettings)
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
                        WeatherPresentationFormatter.refreshSystemTimeFormat()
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
            async let weather: Bool = WeatherBackgroundRefreshManager.handleAppRefreshTask(
                repository: repository,
                locationsStore: locationsStore
            )
            let air = AirKoreaConfiguration.load()
            if air.enabled, let target = AirQualityLocation.selected(in: locationsStore.load()) {
                _ = await AirKoreaRepository.shared.airQuality(for: target, configuration: air)
            }
            _ = await weather
        }
    }
}
