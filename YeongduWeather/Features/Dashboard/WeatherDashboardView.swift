import SwiftUI

/// 여러 지역 간 좌우 페이지 전환과 하단 Liquid Glass 내비게이션 바를 제공하는 메인 날씨 화면
public struct WeatherDashboardView: View {
    @Bindable public var viewModel: WeatherAppViewModel

    @Environment(\.colorScheme) private var colorScheme

    public init(viewModel: WeatherAppViewModel) {
        self.viewModel = viewModel
    }

    private var activeResult: WeatherLoadResult? {
        viewModel.phase(for: viewModel.selectedPage).weatherResult
    }

    private var activeTheme: WeatherSceneTheme {
        let condition = activeResult?.freshness.visibleCurrentConditions?.condition
            ?? activeResult?.freshness.upcomingHourlyForecasts.first?.condition
        let refDate = activeResult?.freshness.evaluatedAt ?? viewModel.clock.now
        return WeatherSceneTheme.resolve(condition: condition, at: refDate, colorScheme: colorScheme)
    }

    public var body: some View {
        ZStack {
            WeatherBackdrop(theme: activeTheme)
                .animation(.easeInOut(duration: 0.35), value: activeTheme.kind)

            TabView(selection: $viewModel.selectedPage) {
                ForEach(viewModel.orderedPages, id: \.self) { page in
                    LocationWeatherPageView(
                        page: page,
                        viewModel: viewModel
                    )
                    .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DashboardBottomNavigationBar(
                pages: viewModel.orderedPages,
                selectedPage: $viewModel.selectedPage,
                isCurrentLocationActive: viewModel.selectedPage == .currentLocation,
                onTapCurrentLocation: {
                    Task { await viewModel.activateAndSelectCurrentLocation() }
                },
                onTapLocationsList: {
                    viewModel.isLocationsSheetPresented = true
                }
            )
        }
        .sheet(isPresented: $viewModel.isLocationsSheetPresented) {
            LocationsManagementView(viewModel: viewModel)
                .environment(\.weatherPreferences, viewModel.preferences)
        }
        .environment(\.weatherPreferences, viewModel.preferences)
        .task {
            await viewModel.performInitialLoadIfNeeded()
        }
    }
}

/// 단일 지역 페이지의 스크롤 본문(요약 헤더 + 시간별 + 일별 + 상세 그리드)
public struct LocationWeatherPageView: View {
    public let page: WeatherPageSelection
    @Bindable public var viewModel: WeatherAppViewModel

    @Environment(\.openURL) private var openURL

    public init(page: WeatherPageSelection, viewModel: WeatherAppViewModel) {
        self.page = page
        self.viewModel = viewModel
    }

    private var phase: PageWeatherLoadPhase {
        viewModel.phase(for: page)
    }

    private var displayName: String {
        if let loc = viewModel.location(for: page) {
            return loc.displayName
        }
        return page == .currentLocation ? "나의 위치" : "선택한 지역"
    }

    private var isReducedAccuracy: Bool {
        page == .currentLocation && (viewModel.currentLocationContext?.isReducedAccuracy ?? false)
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: WeatherLayoutTokens.cardSpacing) {
                switch phase {
                case .idle:
                    if page == .currentLocation {
                        currentLocationPromptCard
                    } else {
                        loadingPlaceholderView
                    }

                case .loading(let existing):
                    if let existing {
                        WeatherWeatherContentStack(
                            locationName: displayName,
                            isCurrentLocation: page == .currentLocation,
                            isReducedAccuracy: isReducedAccuracy,
                            result: existing
                        )
                    } else {
                        loadingPlaceholderView
                    }

                case .loaded(let result):
                    WeatherWeatherContentStack(
                        locationName: displayName,
                        isCurrentLocation: page == .currentLocation,
                        isReducedAccuracy: isReducedAccuracy,
                        result: result
                    )

                case .locationError(let locError, let fallback):
                    locationErrorBanner(locError)
                    if let fallback {
                        WeatherWeatherContentStack(
                            locationName: displayName,
                            isCurrentLocation: true,
                            isReducedAccuracy: isReducedAccuracy,
                            result: fallback
                        )
                    }

                case .weatherError(let serviceError):
                    weatherFailureCard(serviceError)
                }
            }
            .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
            .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await viewModel.refreshPage(page, forceRefresh: true)
        }
    }

    private var loadingPlaceholderView: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 80)
            ProgressView()
                .tint(.white)
                .scaleEffect(1.2)
            Text("\(displayName) 날씨 불러오는 중…")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 80)
        }
        .frame(maxWidth: .infinity)
    }

    private var currentLocationPromptCard: some View {
        WeatherCardContainer(systemImage: "location.circle.fill", title: "나의 위치 날씨") {
            VStack(alignment: .leading, spacing: 12) {
                Text("현재 계신 곳의 기상청 격자 날씨를 확인하려면 위치 접근 권한이 필요합니다.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))

                HStack(spacing: 10) {
                    Button {
                        Task { await viewModel.activateAndSelectCurrentLocation() }
                    } label: {
                        Label("현재 위치 권한 요청", systemImage: "location.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color.white.opacity(0.22)))
                            .foregroundStyle(.white)
                    }

                    Button {
                        viewModel.isLocationsSheetPresented = true
                    } label: {
                        Text("수동 지역 선택")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Capsule().strokeBorder(Color.white.opacity(0.35)))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .padding(.top, 40)
    }

    private func locationErrorBanner(_ error: CurrentLocationError) -> some View {
        let message: String = {
            switch error {
            case .permissionDenied, .permissionRestricted:
                return "위치 접근 권한이 허용되지 않았습니다. 시스템 설정에서 권한을 변경하거나 국내 지역을 직접 검색해 선택할 수 있습니다."
            case .outsideSupportedKoreaRegion:
                return "현재 위치가 대한민국 기상청 동네예보 지원 영역 밖입니다. 국내 지역을 수동으로 선택해 주세요."
            case .timeout:
                return "현재 위치를 확인하는 데 시간이 초과되었습니다."
            case .locationServicesDisabled, .invalidFix, .underlyingFailure:
                return "현재 위치를 확인할 수 없습니다. 잠시 후 다시 시도하거나 수동으로 지역을 선택해 주세요."
            }
        }()

        return WeatherCardContainer(systemImage: "location.slash.fill", title: "현재 위치 확인 필요") {
            VStack(alignment: .leading, spacing: 12) {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))

                HStack(spacing: 10) {
                    if error == .permissionDenied || error == .permissionRestricted,
                       let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        Button {
                            openURL(settingsURL)
                        } label: {
                            Label("설정 열기", systemImage: "gear")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Color.white.opacity(0.22)))
                                .foregroundStyle(.white)
                        }
                    } else {
                        Button {
                            Task { await viewModel.activateAndSelectCurrentLocation() }
                        } label: {
                            Label("다시 시도", systemImage: "arrow.clockwise")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Color.white.opacity(0.22)))
                                .foregroundStyle(.white)
                        }
                    }

                    Button {
                        viewModel.isLocationsSheetPresented = true
                    } label: {
                        Label("지역 검색·선택", systemImage: "magnifyingglass")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().strokeBorder(Color.white.opacity(0.35)))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .padding(.top, 20)
    }

    private func weatherFailureCard(_ error: WeatherServiceError) -> some View {
        let description: String = {
            switch error {
            case .networkUnavailable:
                return "네트워크 연결을 확인할 수 없습니다. 인터넷 연결 후 다시 시도해 주세요."
            case .timeout:
                return "기상청 날씨 응답 시간이 초과되었습니다."
            case .rateLimited:
                return "일시적으로 요청 한도에 도달했습니다. 잠시 후 다시 시도해 주세요."
            case .unsupportedGrid:
                return "선택한 격자는 기상청 육상 관측·예보 지원 대상이 아닙니다."
            case .authOrConfigurationFailure:
                return "날씨 게이트웨이 구성 확인이 필요합니다."
            case .noData, .temporaryServerFailure, .invalidResponse:
                return "일시적인 장애로 날씨 정보를 불러오지 못했습니다."
            }
        }()

        return WeatherCardContainer(systemImage: "wifi.exclamationmark", title: displayName) {
            VStack(alignment: .leading, spacing: 12) {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))

                Button {
                    Task { await viewModel.refreshPage(page, forceRefresh: true) }
                } label: {
                    Label("다시 시도", systemImage: "arrow.clockwise")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.22)))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(.top, 48)
    }
}

/// 재사용 가능한 날씨 본문 스택(메인 대시보드 및 지역 검색 미리보기 시트에서 공유)
public struct WeatherWeatherContentStack: View {
    public let locationName: String
    public let isCurrentLocation: Bool
    public let isReducedAccuracy: Bool
    public let result: WeatherLoadResult

    public init(
        locationName: String,
        isCurrentLocation: Bool = false,
        isReducedAccuracy: Bool = false,
        result: WeatherLoadResult
    ) {
        self.locationName = locationName
        self.isCurrentLocation = isCurrentLocation
        self.isReducedAccuracy = isReducedAccuracy
        self.result = result
    }

    public var body: some View {
        VStack(spacing: WeatherLayoutTokens.cardSpacing) {
            WeatherHeroHeaderView(
                locationName: locationName,
                isCurrentLocation: isCurrentLocation,
                isReducedAccuracy: isReducedAccuracy,
                result: result
            )

            HourlyForecastStripView(
                forecasts: result.freshness.upcomingHourlyForecasts,
                outlookSummary: result.snapshot.midTermOutlook?.summaryText,
                referenceDate: result.freshness.evaluatedAt
            )

            DailyForecastCardView(
                forecasts: result.freshness.upcomingDailyForecasts,
                currentTemperatureCelsius: result.freshness.visibleCurrentConditions?.temperatureCelsius,
                referenceDate: result.freshness.evaluatedAt
            )

            WeatherMetricsGridView(result: result)
        }
    }
}

/// 하단 내비게이션 컨트롤 바 (Liquid Glass 및 페이지 표시기 적용)
private struct DashboardBottomNavigationBar: View {
    let pages: [WeatherPageSelection]
    @Binding var selectedPage: WeatherPageSelection
    let isCurrentLocationActive: Bool
    let onTapCurrentLocation: () -> Void
    let onTapLocationsList: () -> Void

    var body: some View {
        HStack {
            Button(action: onTapCurrentLocation) {
                Image(systemName: isCurrentLocationActive ? "location.fill" : "location")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
            }
            .adaptiveGlassControlButtonStyle()
            .accessibilityLabel("나의 위치 날씨 보기")

            Spacer()

            if pages.count > 1 {
                HStack(spacing: 8) {
                    ForEach(pages, id: \.self) { page in
                        let isSelected = (page == selectedPage)
                        Button {
                            withAnimation(.snappy) {
                                selectedPage = page
                            }
                        } label: {
                            if page == .currentLocation {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.42))
                            } else {
                                Circle()
                                    .fill(Color.white.opacity(isSelected ? 1.0 : 0.38))
                                    .frame(width: 7, height: 7)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(page == .currentLocation ? "나의 위치 페이지" : "저장된 지역 페이지")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .adaptiveNavigationGlassCapsule()
            }

            Spacer()

            Button(action: onTapLocationsList) {
                Image(systemName: "list.bullet")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
            }
            .adaptiveGlassControlButtonStyle()
            .accessibilityLabel("지역 목록 및 검색 열기")
        }
        .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }
}

#Preview("메인 대시보드 (주간)") {
    WeatherDashboardView(viewModel: WeatherPreviewFixtures.makeDashboardViewModel())
}
