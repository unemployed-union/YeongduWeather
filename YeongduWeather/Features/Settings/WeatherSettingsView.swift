import SwiftUI

/// 온도·풍속 단위, 위치 권한 상태, 백그라운드 갱신 및 캐시 관리를 제공하는 설정 화면
public struct WeatherSettingsView: View {
    @Bindable public var viewModel: WeatherAppViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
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

                    HStack {
                        Text("데이터 모드")
                        Spacer()
                        Text(isUsingMockFixtures ? "Mock 픽스처 (API 키 미설정)" : "공개 게이트웨이")
                            .foregroundStyle(.secondary)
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

    private var isUsingMockFixtures: Bool {
        if case .mockFixtures = WeatherServiceFactory.defaultConfiguration() {
            return true
        }
        return false
    }
}

#Preview("설정 화면") {
    WeatherSettingsView(viewModel: WeatherPreviewFixtures.makeDashboardViewModel())
}
