import SwiftUI

@MainActor @Observable
final class AirKoreaSettings {
    var configuration = AirKoreaConfiguration.load() {
        didSet {
            configuration.save()
            if oldValue.keySource != configuration.keySource { connection = nil }
        }
    }
    private(set) var revision = 0
    private(set) var connection: Connection?
    private(set) var isChecking = false

    struct Connection {
        let stations: AirKoreaIssue?
        let observations: AirKoreaIssue?
        var succeeded: Bool { stations == nil && observations == nil }
    }

    func check(candidate input: String? = nil) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let source = configuration.keySource
        let candidate: CandidateKMACredential?
        if let input {
            guard let parsed = try? CandidateKMACredential(input) else {
                connection = Connection(stations: .missingKey, observations: .missingKey)
                return
            }
            candidate = parsed
        } else {
            candidate = nil
        }
        let credentials: any KMACredentialProviding = candidate.map { $0 as any KMACredentialProviding }
            ?? source.credential
        let provider = AirKoreaProvider(credentials: credentials)
        async let stations = Self.check { try await provider.verifyStations() }
        async let observations = Self.check { try await provider.verifyObservations() }
        let report = await Connection(stations: stations, observations: observations)
        guard configuration.keySource == source, !Task.isCancelled else { return }
        if let candidate, report.succeeded, source == .separate {
            do {
                try source.credential.saveValidatedPortalKey(candidate)
            } catch {
                connection = Connection(stations: .unavailable, observations: .unavailable)
                return
            }
        }
        connection = report
        if report.succeeded {
            await AirKoreaRepository.shared.resetFailures(for: source)
            revision += 1
        }
    }

    nonisolated private static func check(_ operation: @Sendable () async throws -> Void) async -> AirKoreaIssue? {
        do {
            try await operation()
            return nil
        } catch KMAUpstreamError.noData {
            // The authenticated endpoint accepted the request, but has no matching rows.
            return nil
        } catch {
            return AirKoreaIssue(error)
        }
    }
}

extension EnvironmentValues {
    @Entry var airKoreaSettings: AirKoreaSettings? = nil
}

struct AirKoreaSettingsView: View {
    @Bindable var settings: AirKoreaSettings
    @State private var key = ""

    var body: some View {
        Form {
            Section {
                Toggle("미세먼지 정보", isOn: $settings.configuration.enabled)
                Picker("인증키", selection: $settings.configuration.keySource) {
                    ForEach(AirKoreaKeySource.allCases) { source in Text(source.title).tag(source) }
                }
                if settings.configuration.keySource == .separate {
                    SecureField("별도 인증키 입력", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("air-korea-key")
                }
            } footer: {
                Text("대기오염정보와 측정소정보를 모두 활용 신청해야 합니다. 승인된 기존 키를 재사용할 수 있습니다.")
            }
            Section("연결 확인") {
                Button(key.isEmpty || settings.configuration.keySource == .shared ? "연결 확인" : "확인하고 인증키 저장") {
                    let candidate = settings.configuration.keySource == .separate && !key.isEmpty ? key : nil
                    Task {
                        await settings.check(candidate: candidate)
                        if settings.connection?.succeeded == true { key = "" }
                    }
                }
                if let connection = settings.connection {
                    status("측정소정보", issue: connection.stations)
                    status("대기오염정보", issue: connection.observations)
                }
            }
            .disabled(settings.isChecking)
            if settings.isChecking { ProgressView("활용 승인 확인 중") }
            Section("활용 신청") {
                Link("에어코리아 대기오염정보", destination: URL(string: "https://www.data.go.kr/data/15073861/openapi.do")!)
                Link("에어코리아 측정소정보", destination: URL(string: "https://www.data.go.kr/data/15073877/openapi.do")!)
            }
        }
        .navigationTitle("에어코리아")
    }

    private func status(_ service: String, issue: AirKoreaIssue?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(service)
            Text(issue?.message ?? "연결 확인됨")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
