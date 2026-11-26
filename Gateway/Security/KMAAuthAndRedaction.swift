import Foundation

/// 게이트웨이 런타임 인증 키 공급 프로토콜.
/// Phase 1 아키텍처에 따라 배포용 앱·위젯에는 키를 포함하지 않으며,
/// 서버/로컬 게이트웨이 프로세스에서만 환경변수 또는 비밀 저장소에서 읽는다.
public protocol KMACredentialProviding: Sendable {
    func serviceKey() throws -> String
}

public enum KMACredentialError: Error, Equatable, Sendable {
    case missingServiceKey
    case emptyServiceKey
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
        if isAlreadyPercentEncoded(trimmed) {
            return trimmed
        }
        return trimmed.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? trimmed
    }

    private static func isAlreadyPercentEncoded(_ value: String) -> Bool {
        guard value.contains("%") else { return false }
        guard let decoded = value.removingPercentEncoding else { return false }
        return decoded != value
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
