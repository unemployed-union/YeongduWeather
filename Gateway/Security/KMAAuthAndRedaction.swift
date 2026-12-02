import Foundation
import Security

/// 기상청 요청 시점에 읽는 인증키 공급자.
public protocol KMACredentialProviding: Sendable {
    func serviceKey() throws -> String
}

public enum KMACredentialError: Error, Equatable, Sendable {
    case missingServiceKey
    case emptyServiceKey
    case keychainLocked(status: OSStatus)
    case keychainFailure(status: OSStatus)

    public var diagnosticCode: String {
        switch self {
        case .missingServiceKey:
            return "MISSING_KEY"
        case .emptyServiceKey:
            return "EMPTY_KEY"
        case .keychainLocked(let status):
            return "KEYCHAIN_\(status)"
        case .keychainFailure(let status):
            return "KEYCHAIN_\(status)"
        }
    }

    public var diagnosticReason: String {
        switch self {
        case .missingServiceKey, .emptyServiceKey:
            return "등록된 기상청 API 인증키 없음"
        case .keychainLocked:
            return "기기 재부팅 후 최초 잠금 해제 이전 등 잠금 상태로 인증키 접근 대기"
        case .keychainFailure:
            return "키체인 인증키 조회 실패"
        }
    }
}

/// 프로세스 환경변수에서 기상청 `serviceKey`를 읽는 공급자.
/// 소스코드·번들·Git에는 어떠한 키도 저장하지 않는다.
public struct EnvironmentKMACredentialProvider: KMACredentialProviding {
    public let environmentVariableName: String
    private let environmentReader: @Sendable (String) -> String?

    public init(
        environmentVariableName: String = "KMA_SERVICE_KEY",
        environmentReader: @escaping @Sendable (String) -> String? = { ProcessInfo.processInfo.environment[$0] }
    ) {
        self.environmentVariableName = environmentVariableName
        self.environmentReader = environmentReader
    }

    public func serviceKey() throws -> String {
        guard let raw = environmentReader(environmentVariableName) else {
            throw KMACredentialError.missingServiceKey
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw KMACredentialError.emptyServiceKey
        }
        return trimmed
    }
}

/// 공공데이터포털 `serviceKey` 단일 URL 인코딩 유틸리티.
/// 이미 퍼센트 인코딩된 키(`%2B`, `%2F`, `%3D` 등 포함)는 재인코딩하지 않고,
/// 디코딩(원문 Base64) 키는 쿼리 안전 문자로 정확히 한 번만 인코딩한다.
public enum KMAKeyPercentEncoder {
    private static let queryValueAllowed: CharacterSet = {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return allowed
    }()

    public static func encodeOnce(_ key: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let decoded = trimmed.removingPercentEncoding ?? trimmed
        return decoded.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? ""
    }
}

/// 로그·오류 메시지에서 민감 정보(`serviceKey`, `authKey`, 토큰, 전체 쿼리)를 제거하는 마스킹 도구
public enum SensitiveDataRedactor {
    private static let sensitiveParamNames: Set<String> = [
        "servicekey",
        "authkey",
        "apikey",
        "api_key",
        "access_token",
        "token",
        "secret",
        "key",
        "password",
    ]

    /// 서버·클라이언트 추적 로그용 URL 요약 (`scheme://host/path`, 쿼리 전체 제거)
    public static func sanitizedEndpointSummary(for url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        components?.user = nil
        components?.password = nil
        return components?.string ?? url.path
    }

    /// URL 문자열에서 민감 쿼리 파라미터 값만 `[REDACTED]`로 치환한다.
    public static func redactURL(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return sanitizedEndpointSummary(for: url)
        }
        components.user = nil
        components.password = nil
        if let items = components.queryItems {
            components.queryItems = items.map { item in
                if sensitiveParamNames.contains(item.name.lowercased()) {
                    return URLQueryItem(name: item.name, value: "[REDACTED]")
                }
                return item
            }
        }
        // `URLComponents`가 `[REDACTED]`의 대괄호를 퍼센트 인코딩하므로 가독성 있게 복원
        return (components.string ?? sanitizedEndpointSummary(for: url))
            .replacingOccurrences(of: "%5BREDACTED%5D", with: "[REDACTED]")
    }

    /// 임의 문자열(로그·예외 메시지·헤더 설명)에서 키/토큰 패턴을 제거한다.
    public static func redactMessage(_ message: String, knownSecrets: [String] = []) -> String {
        var result = message

        for secret in knownSecrets where !secret.isEmpty {
            result = result.replacingOccurrences(of: secret, with: "[REDACTED]")
            if let decoded = secret.removingPercentEncoding, !decoded.isEmpty {
                result = result.replacingOccurrences(of: decoded, with: "[REDACTED]")
            }
            let encoded = KMAKeyPercentEncoder.encodeOnce(secret)
            if !encoded.isEmpty {
                result = result.replacingOccurrences(of: encoded, with: "[REDACTED]")
            }
        }

        let patterns = [
            "(?i)(serviceKey|authKey|apiKey|api_key|access_token|token|secret|password)=([^&\\s\"']+)",
            "(?i)(Bearer|Basic)\\s+[A-Za-z0-9._~+/=-]+",
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                if pattern.contains("Bearer|Basic") {
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1 [REDACTED]")
                } else {
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1=[REDACTED]")
                }
            }
        }

        return result
    }
}

/// 앱과 Widget Extension이 Keychain Sharing 그룹(`$(AppIdentifierPrefix)xyz.yeongdu.yeongduweather`)으로 공유하는 인증키 저장소.
/// 첫 잠금 해제 이후 잠금 상태에서도 백그라운드 작업과 위젯이 접근할 수 있도록 `AfterFirstUnlockThisDeviceOnly`를 사용한다.
struct KMAKeychainStore: KMACredentialProviding {
    enum StoreError: Error, Equatable {
        case unavailable(status: OSStatus)
        case unverifiedKey
    }

    private let service: String

    init(service: String = "xyz.yeongdu.yeongduweather.kma") {
        self.service = service
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "public-data-portal",
            kSecAttrSynchronizable as String: false,
        ]
    }

    func serviceKey() throws -> String {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data,
                  let key = String(data: data, encoding: .utf8),
                  !key.isEmpty else {
                throw KMACredentialError.emptyServiceKey
            }
            return key
        case errSecItemNotFound:
            throw KMACredentialError.missingServiceKey
        case errSecInteractionNotAllowed:
            throw KMACredentialError.keychainLocked(status: status)
        default:
            throw KMACredentialError.keychainFailure(status: status)
        }
    }

    /// 기존 저장된 인증키의 접근성이 `AfterFirstUnlockThisDeviceOnly`가 아닌 경우에만 안전하게 마이그레이션한다.
    /// 이미 정책이 일치하거나 항목이 없으면 아무 변경도 수행하지 않는다.
    @discardableResult
    func migrateAccessibilityIfNeeded() -> Bool {
        var attrQuery = query
        attrQuery[kSecReturnAttributes as String] = true
        attrQuery[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(attrQuery as CFDictionary, &result)
        guard status == errSecSuccess,
              let attrs = result as? [String: Any] else {
            return false
        }

        let targetAccessible = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        if let currentAccessible = attrs[kSecAttrAccessible as String] as? String,
           currentAccessible == targetAccessible {
            return false
        }

        let updateAttrs: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        return SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary) == errSecSuccess
    }

    func save(_ candidate: CandidateKMACredential, validatedBy report: KMAConnectionReport) throws {
        guard report.statuses[.short] == .connected else { throw StoreError.unverifiedKey }
        try saveValidatedPortalKey(candidate)
    }

    func saveValidatedPortalKey(_ candidate: CandidateKMACredential) throws {
        let data = Data(candidate.value.utf8)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw StoreError.unavailable(status: status) }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw StoreError.unavailable(status: addStatus) }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StoreError.unavailable(status: status)
        }
    }
}

struct CandidateKMACredential: KMACredentialProviding {
    let value: String

    init(_ input: String) throws {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let decoded = trimmed.removingPercentEncoding ?? trimmed
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=_-")
        guard !decoded.isEmpty, decoded.utf8.count <= 512,
              decoded.unicodeScalars.allSatisfy(allowed.contains) else {
            throw KMACredentialError.emptyServiceKey
        }
        value = decoded
    }

    func serviceKey() throws -> String { value }
}

/// 위젯에는 Keychain 인증키 대신 등록 여부만 전달한다.
enum KMAWidgetSetup {
    static let flag = "kma-key-configured-v1"

    static func isConfigured(appGroupIdentifier: String?) -> Bool {
        guard let appGroupIdentifier else { return false }
        return UserDefaults(suiteName: appGroupIdentifier)?.bool(forKey: flag) ?? false
    }

}
