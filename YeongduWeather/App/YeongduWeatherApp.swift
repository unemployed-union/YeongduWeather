import BackgroundTasks
import SwiftUI

@main
struct YeongduWeatherApp: App {
    @Environment(\.scenePhase) private var scenePhase

    private let repository: WeatherRepository
    private let locationsStore: SavedLocationsStore
    @State private var viewModel: WeatherAppViewModel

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
            locationProvider: locProvider
        ))
    }

    var body: some Scene {
        WindowGroup {
            WeatherDashboardView(viewModel: viewModel)
                .onOpenURL { url in
                    Task { await viewModel.handleDeepLink(url) }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        Task { await viewModel.handleSceneBecameActive() }
                    case .background:
                        WeatherBackgroundRefreshManager.scheduleNextRefresh()
                    case .inactive:
                        break
                    @unknown default:
                        break
                    }
                }
        }
        .backgroundTask(.appRefresh(WeatherBackgroundRefreshManager.taskIdentifier)) {
            WeatherBackgroundRefreshManager.scheduleNextRefresh()
            _ = await WeatherBackgroundRefreshManager.performRefresh(
                repository: repository,
                locationsStore: locationsStore
            )
        }
    }
}
