import SwiftUI

@main
struct YeongduWeatherApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: WeatherAppViewModel = {
        let repository = WeatherServiceFactory.makeRepository(accessMode: .readWrite)
        let locationsStore = SavedLocationsStore()
        let locationProvider = CoreLocationWeatherProvider()
        return WeatherAppViewModel(
            repository: repository,
            locationsStore: locationsStore,
            locationProvider: locationProvider
        )
    }()

    var body: some Scene {
        WindowGroup {
            WeatherDashboardView(viewModel: viewModel)
                .onOpenURL { url in
                    Task { await viewModel.handleDeepLink(url) }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task { await viewModel.handleSceneBecameActive() }
                    }
                }
        }
    }
}
