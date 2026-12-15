import SwiftUI

/// 국내 지역 검색, 현재 위치 제어, 즐겨찾기 추가·삭제·재정렬을 제공하는 지역 관리 화면
public struct LocationsManagementView: View {
    @Bindable public var viewModel: WeatherAppViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var searchQuery: String = ""
    @State private var completedQuery = ""
    @State private var searchResults: [WeatherLocation] = []
    @State private var searchCache: [String: [WeatherLocation]] = [:]
    @State private var previewCandidate: WeatherLocation?
    @State private var isSettingsPresented: Bool = false

    public init(viewModel: WeatherAppViewModel) {
        self.viewModel = viewModel
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var normalizedSearchQuery: String {
        searchQuery.precomposedStringWithCanonicalMapping.lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    searchResultsList
                } else {
                    savedLocationsList
                }
            }
            .navigationTitle("날씨")
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "국내 지역 검색 (예: 안양 평촌동)"
            )
            .task(id: normalizedSearchQuery) {
                await searchLocations(for: normalizedSearchQuery)
            }
            .toolbar {
                if !isSearching && !viewModel.favorites.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isSettingsPresented = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("단위 및 앱 설정")
                }

                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $isSettingsPresented) {
                WeatherSettingsView(viewModel: viewModel)
            }
            .sheet(item: $previewCandidate) { candidate in
                LocationSearchPreviewSheet(
                    location: candidate,
                    isAlreadyFavorite: viewModel.isFavorite(candidate.id),
                    viewModel: viewModel,
                    onAddAndOpen: {
                        viewModel.addFavorite(candidate, selectImmediately: true)
                        previewCandidate = nil
                        dismiss()
                    }
                )
                .environment(\.weatherPreferences, viewModel.preferences)
            }
        }
    }

    // MARK: - 저장된 지역 및 나의 위치 목록

    private static let cardRowInsets = EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)

    private var savedLocationsList: some View {
        List {
            Section {
                currentLocationRow
            } header: {
                Text("나의 위치")
            }

            Section {
                ForEach(viewModel.favorites) { location in
                    Button {
                        viewModel.selectedPage = .saved(location.id)
                        dismiss()
                    } label: {
                        SavedLocationCardRow(
                            title: DomesticLocationCatalog.shortDisplayName(for: location),
                            subtitle: location.midTermRegion?.landRegionName ?? "격자 (\(location.grid.nx), \(location.grid.ny))",
                            badge: nil,
                            result: viewModel.weatherResult(for: location)
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(Self.cardRowInsets)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                .onDelete { offsets in
                    viewModel.removeFavorites(atOffsets: offsets)
                }
                .onMove { source, destination in
                    viewModel.moveFavorites(fromOffsets: source, toOffset: destination)
                }
            } header: {
                HStack {
                    Text("즐겨찾기 지역")
                    Spacer()
                    Text("길게 눌러 순서 변경 · 밀어서 삭제")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private var currentLocationRow: some View {
        switch viewModel.permissionState {
        case .notDetermined:
            Button {
                Task {
                    await viewModel.activateAndSelectCurrentLocation()
                    if viewModel.permissionState == .authorized {
                        dismiss()
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "location.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("현재 위치 날씨 사용")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("탭하면 사용 중 위치 권한을 요청하고 현재 지역 날씨를 표시합니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }

        case .denied, .restricted:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "location.slash.fill")
                        .foregroundStyle(.secondary)
                    Text("위치 권한이 꺼져 있습니다")
                        .font(.subheadline.weight(.semibold))
                }
                Text("시스템 설정에서 위치 접근을 허용하거나 아래 즐겨찾기·검색으로 국내 지역을 선택하세요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Button("설정에서 위치 권한 변경") {
                        openURL(settingsURL)
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .padding(.vertical, 4)

        case .authorized:
            if let ctx = viewModel.currentLocationContext {
                Button {
                    Task {
                        await viewModel.activateAndSelectCurrentLocation()
                        dismiss()
                    }
                } label: {
                    SavedLocationCardRow(
                        title: ctx.displayName(for: viewModel.preferences.currentLocationNameStyle),
                        subtitle: ctx.isReducedAccuracy ? "나의 위치 · 대략적 위치" : "나의 위치",
                        badge: ctx.isReducedAccuracy ? "대략적 위치" : nil,
                        result: viewModel.phase(for: .currentLocation).weatherResult
                            ?? viewModel.weatherResult(for: ctx.location)
                    )
                }
                .buttonStyle(.plain)
                .listRowInsets(Self.cardRowInsets)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                Button {
                    Task {
                        await viewModel.activateAndSelectCurrentLocation()
                        dismiss()
                    }
                } label: {
                    Label("현재 위치 날씨 새로고침", systemImage: "location.fill")
                }
            }
        }
    }

    // MARK: - 국내 지역 검색 결과

    @MainActor
    private func searchLocations(for query: String) async {
        guard !query.isEmpty else { return }
        if let cached = searchCache[query] {
            searchResults = cached
            completedQuery = query
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(180))
        } catch {
            return
        }
        let work = Task.detached(priority: .userInitiated) { DomesticLocationCatalog.search(query: query) }
        let results = await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        guard !Task.isCancelled, query == normalizedSearchQuery else { return }
        if searchCache.count >= 24 { searchCache.removeAll(keepingCapacity: true) }
        searchCache[query] = results
        searchResults = results
        completedQuery = query
    }

    private var searchResultsList: some View {
        List {
            if completedQuery != normalizedSearchQuery {
                ProgressView("지역 검색 중")
            } else if searchResults.isEmpty {
                ContentUnavailableView.search(text: searchQuery)
            } else {
                Section {
                    ForEach(searchResults) { item in
                        Button {
                            previewCandidate = viewModel.favorites.first { $0.id == item.id } ?? item
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.displayName)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if let mid = item.midTermRegion {
                                        Text("\(mid.landRegionName) · 격자 (\(item.grid.nx), \(item.grid.ny))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if viewModel.isFavorite(item.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.blue)
                                        .accessibilityLabel("즐겨찾기에 추가됨")
                                } else {
                                    Image(systemName: "plus.circle")
                                        .foregroundStyle(.secondary)
                                        .accessibilityLabel("날씨 미리보기 및 추가")
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } footer: {
                    Link("행정구역 좌표 제공 · 기상청",
                         destination: URL(string: "https://data.kma.go.kr/community/board/detailBoard.do?bbrdTypeNo=4&bbrdNo=70342")!)
                }
            }
        }
        .listStyle(.plain)
    }
}

/// 즐겨찾기 목록의 Apple 날씨 스타일 요약 카드 행
private struct SavedLocationCardRow: View {
    let title: String
    let subtitle: String
    let badge: String?
    let result: WeatherLoadResult?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.weatherPreferences) private var preferences
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 42

    private var visibleCurrent: CurrentConditions? {
        result?.freshness.visibleCurrentConditions
    }

    private var condition: WeatherCondition? {
        visibleCurrent?.condition ?? result?.freshness.upcomingHourlyForecasts.first?.condition
    }

    private var today: DailyForecast? {
        guard let result else { return nil }
        let start = KMACalendar.startOfDayKST(for: result.freshness.evaluatedAt)
        return result.snapshot.daily.first(where: { $0.startOfDayKST == start })
            ?? result.freshness.upcomingDailyForecasts.first
    }

    private var rowTheme: WeatherSceneTheme {
        let ref = result?.freshness.evaluatedAt ?? Date()
        return WeatherSceneTheme.resolve(condition: condition, at: ref, colorScheme: colorScheme)
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let badge {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.2)))
                            .foregroundStyle(.white)
                    }
                }

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))

                Spacer(minLength: 10)

                Text(WeatherPresentationFormatter.conditionText(for: condition))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 6) {
                Text(WeatherPresentationFormatter.degreeText(visibleCurrent?.temperatureCelsius, unit: preferences.temperatureUnit))
                    .font(.system(size: temperatureSize, weight: .light))
                    .tracking(-1.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(.white)

                Spacer(minLength: 4)

                if let today {
                    Text("최고:\(WeatherPresentationFormatter.degreeText(today.maxTemperature?.valueCelsius, unit: preferences.temperatureUnit)) 최저:\(WeatherPresentationFormatter.degreeText(today.minTemperature?.valueCelsius, unit: preferences.temperatureUnit))")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .padding(16)
        .frame(minHeight: 104)
        .background(
            RoundedRectangle(cornerRadius: WeatherLayoutTokens.cardCornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: rowTheme.gradientStops,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .accessibilityElement(children: .combine)
    }
}

/// 검색 결과 선택 시 미리보기 및 즐겨찾기 추가를 수행하는 시트
private struct LocationSearchPreviewSheet: View {
    let location: WeatherLocation
    let isAlreadyFavorite: Bool
    let viewModel: WeatherAppViewModel
    let onAddAndOpen: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var loadedResult: WeatherLoadResult?
    @State private var failedError: WeatherServiceError?

    private var condition: WeatherCondition? {
        loadedResult?.freshness.visibleCurrentConditions?.condition
            ?? loadedResult?.freshness.upcomingHourlyForecasts.first?.condition
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                if let loadedResult {
                    previewContent(loadedResult)
                        .padding(.horizontal, WeatherLayoutTokens.horizontalMargin)
                        .padding(.bottom, 24)
                } else if failedError != nil {
                    ContentUnavailableView(
                        "날씨 정보를 불러오지 못했습니다",
                        systemImage: "wifi.exclamationmark",
                        description: Text("잠시 후 다시 시도해 주세요.")
                    )
                    .foregroundStyle(.white)
                    .padding(.top, 80)
                } else {
                    ProgressView()
                        .tint(.white)
                        .padding(.top, 120)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: loadedResult != nil || failedError != nil)
            .weatherCardBackdrop(WeatherBackdrop(condition: condition, clock: viewModel.clock))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") {
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isAlreadyFavorite ? "열기" : "추가") {
                        onAddAndOpen()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .task {
            do {
                let result = try await viewModel.fetchPreviewWeather(for: location)
                guard !Task.isCancelled else { return }
                loadedResult = result
            } catch let error as WeatherServiceError {
                guard !Task.isCancelled else { return }
                failedError = error
            } catch {
                guard !Task.isCancelled else { return }
                failedError = .temporaryServerFailure(statusCode: nil)
            }
        }
    }

    private func previewContent(_ result: WeatherLoadResult) -> some View {
        var content = WeatherPageContentStack(locationName: location.displayName, result: result)
        content.detailRepository = viewModel.repository
        content.detailClock = viewModel.clock
        return content
    }
}

#Preview("지역 목록 및 검색") {
    LocationsManagementView(viewModel: WeatherPreviewFixtures.makeDashboardViewModel())
}
