import SwiftUI

/// 여러 지역 간 좌우 페이지 전환과 하단 Liquid Glass 내비게이션 바를 제공하는 메인 날씨 화면
public struct WeatherDashboardView: View {
    @Bindable public var viewModel: WeatherAppViewModel

    public init(viewModel: WeatherAppViewModel) {
        self.viewModel = viewModel
    }

    private var activeResult: WeatherLoadResult? {
        viewModel.phase(for: viewModel.selectedPage).weatherResult
    }

    private var activeCondition: WeatherCondition? {
        activeResult?.freshness.visibleCurrentConditions?.condition
            ?? activeResult?.freshness.upcomingHourlyForecasts.first?.condition
    }

    public var body: some View {
        let pages = viewModel.orderedPages
        let selectedIndex = pages.firstIndex(of: viewModel.selectedPage) ?? 0

        GeometryReader { geometry in
            let viewportHeight = geometry.size.height + geometry.safeAreaInsets.bottom
            let safeTop = geometry.frame(in: .global).minY

            TabView(selection: $viewModel.selectedPage) {
                ForEach(Array(pages.enumerated()), id: \.element) { index, page in
                    LocationWeatherPageView(
                        page: page,
                        viewModel: viewModel,
                        bottomSafeAreaInset: geometry.safeAreaInsets.bottom,
                        safeTop: safeTop,
                        isWithinActiveWindow: abs(index - selectedIndex) <= 2,
                        isSelectedForAirQuality: index == selectedIndex
                    )
                    .frame(height: viewportHeight)
                    .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .background {
            WeatherBackdrop(
                condition: activeCondition,
                clock: viewModel.clock,
                isVisible: !viewModel.isLocationsSheetPresented && viewModel.dashboardDetailRequest == nil
            )
        }
        .overlay(alignment: .bottom) {
            DashboardBottomNavigationBar(
                pages: pages,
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
        .sheet(item: $viewModel.dashboardDetailRequest) { request in
            ForecastDetailView(request: request)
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
    private let bottomSafeAreaInset: CGFloat
    private let safeTop: CGFloat?
    private let isWithinActiveWindow: Bool
    private let isSelectedForAirQuality: Bool

    @Environment(\.openURL) private var openURL
    @State private var headerScroll = WeatherHeaderScrollState()
    @State private var compactHeaderHeight: CGFloat = 96
    @State private var compactHeaderTopInset: CGFloat = 0

    public init(
        page: WeatherPageSelection,
        viewModel: WeatherAppViewModel,
        bottomSafeAreaInset: CGFloat = 0,
        safeTop: CGFloat? = nil,
        isWithinActiveWindow: Bool = true,
        isSelectedForAirQuality: Bool = false
    ) {
        self.page = page
        self.viewModel = viewModel
        self.bottomSafeAreaInset = bottomSafeAreaInset
        self.safeTop = safeTop
        self.isWithinActiveWindow = isWithinActiveWindow
        self.isSelectedForAirQuality = isSelectedForAirQuality
    }

    private var phase: PageWeatherLoadPhase {
        viewModel.phase(for: page)
    }

    private var displayName: String {
        if page == .currentLocation {
            return viewModel.currentLocationContext?.displayName(for: viewModel.preferences.currentLocationNameStyle)
                ?? "나의 위치"
        }
        if let loc = viewModel.location(for: page) {
            return DomesticLocationCatalog.shortDisplayName(for: loc)
        }
        return "선택한 지역"
    }

    private var isReducedAccuracy: Bool {
        page == .currentLocation && (viewModel.currentLocationContext?.isReducedAccuracy ?? false)
    }

    public var body: some View {
        pageContent.onChange(of: isWithinActiveWindow) { _, isActive in
            if !isActive { headerScroll.reset() }
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        if !isWithinActiveWindow {
            Color.clear
                .ignoresSafeArea(.container, edges: .bottom)
        } else {
            let currentPhase = phase
            let currentResult = currentPhase.weatherResult
            let compactTop = compactHeaderTopInset + 12

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: WeatherLayoutTokens.cardSpacing) {
                    if case .locationError(let error, _) = currentPhase {
                        locationErrorBanner(error)
                    }

                    if let currentResult {
                        weatherContent(currentResult, compactTop: compactTop)
                    } else {
                        switch currentPhase {
                        case .idle where page == .currentLocation:
                            currentLocationPromptCard
                        case .idle, .loading:
                            loadingPlaceholderView
                        case .weatherError(let serviceError):
                            weatherFailureCard(serviceError)
                        case .loaded, .locationError:
                            EmptyView()
                        }
                    }
                }
                .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
                .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
                .padding(.top, 12)
                .padding(.bottom, 80 + bottomSafeAreaInset)
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: WeatherPageScrollSpace.viewport)
            .environment(\.usesTranslucentWeatherCards, true)
            .modifier(WeatherHeaderContentClip(state: headerScroll, top: compactTop + compactHeaderHeight + 5,
                                               hasWeather: currentResult != nil))
            .overlay(alignment: .top) {
                if let result = currentResult {
                    ScrollingWeatherHeader(
                        state: headerScroll,
                        locationName: displayName,
                        isCurrentLocation: page == .currentLocation,
                        isReducedAccuracy: isReducedAccuracy,
                        result: result,
                        compactTop: compactTop,
                        onHeightChange: { compactHeaderHeight = $0 },
                        onSelect: {
                            viewModel.dashboardDetailRequest = ForecastDetailRequest(
                                locationName: displayName,
                                initialDay: KMACalendar.startOfDayKST(for: result.freshness.evaluatedAt),
                                data: ForecastDetailData(result: result),
                                initialTopic: .conditions
                            )
                        }
                    )
                }
            }
            .refreshable {
                await viewModel.refreshPage(page, forceRefresh: true)
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                let pageTop = geometry.frame(in: .global).minY
                return max(0, (safeTop ?? pageTop) - pageTop)
            } action: { inset in
                if abs(compactHeaderTopInset - inset) > 0.5 {
                    compactHeaderTopInset = inset
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private func weatherContent(_ result: WeatherLoadResult, compactTop: CGFloat) -> some View {
        var content = WeatherPageContentStack(
            locationName: displayName,
            isCurrentLocation: page == .currentLocation,
            isReducedAccuracy: isReducedAccuracy,
            result: result
        )
        content.headerScroll = headerScroll
        content.compactTop = compactTop
        content.forecastPinLine = compactTop + compactHeaderHeight + 5
        content.presentDetail = { viewModel.dashboardDetailRequest = $0 }
        if let location = viewModel.location(for: page) {
            let current = page == .currentLocation ? viewModel.currentLocationContext : nil
            content.airQualityLocation = AirQualityLocation(location: location, coordinate: current?.coordinate,
                                                            administrativeName: current?.administrativeName)
            content.isSelectedForAirQuality = isSelectedForAirQuality
        }
        return content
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
                return "설정에서 기상청 API 인증키와 활용 권한을 확인해 주세요."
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
public struct WeatherPageContentStack: View {
    public let locationName: String
    public let isCurrentLocation: Bool
    public let isReducedAccuracy: Bool
    public let result: WeatherLoadResult
    var headerScroll: WeatherHeaderScrollState?
    var compactTop: CGFloat = 12
    var forecastPinLine: CGFloat?
    var presentDetail: ((ForecastDetailRequest) -> Void)?
    var airQualityLocation: AirQualityLocation?
    var isSelectedForAirQuality = false
    @State private var detailRequest: ForecastDetailRequest?
    @Environment(\.weatherPreferences) private var preferences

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
            hero

            Group {
                HourlyForecastStripView(
                    forecasts: result.freshness.upcomingHourlyForecasts,
                    referenceDate: result.freshness.evaluatedAt,
                    onSelect: { time in
                        openDetail(.conditions, date: time ?? result.freshness.evaluatedAt, time: time)
                    }
                )

                DailyForecastCardView(
                    forecasts: result.freshness.upcomingDailyForecasts,
                    currentTemperatureCelsius: result.freshness.visibleCurrentConditions?.temperatureCelsius,
                    referenceDate: result.freshness.evaluatedAt,
                    onSelectDate: { date in openDetail(.conditions, date: date) }
                )
            }
            .environment(\.weatherForecastPinLine, forecastPinLine)

            WeatherMetricsGridView(result: result) { topic, time in
                openDetail(topic, date: time ?? result.freshness.evaluatedAt, time: time)
            }

            if let airQualityLocation {
                AirQualityCard(target: airQualityLocation, title: locationName, isSelected: isSelectedForAirQuality)
                    .id(airQualityLocation.location.id)
            }
        }
        .environment(\.weatherCardTint, cardTint)
        .sheet(item: $detailRequest) { request in
            ForecastDetailView(request: request)
                .environment(\.weatherPreferences, preferences)
        }
    }

    private func openDetail(_ topic: ForecastDetailTopic, date: Date, time: Date? = nil) {
        let request = ForecastDetailRequest(
            locationName: locationName,
            initialDay: KMACalendar.startOfDayKST(for: date),
            data: ForecastDetailData(result: result),
            initialTopic: topic,
            initialTime: time
        )
        if let presentDetail {
            presentDetail(request)
        } else {
            detailRequest = request
        }
    }

    private var cardTint: Color {
        let condition = result.freshness.visibleCurrentConditions?.condition
            ?? result.freshness.upcomingHourlyForecasts.first?.condition
        switch condition?.representativeSummary {
        case .clear, .partlyCloudy:
            return Color(red: 0.16, green: 0.30, blue: 0.50)
        case .overcast, .snow, .snowFlurry:
            return Color(red: 0.27, green: 0.32, blue: 0.39)
        default:
            return Color(red: 0.17, green: 0.24, blue: 0.36)
        }
    }

    private var hero: some View {
        Button {
            openDetail(.conditions, date: result.freshness.evaluatedAt)
        } label: {
            WeatherHeroHeaderView(
                locationName: locationName,
                isCurrentLocation: isCurrentLocation,
                isReducedAccuracy: isReducedAccuracy,
                result: result
            )
            .environment(\.weatherHeroScroll, headerScroll.map {
                WeatherHeroScrollContext(state: $0, compactTop: compactTop)
            })
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("기상 상태 상세 열기")
        .accessibilityIdentifier("weather-metric-conditions")
        .modifier(ExpandedWeatherHeaderAccess(state: headerScroll))
    }
}

enum WeatherPageScrollSpace {
    static let viewport = "WeatherPageViewport"
}

struct WeatherHeaderMotion: Equatable {
    static let travel: CGFloat = 152
    static let restingGap: CGFloat = 44
    static let titleCompensation = travel - restingGap

    let progress: CGFloat
    let titleTop: CGFloat
    var isCompact: Bool { progress >= 0.90 }

    init(titleMinY: CGFloat, compactTop: CGFloat) {
        let restingTop = compactTop + Self.restingGap
        let raw = (restingTop - titleMinY) / Self.travel
        progress = min(1, max(0, raw))
        titleTop = max(compactTop, titleMinY + Self.titleCompensation * progress)
    }
}

@Observable
final class WeatherHeaderScrollState {
    private(set) var motion: WeatherHeaderMotion?
    private(set) var hasMeasuredTitle = false
    private(set) var isCompact = false
    private(set) var clipsContent = false

    func update(_ motion: WeatherHeaderMotion) {
        self.motion = motion
        if !hasMeasuredTitle { hasMeasuredTitle = true }
        if isCompact != motion.isCompact { isCompact = motion.isCompact }
        let clipsContent = motion.progress >= 1
        if self.clipsContent != clipsContent { self.clipsContent = clipsContent }
    }

    func reset() {
        motion = nil
        hasMeasuredTitle = false
        isCompact = false
        clipsContent = false
    }
}

struct WeatherHeroScrollContext {
    let state: WeatherHeaderScrollState
    let compactTop: CGFloat
}

extension EnvironmentValues {
    @Entry var weatherHeroScroll: WeatherHeroScrollContext? = nil
}

private struct ExpandedWeatherHeaderAccess: ViewModifier {
    let state: WeatherHeaderScrollState?

    func body(content: Content) -> some View {
        content.accessibilityHidden(state?.isCompact == true)
    }
}

private struct WeatherHeaderContentClip: ViewModifier {
    let state: WeatherHeaderScrollState
    let top: CGFloat
    let hasWeather: Bool

    func body(content: Content) -> some View {
        // Keep the ScrollView identity while clipping below the stationary header.
        content.clipShape(VisibleWeatherRegion(top: hasWeather && state.clipsContent ? top : 0))
    }
}

private struct VisibleWeatherRegion: Shape {
    let top: CGFloat

    func path(in rect: CGRect) -> Path {
        let inset = min(max(0, top), rect.height)
        return Path(CGRect(x: rect.minX, y: rect.minY + inset, width: rect.width, height: rect.height - inset))
    }
}

private struct ScrollingWeatherHeader: View {
    let state: WeatherHeaderScrollState
    let locationName: String
    let isCurrentLocation: Bool
    let isReducedAccuracy: Bool
    let result: WeatherLoadResult
    let compactTop: CGFloat
    let onHeightChange: (CGFloat) -> Void
    let onSelect: () -> Void

    @Environment(\.weatherPreferences) private var preferences
    var body: some View {
        let current = result.freshness.visibleCurrentConditions
        let condition = current?.condition ?? result.freshness.upcomingHourlyForecasts.first?.condition
        let conditionText = WeatherPresentationFormatter.conditionText(for: condition)
        let temperature = (current?.temperatureCelsius).map {
            WeatherPresentationFormatter.degreeText($0, unit: preferences.temperatureUnit)
        }
        let location = isCurrentLocation
            ? (isReducedAccuracy ? "나의 대략적 위치 " : "나의 위치 ") + locationName
            : locationName
        let accessibleTemperature = WeatherPresentationFormatter.accessibilityDegreeText(
            current?.temperatureCelsius, unit: preferences.temperatureUnit
        )
        return ScrollingWeatherHeaderLayer(
            state: state,
            title: WeatherHeroLocationTitle(locationName: locationName, isCurrentLocation: isCurrentLocation,
                                            isReducedAccuracy: isReducedAccuracy),
            conditionText: conditionText,
            temperature: temperature,
            accessibilitySummary: [location, accessibleTemperature, conditionText].joined(separator: ", "),
            compactTop: compactTop,
            onHeightChange: onHeightChange,
            onSelect: onSelect
        )
    }
}

private struct ScrollingWeatherHeaderLayer: View {
    let state: WeatherHeaderScrollState
    let title: WeatherHeroLocationTitle
    let conditionText: String
    let temperature: String?
    let accessibilitySummary: String
    let compactTop: CGFloat
    let onHeightChange: (CGFloat) -> Void
    let onSelect: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motion = state.motion
        let progress = motion?.progress ?? 0

        Button(action: onSelect) {
            VStack(spacing: 4) {
                title
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.20 * progress, anchor: .top)

                HStack(spacing: 8) {
                    if let temperature {
                        Text(temperature).monospacedDigit()
                        Capsule().fill(.white.opacity(0.65)).frame(width: 1, height: 15)
                            .accessibilityHidden(true)
                    }
                    Text(conditionText)
                }
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .foregroundStyle(.white.opacity(0.82))
                .opacity(max(0, (progress - 0.62) / 0.38))
                .offset(y: reduceMotion ? 0 : -7 * progress)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: WeatherLayoutTokens.maxReadableColumnWidth)
            .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { onHeightChange($0) }
        .offset(y: motion?.titleTop ?? compactTop)
        .opacity(motion == nil ? 0 : 1)
        .allowsHitTesting(motion?.isCompact == true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("기상 상태 상세 열기")
        .accessibilityIdentifier("weather-compact-header")
        .accessibilityHidden(motion?.isCompact != true)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// 하단 내비게이션 컨트롤 바 (Liquid Glass 및 페이지 표시기 적용)
private struct DashboardBottomNavigationBar: View {
    let pages: [WeatherPageSelection]
    @Binding var selectedPage: WeatherPageSelection
    let isCurrentLocationActive: Bool
    let onTapCurrentLocation: () -> Void
    let onTapLocationsList: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                controls
            }
        } else {
            controls
        }
    }

    private var controls: some View {
        HStack {
            Button(action: onTapCurrentLocation) {
                Image(systemName: isCurrentLocationActive ? "location.fill" : "location")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: WeatherLayoutTokens.controlsSize, height: WeatherLayoutTokens.controlsSize)
            }
            .adaptiveGlassControlButtonStyle()
            .accessibilityLabel("나의 위치 날씨 보기")

            Spacer()

            if pages.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(pages, id: \.self) { page in
                            let isSelected = (page == selectedPage)
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) {
                                    selectedPage = page
                                }
                            } label: {
                                Group {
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
                                .frame(width: 34, height: WeatherLayoutTokens.controlsSize)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(page == .currentLocation ? "나의 위치 페이지" : "저장된 지역 페이지")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(width: min(CGFloat(pages.count) * 34, 170), height: WeatherLayoutTokens.controlsSize)
                .padding(.horizontal, 6)
                .adaptiveNavigationGlassCapsule()
            }

            Spacer()

            Button(action: onTapLocationsList) {
                Image(systemName: "list.bullet")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: WeatherLayoutTokens.controlsSize, height: WeatherLayoutTokens.controlsSize)
            }
            .adaptiveGlassControlButtonStyle()
            .accessibilityLabel("지역 목록 및 검색 열기")
        }
        .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .environment(\.colorScheme, .dark)
    }
}

#Preview("메인 대시보드 (주간)") {
    WeatherDashboardView(viewModel: WeatherPreviewFixtures.makeDashboardViewModel())
}
