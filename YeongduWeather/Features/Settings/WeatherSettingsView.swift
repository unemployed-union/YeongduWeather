import SwiftUI

/// 온도·풍속 단위, 위치 권한 상태, 백그라운드 갱신 및 캐시 관리를 제공하는 설정 화면
public struct WeatherSettingsView: View {
    @Bindable public var viewModel: WeatherAppViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.kmaSettings) private var kmaSettings
    @Environment(\.airKoreaSettings) private var airSettings
    @State private var didClearCaches = false

    public init(viewModel: WeatherAppViewModel) {
        self.viewModel = viewModel
    }

    private var temperatureUnitBinding: Binding<TemperatureUnit> {
        Binding(
            get: { viewModel.preferences.temperatureUnit },
            set: { viewModel.updateTemperatureUnit($0) }
        )
    }

    private var windSpeedUnitBinding: Binding<WindSpeedUnit> {
        Binding(
            get: { viewModel.preferences.windSpeedUnit },
            set: { viewModel.updateWindSpeedUnit($0) }
        )
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("온도 단위", selection: temperatureUnitBinding) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.displayName).tag(unit)
                        }
                    }

                    Picker("풍속 단위", selection: windSpeedUnitBinding) {
                        ForEach(WindSpeedUnit.allCases) { unit in
                            Text(unit.displayName).tag(unit)
                        }
                    }
                } header: {
                    Text("단위")
                } footer: {
                    Text("설정한 온도 단위는 앱과 홈·잠금 화면 위젯에 공통 적용됩니다.")
                }

                Section {
                    NavigationLink {
                        currentLocationNameOptions
                    } label: {
                        LabeledContent("지역명 표시", value: viewModel.preferences.currentLocationNameStyle?.title ?? "기존 표시")
                    }
                    .accessibilityIdentifier("current-location-name-setting")

                    HStack {
                        Text("위치 권한 상태")
                        Spacer()
                        Text(permissionLabel)
                            .foregroundStyle(.secondary)
                    }

                    if viewModel.isCurrentLocationPageEnabled {
                        Button("현재 위치 페이지 끄기", role: .destructive) {
                            viewModel.disableCurrentLocationPage()
                        }
                    } else {
                        Button("현재 위치 날씨 켜기") {
                            Task { await viewModel.activateAndSelectCurrentLocation() }
                        }
                    }

                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        Button("시스템 설정에서 위치 권한 변경") {
                            openURL(settingsURL)
                        }
                    }
                } header: {
                    Text("위치")
                }

                Section {
                    HStack {
                        Text("데이터 출처")
                        Spacer()
                        Text("대한민국 기상청")
                            .foregroundStyle(.secondary)
                    }

                    if let kmaSettings {
                        NavigationLink {
                            KMASetupView(settings: kmaSettings, isOnboarding: false)
                        } label: {
                            Label("기상청 API", systemImage: "key")
                        }
                        NavigationLink {
                            KMAWarningsView()
                        } label: {
                            Label("전국 기상특보 발표 목록", systemImage: "exclamationmark.triangle")
                        }
                    }

                    if let airSettings {
                        NavigationLink {
                            AirKoreaSettingsView(settings: airSettings)
                        } label: {
                            Label("에어코리아", systemImage: "aqi.medium")
                        }
                    }

                    Button {
                        Task {
                            await viewModel.clearCachedSnapshotsAndReload()
                            didClearCaches = true
                        }
                    } label: {
                        HStack {
                            Text("저장된 날씨 캐시 비우기")
                            Spacer()
                            if didClearCaches {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                } header: {
                    Text("데이터 및 캐시")
                } footer: {
                    Text("기상청 API 호출량 보호를 위해 발표 주기에 맞춰 캐시하며, 오프라인 시에는 마지막 정상 데이터를 유지합니다. iOS 시스템 정책에 따라 백그라운드 및 위젯 갱신 주기는 기기 상태에 따라 유동적으로 실행됩니다.")
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private var currentLocationNameOptions: some View {
        List(CurrentLocationNameStyle.allCases) { style in
            let selected = viewModel.preferences.currentLocationNameStyle == style
            Button {
                viewModel.updateCurrentLocationNameStyle(style)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(style.title).foregroundStyle(.primary)
                        if let context = viewModel.currentLocationContext {
                            Text(context.displayName(for: style))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("current-location-name-\(style.rawValue)")
        }
        .navigationTitle("현재 위치 지역명")
    }

    private var permissionLabel: String {
        switch viewModel.permissionState {
        case .notDetermined:
            return "요청 전"
        case .authorized:
            return viewModel.currentLocationContext?.isReducedAccuracy == true ? "허용됨 (대략적 위치)" : "허용됨"
        case .denied:
            return "거부됨"
        case .restricted:
            return "제한됨"
        }
    }


}

#Preview("설정 화면") {
    WeatherSettingsView(viewModel: WeatherPreviewFixtures.makeDashboardViewModel())
}

extension EnvironmentValues {
    @Entry var kmaSettings: KMASettingsModel? = nil
}

// MARK: - KMA 인증키 설정 상태 모델

@MainActor
@Observable
final class KMASettingsModel {
    private let keychain: KMAKeychainStore
    private let defaults: UserDefaults
    private let appGroupIdentifier: String?
    private let widgetReloader: any WidgetReloadNotifying
    private let reportKey = "kma-connection-report-v1"

    private(set) var hasKey = false
    private(set) var keychainUnavailable = false
    private(set) var report: KMAConnectionReport?
    private(set) var revision = 0

    init(
        keychain: KMAKeychainStore = KMAKeychainStore(),
        defaults: UserDefaults = .standard,
        appGroupIdentifier: String? = WeatherSnapshotStore.defaultAppGroupIdentifier,
        widgetReloader: any WidgetReloadNotifying = SystemWidgetReloadNotifier()
    ) {
        self.keychain = keychain
        self.defaults = defaults
        self.appGroupIdentifier = appGroupIdentifier
        self.widgetReloader = widgetReloader

        reloadKeychainState()
        if hasKey, let data = defaults.data(forKey: reportKey) {
            report = (try? KMAJSONCoding.makeDecoder().decode(KMAConnectionReport.self, from: data))
                ?? (try? JSONDecoder().decode(KMAConnectionReport.self, from: data))
        }
    }

    func reloadKeychainState() {
        do {
            _ = try keychain.serviceKey()
            _ = keychain.migrateAccessibilityIfNeeded()
            hasKey = true
            keychainUnavailable = false
        } catch KMACredentialError.missingServiceKey, KMACredentialError.emptyServiceKey {
            hasKey = false
            keychainUnavailable = false
        } catch {
            keychainUnavailable = true
            return
        }
        publishWidgetState()
    }

    func currentKey() throws -> String {
        try keychain.serviceKey()
    }

    func save(candidate: CandidateKMACredential, report: KMAConnectionReport) throws {
        try keychain.save(candidate, validatedBy: report)
        hasKey = true
        keychainUnavailable = false
        storeReport(report)
        revision += 1
        publishWidgetState(forceReload: true)
    }

    func storeReport(_ report: KMAConnectionReport) {
        self.report = report
        defaults.set(try? KMAJSONCoding.makeEncoder().encode(report), forKey: reportKey)
    }

    func delete() throws {
        try keychain.delete()
        hasKey = false
        report = nil
        defaults.removeObject(forKey: reportKey)
        revision += 1
        publishWidgetState(forceReload: true)
    }

    private func publishWidgetState(forceReload: Bool = false) {
        guard let appGroupIdentifier,
              let shared = UserDefaults(suiteName: appGroupIdentifier) else { return }
        let changed = shared.bool(forKey: KMAWidgetSetup.flag) != hasKey
        if changed { shared.set(hasKey, forKey: KMAWidgetSetup.flag) }
        if changed || forceReload { widgetReloader.notifyWeatherWidgetsNeedsReload() }
    }
}

struct KMASetupView: View {
    let settings: KMASettingsModel
    let isOnboarding: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var input = ""
    @State private var isVisible = false
    @State private var showsRegisteredKey = false
    @State private var registeredKey: String?
    @State private var checkedCandidate: CandidateKMACredential?
    @State private var candidateReport: KMAConnectionReport?
    @State private var errorMessage: String?
    @State private var isChecking = false
    @State private var confirmsDelete = false
    @State private var showsKeyHelp = false
    @State private var refreshDiagnostics = WeatherRefreshDiagnosticsStore.shared.load()

    private var canSave: Bool {
        !settings.keychainUnavailable && !isChecking && checkedCandidate != nil
            && candidateReport?.statuses[.short] == .connected
    }

    var body: some View {
        Form {
            if settings.hasKey {
                Section("등록된 인증키") {
                    Text(showsRegisteredKey ? registeredKey ?? "" : "••••••••••••")
                        .font(.callout.monospaced())
                        .privacySensitive()
                        .accessibilityLabel(showsRegisteredKey ? "등록된 인증키 표시됨" : "등록된 인증키 숨김")
                    Button(showsRegisteredKey ? "등록된 키 숨기기" : "등록된 키 표시",
                           systemImage: showsRegisteredKey ? "eye.slash" : "eye") {
                        if showsRegisteredKey {
                            hideRegisteredKey()
                        } else {
                            do {
                                registeredKey = try settings.currentKey()
                                showsRegisteredKey = true
                            } catch {
                                errorMessage = "키체인에서 등록된 인증키를 읽을 수 없습니다."
                            }
                        }
                    }
                    Button("등록된 키 연결 테스트") { startCheck(useSavedKey: true) }
                        .disabled(isChecking || settings.keychainUnavailable)
                    Button("인증키 삭제", role: .destructive) { confirmsDelete = true }
                        .disabled(isChecking || settings.keychainUnavailable)
                }
            }

            Section {
                HStack(spacing: 6) {
                    Group {
                        if isVisible {
                            TextField("일반 인증키 입력", text: $input)
                        } else {
                            SecureField("일반 인증키 입력", text: $input)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()

                    Button {
                        isVisible.toggle()
                    } label: {
                        Image(systemName: isVisible ? "eye.slash" : "eye")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(isVisible ? "입력된 키 숨기기" : "입력된 키 표시")
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 6))
            } header: {
                Text(settings.hasKey ? "새 인증키" : "공공데이터포털 인증키")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    PasteButton(payloadType: String.self) { values in
                        if let first = values.first { input = first }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)

                    Text("일반 인증키로 대한민국 기상청 날씨를 가져옵니다.")
                }
            }
            .disabled(isChecking || settings.keychainUnavailable)

            Section {
                Button {
                    if canSave {
                        save()
                    } else {
                        startCheck(useSavedKey: false)
                    }
                } label: {
                    HStack {
                        if isChecking {
                            ProgressView()
                        }
                        Text(primaryActionTitle)
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isChecking || settings.keychainUnavailable
                    || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if settings.keychainUnavailable {
                Section {
                    Text("키체인에 접근할 수 없습니다. 기기를 잠금 해제한 뒤 다시 시도해 주세요.")
                    Button("키체인 다시 확인") { settings.reloadKeychainState() }
                }
            }
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }

            if !isOnboarding || candidateReport != nil {
                Section(candidateReport != nil ? "입력한 키의 연결 상태" : "API 연결 상태") {
                    ForEach(KMAPortalAPI.allCases) { api in
                        let status: KMAConnectionStatus = isChecking ? .checking
                            : (candidateReport ?? settings.report)?.statuses[api] ?? .unset
                        LabeledContent(api.title, value: status.title)
                    }
                    if let report = candidateReport ?? settings.report {
                        LabeledContent(
                            "마지막 연결 테스트",
                            value: formatDiagnosticTimestamp(report.checkedAt)
                        )
                    }
                }
            }

            if !isOnboarding {
                Section {
                    LabeledContent(
                        "마지막 API 요청 성공",
                        value: refreshDiagnostics.lastAPISuccessAt.map(formatDiagnosticTimestamp) ?? "기록 없음"
                    )
                    LabeledContent(
                        "최근 갱신 주체",
                        value: refreshDiagnostics.lastAPISuccessActor?.rawValue ?? "기록 없음"
                    )
                    LabeledContent(
                        "마지막 공유 캐시 갱신",
                        value: refreshDiagnostics.lastSharedCacheUpdatedAt.map(formatDiagnosticTimestamp) ?? "기록 없음"
                    )
                    LabeledContent(
                        "마지막 백그라운드 실행",
                        value: refreshDiagnostics.lastBackgroundTaskExecutedAt.map(formatDiagnosticTimestamp) ?? "기록 없음"
                    )
                    if let bgSuccessAt = refreshDiagnostics.lastBackgroundTaskAPISuccessAt {
                        LabeledContent(
                            "마지막 백그라운드 API 성공",
                            value: formatDiagnosticTimestamp(bgSuccessAt)
                        )
                    }
                    LabeledContent(
                        "마지막 위젯 Timeline 생성",
                        value: refreshDiagnostics.lastWidgetTimelineGeneratedAt.map(formatDiagnosticTimestamp) ?? "기록 없음"
                    )
                    if let widgetSuccessAt = refreshDiagnostics.lastWidgetAPISuccessAt {
                        LabeledContent(
                            "마지막 위젯 API 성공",
                            value: formatDiagnosticTimestamp(widgetSuccessAt)
                        )
                    }
                    LabeledContent(
                        "백그라운드 작업 예약",
                        value: backgroundScheduleSummary
                    )
                    LabeledContent(
                        "다음 백그라운드 요청 시각",
                        value: refreshDiagnostics.nextRequestedBackgroundRefreshAt.map(formatDiagnosticTimestamp) ?? "예약 없음"
                    )
                    LabeledContent(
                        "다음 위젯 갱신 요청 시각",
                        value: refreshDiagnostics.nextRequestedWidgetReloadAt.map(formatDiagnosticTimestamp) ?? "예약 없음"
                    )
                    LabeledContent(
                        "최근 오류",
                        value: lastFailureSummary
                    )

                    Button("갱신 상태 새로고침") {
                        refreshDiagnostics = WeatherRefreshDiagnosticsStore.shared.load()
                    }
                } header: {
                    Text("백그라운드 및 위젯 갱신 상태")
                } footer: {
                    Text("다음 갱신 요청 시각은 iOS에 전달되는 가장 이른 요청 시각이며 실제 실행이 보장되는 시각이 아닙니다. 단순 위젯 Timeline 생성이나 기존 캐시 조회는 실제 API 갱신 성공으로 기록하지 않습니다.")
                }
            }

            Section {
                DisclosureGroup("인증키 발급 방법", isExpanded: $showsKeyHelp) {
                    Text("공공데이터포털에 로그인해 단기예보 활용을 신청한 뒤, 마이페이지의 오픈API 활용신청 현황에서 일반 인증키를 복사하세요.")
                        .foregroundStyle(.secondary)
                    ForEach(KMAPortalAPI.allCases) { api in
                        Link(api.title + (api == .short ? " 활용신청 (필수)" : " 활용신청 (선택)"),
                             destination: api.portalURL)
                    }
                }
            }
        }
        .navigationTitle(isOnboarding ? "날씨 데이터 설정" : "기상청 API")
        .navigationBarTitleDisplayMode(isOnboarding ? .large : .inline)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: input) { _, _ in
            checkedCandidate = nil
            candidateReport = nil
            errorMessage = nil
        }
        .onAppear {
            refreshDiagnostics = WeatherRefreshDiagnosticsStore.shared.load()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshDiagnostics = WeatherRefreshDiagnosticsStore.shared.load()
            } else {
                isVisible = false
                hideRegisteredKey()
            }
        }
        .confirmationDialog("등록한 API 인증키를 삭제할까요?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("인증키 삭제", role: .destructive) {
                do { try settings.delete() }
                catch { errorMessage = "키체인에서 인증키를 삭제할 수 없습니다." }
            }
        }
    }

    private var primaryActionTitle: String {
        if isChecking { return "연결 확인 중" }
        if canSave { return isOnboarding ? "저장 및 시작하기" : "검증된 키로 변경" }
        return "연결 테스트"
    }

    private var backgroundScheduleSummary: String {
        guard let succeeded = refreshDiagnostics.lastBackgroundScheduleSucceeded else {
            return "기록 없음"
        }
        if succeeded {
            return "성공"
        }
        if let code = refreshDiagnostics.lastBackgroundScheduleErrorCode {
            return "실패 (\(code))"
        }
        return "실패"
    }

    private var lastFailureSummary: String {
        guard let failure = refreshDiagnostics.lastFailure else {
            return "없음"
        }
        return "[\(failure.actor.rawValue)] \(failure.code) · \(failure.reason) (\(formatDiagnosticTimestamp(failure.occurredAt)))"
    }

    private func formatDiagnosticTimestamp(_ date: Date) -> String {
        WeatherPresentationFormatter.timestampKST(for: date)
    }

    private func hideRegisteredKey() {
        showsRegisteredKey = false
        registeredKey = nil
    }

    private func startCheck(useSavedKey: Bool) {
        guard !isChecking else { return }
        let candidate: CandidateKMACredential
        do {
            candidate = try CandidateKMACredential(useSavedKey ? settings.currentKey() : input)
        } catch {
            errorMessage = useSavedKey ? "등록된 키를 읽을 수 없습니다." : "공공데이터포털의 일반 인증키를 입력해 주세요."
            return
        }

        checkedCandidate = nil
        candidateReport = nil
        errorMessage = nil
        isChecking = true
        let client = KMAUpstreamClient(credentialProvider: candidate, transport: URLSessionKMATransport())
        Task {
            let report = await KMAConnectionValidator(client: client).check(at: Date())
            if useSavedKey {
                settings.storeReport(report)
            } else {
                checkedCandidate = candidate
                candidateReport = report
            }
            isChecking = false
        }
    }

    private func save() {
        guard canSave, let checkedCandidate, let candidateReport,
              (try? CandidateKMACredential(input).value) == checkedCandidate.value else { return }
        do {
            try settings.save(candidate: checkedCandidate, report: candidateReport)
            input = ""
            isVisible = false
            hideRegisteredKey()
        } catch {
            errorMessage = "키체인에 인증키를 저장할 수 없습니다."
        }
    }
}

private struct KMAWarningsView: View {
    @State private var state = KMAWarningsState()

    var body: some View {
        KMAWarningsContent(state: state)
            .navigationTitle("전국 기상특보 발표 목록")
            .navigationBarTitleDisplayMode(.inline)
            .task { await state.loadIfNeeded() }
    }
}

struct KMAWarningsContent: View {
    let state: KMAWarningsState

    var body: some View {
        List {
            Section {
                Text("최근 발표된 전국 기상특보 통보문입니다. 현재 발효 현황은 기상청에서 확인할 수 있습니다.")
                Link("기상청 특보 발효 현황",
                     destination: URL(string: "https://www.weather.go.kr/w/weather/warning/status.do")!)
                if let date = state.updatedAt {
                    LabeledContent("마지막 조회", value: WeatherPresentationFormatter.timestampKST(for: date))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if state.status == .checking {
                ProgressView("발표 목록 불러오는 중")
            } else if state.status != .connected && state.status != .unset {
                Label(state.status.title, systemImage: "exclamationmark.circle")
            } else if state.status == .connected && state.bulletins.isEmpty {
                Text("조회 기간에 발표된 통보문이 없습니다.")
            }
            ForEach(state.bulletins) { bulletin in
                VStack(alignment: .leading, spacing: 4) {
                    Text(bulletin.title.value)
                    Text("발표 \(bulletin.tmFc.value) KST")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .refreshable { await state.reload() }
    }
}

// MARK: - 기상특보 조회 상태 모델

@MainActor @Observable
final class KMAWarningsState {
    private let fetchBulletins: @Sendable (Date) async throws -> [KMAWarningBulletin]
    private let clock: any WeatherClock

    private(set) var bulletins: [KMAWarningBulletin] = []
    private(set) var status = KMAConnectionStatus.unset
    private(set) var updatedAt: Date?

    init(
        fetchBulletins: (@Sendable (Date) async throws -> [KMAWarningBulletin])? = nil,
        clock: any WeatherClock = SystemWeatherClock()
    ) {
        self.clock = clock
        self.fetchBulletins = fetchBulletins ?? { date in
            let client = KMAUpstreamClient(credentialProvider: KMAKeychainStore(), transport: URLSessionKMATransport())
            return try await client.fetchWarningBulletins(at: date)
        }
    }

    func loadIfNeeded() async {
        if status == .unset { await reload() }
    }

    func reload() async {
        guard status != .checking else { return }
        let previousStatus = status
        status = .checking
        do {
            let results = try await fetchBulletins(clock.now)
            try Task.checkCancellation()
            finish(with: results)
        } catch KMAUpstreamError.noData {
            if Task.isCancelled { status = previousStatus }
            else { finish(with: []) }
        } catch {
            status = Task.isCancelled ? previousStatus : KMAConnectionStatus(error: error)
        }
    }

    private func finish(with results: [KMAWarningBulletin]) {
        bulletins = results
        updatedAt = clock.now
        status = .connected
    }
}
