import Foundation

/// 기상청 상위 API 응답 오류 분류
public enum KMAUpstreamError: Error, Equatable, Sendable {
    case noData
    case rateLimited(retryAfterSeconds: Int?)
    case authOrConfigurationFailure(code: String, message: String)
    case unsupportedOrInvalidParameter(code: String, message: String)
    case temporaryUpstreamFailure(code: String, message: String)
    case networkUnavailable(String)
    case timeout
    case truncatedPagination(expectedTotal: Int, actualCount: Int)
    case metadataMismatch(String)
    case decodingFailed(String)

    public var failureKind: WeatherFailureKind {
        switch self {
        case .noData:
            return .noData
        case .rateLimited(let retryAfter):
            return .rateLimited(retryAfterSeconds: retryAfter)
        case .authOrConfigurationFailure:
            return .authOrConfigurationFailure
        case .unsupportedOrInvalidParameter:
            return .unsupportedGrid
        case .temporaryUpstreamFailure:
            return .temporaryUpstreamFailure
        case .networkUnavailable:
            return .networkUnavailable
        case .timeout:
            return .timeout
        case .truncatedPagination, .metadataMismatch, .decodingFailed:
            return .invalidResponse
        }
    }

    public var allowsSlotRewind: Bool {
        if case .noData = self { return true }
        return false
    }

    public var isTransientRetryable: Bool {
        switch self {
        case .temporaryUpstreamFailure, .timeout:
            return true
        case .noData, .rateLimited, .authOrConfigurationFailure, .unsupportedOrInvalidParameter,
             .networkUnavailable, .truncatedPagination, .metadataMismatch, .decodingFailed:
            return false
        }
    }
}

// MARK: - 유연한 스칼라 디코딩 보조 타입

public struct FlexibleString: Decodable, Hashable, Sendable {
    public let value: String

    public init(_ value: String) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let stringVal = try? container.decode(String.self) {
            self.value = stringVal
        } else if let intVal = try? container.decode(Int.self) {
            self.value = String(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            self.value = String(doubleVal)
        } else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected String/Int/Double")
            )
        }
    }
}

public struct FlexibleInt: Decodable, Hashable, Sendable {
    public let value: Int

    public init(_ value: Int) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self.value = intVal
        } else if let stringVal = try? container.decode(String.self),
                  let parsed = Int(stringVal.trimmingCharacters(in: .whitespacesAndNewlines)) {
            self.value = parsed
        } else if let doubleVal = try? container.decode(Double.self), doubleVal.isFinite {
            self.value = Int(doubleVal)
        } else {
            throw DecodingError.typeMismatch(
                Int.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected Int or numeric String")
            )
        }
    }
}

// MARK: - 공공데이터포털 KMA JSON 공통 봉투 및 원본 항목

public struct KMAPageResponse<Item: Decodable & Sendable>: Sendable {
    public let items: [Item]
    public let pageNo: Int
    public let numOfRows: Int
    public let totalCount: Int
}

private struct KMAJSONEnvelope<Item: Decodable>: Decodable {
    struct Response: Decodable {
        struct Header: Decodable {
            let resultCode: String
            let resultMsg: String
        }

        struct Body: Decodable {
            let dataType: String?
            let items: KMAItemsContainer<Item>?
            let pageNo: FlexibleInt?
            let numOfRows: FlexibleInt?
            let totalCount: FlexibleInt?
        }

        let header: Header
        let body: Body?
    }

    let response: Response
}

/// 공공데이터포털에서 빈 결과일 때 `items: ""` 문자열을 내려주거나 단일 객체를 내려주는 경우를 모두 안전하게 파싱한다.
private struct KMAItemsContainer<Item: Decodable>: Decodable {
    let itemList: [Item]

    private enum CodingKeys: String, CodingKey {
        case item
    }

    init(from decoder: Decoder) throws {
        if let singleValue = try? decoder.singleValueContainer(),
           let emptyOrText = try? singleValue.decode(String.self) {
            if emptyOrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.itemList = []
                return
            }
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.item) {
            if (try? container.decodeNil(forKey: .item)) == true {
                self.itemList = []
            } else if let array = try? container.decode([Item].self, forKey: .item) {
                self.itemList = array
            } else if let single = try? container.decode(Item.self, forKey: .item) {
                self.itemList = [single]
            } else if let str = try? container.decode(String.self, forKey: .item),
                      str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.itemList = []
            } else {
                throw DecodingError.dataCorruptedError(
                    forKey: .item,
                    in: container,
                    debugDescription: "Unexpected KMA items.item structure"
                )
            }
        } else {
            self.itemList = []
        }
    }
}

/// 초단기실황 원본 항목 (`getUltraSrtNcst`)
public struct KMANowcastRawItem: Decodable, Hashable, Sendable {
    public let baseDate: String
    public let baseTime: String
    public let category: String
    public let nx: Int
    public let ny: Int
    public let obsrValue: String

    private enum CodingKeys: String, CodingKey {
        case baseDate, baseTime, category, nx, ny, obsrValue
    }

    public init(baseDate: String, baseTime: String, category: String, nx: Int, ny: Int, obsrValue: String) {
        self.baseDate = baseDate
        self.baseTime = baseTime
        self.category = category
        self.nx = nx
        self.ny = ny
        self.obsrValue = obsrValue
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.baseDate = try c.decode(FlexibleString.self, forKey: .baseDate).value
        self.baseTime = try c.decode(FlexibleString.self, forKey: .baseTime).value
        self.category = try c.decode(String.self, forKey: .category).trimmingCharacters(in: .whitespacesAndNewlines)
        self.nx = try c.decode(FlexibleInt.self, forKey: .nx).value
        self.ny = try c.decode(FlexibleInt.self, forKey: .ny).value
        self.obsrValue = try c.decode(FlexibleString.self, forKey: .obsrValue).value
    }
}

/// 초단기예보·단기예보 원본 항목 (`getUltraSrtFcst`, `getVilageFcst`)
public struct KMAForecastRawItem: Decodable, Hashable, Sendable {
    public let baseDate: String
    public let baseTime: String
    public let category: String
    public let fcstDate: String
    public let fcstTime: String
    public let fcstValue: String
    public let nx: Int
    public let ny: Int

    private enum CodingKeys: String, CodingKey {
        case baseDate, baseTime, category, fcstDate, fcstTime, fcstValue, nx, ny
    }

    public init(
        baseDate: String,
        baseTime: String,
        category: String,
        fcstDate: String,
        fcstTime: String,
        fcstValue: String,
        nx: Int,
        ny: Int
    ) {
        self.baseDate = baseDate
        self.baseTime = baseTime
        self.category = category
        self.fcstDate = fcstDate
        self.fcstTime = fcstTime
        self.fcstValue = fcstValue
        self.nx = nx
        self.ny = ny
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.baseDate = try c.decode(FlexibleString.self, forKey: .baseDate).value
        self.baseTime = try c.decode(FlexibleString.self, forKey: .baseTime).value
        self.category = try c.decode(String.self, forKey: .category).trimmingCharacters(in: .whitespacesAndNewlines)
        self.fcstDate = try c.decode(FlexibleString.self, forKey: .fcstDate).value
        self.fcstTime = try c.decode(FlexibleString.self, forKey: .fcstTime).value
        self.fcstValue = try c.decode(FlexibleString.self, forKey: .fcstValue).value
        self.nx = try c.decode(FlexibleInt.self, forKey: .nx).value
        self.ny = try c.decode(FlexibleInt.self, forKey: .ny).value
    }
}

/// 단기예보 버전 조회 원본 항목 (`getFcstVersion`)
public struct KMAForecastVersionRawItem: Decodable, Hashable, Sendable {
    public let filetype: String
    public let version: String

    private enum CodingKeys: String, CodingKey {
        case filetype, version
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.filetype = try c.decode(FlexibleString.self, forKey: .filetype).value
        self.version = try c.decode(FlexibleString.self, forKey: .version).value
    }
}

/// 중기육상예보 원본 항목 (`getMidLandFcst`).
/// 회차·제도 변경에 따라 `3일 후` 또는 `4일 후`부터 시작하거나 `10일 후` 이전에 끝날 수 있으므로 동적 키로 3~10일 필드를 모두 수용한다.
public struct KMAMidLandRawItem: Decodable, Hashable, Sendable {
    public struct DayEntry: Hashable, Sendable {
        public let dayOffset: Int
        public let morningWeather: String?
        public let afternoonWeather: String?
        public let allDayWeather: String?
        public let morningRainProb: Int?
        public let afternoonRainProb: Int?
        public let allDayRainProb: Int?
    }

    public let regId: String
    public let dayEntries: [Int: DayEntry]

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(regId: String, dayEntries: [Int: DayEntry]) {
        self.regId = regId
        self.dayEntries = dayEntries
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let regKey = DynamicKey(stringValue: "regId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing regId key"))
        }
        self.regId = (try? c.decode(FlexibleString.self, forKey: regKey).value) ?? ""

        var entries: [Int: DayEntry] = [:]
        for offset in 3...10 {
            let wfAm = Self.decodeOptionalString(c, key: "wf\(offset)Am")
            let wfPm = Self.decodeOptionalString(c, key: "wf\(offset)Pm")
            let wfAll = Self.decodeOptionalString(c, key: "wf\(offset)")
            let rnAm = Self.decodeOptionalInt(c, key: "rnSt\(offset)Am")
            let rnPm = Self.decodeOptionalInt(c, key: "rnSt\(offset)Pm")
            let rnAll = Self.decodeOptionalInt(c, key: "rnSt\(offset)")

            if wfAm != nil || wfPm != nil || wfAll != nil || rnAm != nil || rnPm != nil || rnAll != nil {
                entries[offset] = DayEntry(
                    dayOffset: offset,
                    morningWeather: wfAm,
                    afternoonWeather: wfPm,
                    allDayWeather: wfAll,
                    morningRainProb: rnAm,
                    afternoonRainProb: rnPm,
                    allDayRainProb: rnAll
                )
            }
        }
        self.dayEntries = entries
    }

    private static func decodeOptionalString(_ c: KeyedDecodingContainer<DynamicKey>, key: String) -> String? {
        guard let k = DynamicKey(stringValue: key),
              let raw = try? c.decodeIfPresent(FlexibleString.self, forKey: k)?.value else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func decodeOptionalInt(_ c: KeyedDecodingContainer<DynamicKey>, key: String) -> Int? {
        guard let k = DynamicKey(stringValue: key) else { return nil }
        if let intVal = try? c.decodeIfPresent(FlexibleInt.self, forKey: k)?.value {
            return intVal
        }
        return nil
    }
}

/// 중기기온예보 원본 항목 (`getMidTa`)
public struct KMAMidTemperatureRawItem: Decodable, Hashable, Sendable {
    public struct DayTemperature: Hashable, Sendable {
        public let dayOffset: Int
        public let minCelsius: Double?
        public let minLowMargin: Double?
        public let minHighMargin: Double?
        public let maxCelsius: Double?
        public let maxLowMargin: Double?
        public let maxHighMargin: Double?
    }

    public let regId: String
    public let dayTemperatures: [Int: DayTemperature]

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(regId: String, dayTemperatures: [Int: DayTemperature]) {
        self.regId = regId
        self.dayTemperatures = dayTemperatures
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicKey.self)
        guard let regKey = DynamicKey(stringValue: "regId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing regId key"))
        }
        self.regId = (try? c.decode(FlexibleString.self, forKey: regKey).value) ?? ""

        var entries: [Int: DayTemperature] = [:]
        for offset in 3...10 {
            let taMin = Self.decodeValidTemperature(c, key: "taMin\(offset)")
            let taMinLow = Self.decodeValidMargin(c, key: "taMin\(offset)Low")
            let taMinHigh = Self.decodeValidMargin(c, key: "taMin\(offset)High")
            let taMax = Self.decodeValidTemperature(c, key: "taMax\(offset)")
            let taMaxLow = Self.decodeValidMargin(c, key: "taMax\(offset)Low")
            let taMaxHigh = Self.decodeValidMargin(c, key: "taMax\(offset)High")

            if taMin != nil || taMax != nil {
                entries[offset] = DayTemperature(
                    dayOffset: offset,
                    minCelsius: taMin,
                    minLowMargin: taMinLow,
                    minHighMargin: taMinHigh,
                    maxCelsius: taMax,
                    maxLowMargin: taMaxLow,
                    maxHighMargin: taMaxHigh
                )
            }
        }
        self.dayTemperatures = entries
    }

    private static func decodeValidTemperature(_ c: KeyedDecodingContainer<DynamicKey>, key: String) -> Double? {
        guard let k = DynamicKey(stringValue: key),
              let raw = try? c.decodeIfPresent(FlexibleString.self, forKey: k)?.value else {
            return nil
        }
        return KMAValueDecoder.decodeTemperature(raw)
    }

    private static func decodeValidMargin(_ c: KeyedDecodingContainer<DynamicKey>, key: String) -> Double? {
        guard let k = DynamicKey(stringValue: key),
              let raw = try? c.decodeIfPresent(FlexibleString.self, forKey: k)?.value,
              let value = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              value.isFinite, abs(value) < 900 else {
            return nil
        }
        return value
    }
}

/// 중기전망조회 원본 항목 (`getMidFcst`)
public struct KMAMidOutlookRawItem: Decodable, Hashable, Sendable {
    public let wfSv: String

    private enum CodingKeys: String, CodingKey {
        case wfSv
    }

    public init(wfSv: String) {
        self.wfSv = wfSv
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.wfSv = (try? c.decode(FlexibleString.self, forKey: .wfSv).value.trimmingCharacters(in: .whitespacesAndNewlines)) ?? ""
    }
}

// MARK: - 응답 파서 및 게이트웨이 XML 오류 해석

public enum KMAResponseParser {
    /// JSON 페이지 응답 또는 공공데이터포털 XML 오류 응답을 파싱한다.
    public static func parsePage<Item: Decodable & Sendable>(from data: Data) throws -> KMAPageResponse<Item> {
        if looksLikeXML(data) {
            throw parseGatewayXMLError(from: data)
        }

        let envelope: KMAJSONEnvelope<Item>
        do {
            envelope = try JSONDecoder().decode(KMAJSONEnvelope<Item>.self, from: data)
        } catch {
            // Content-Type과 무관하게 XML 본문이 내려온 경우 재확인
            if let text = String(data: data, encoding: .utf8),
               text.contains("OpenAPI_ServiceResponse") || text.contains("returnReasonCode") {
                throw parseGatewayXMLError(from: data)
            }
            throw KMAUpstreamError.decodingFailed("Invalid JSON structure")
        }

        let code = envelope.response.header.resultCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let msg = envelope.response.header.resultMsg.trimmingCharacters(in: .whitespacesAndNewlines)

        guard code == "00" else {
            throw mapResultCode(code: code, message: msg)
        }

        guard let body = envelope.response.body else {
            return KMAPageResponse(items: [], pageNo: 1, numOfRows: 0, totalCount: 0)
        }

        let items = body.items?.itemList ?? []
        let pageNo = body.pageNo?.value ?? 1
        let numOfRows = body.numOfRows?.value ?? items.count
        let totalCount = body.totalCount?.value ?? items.count

        if totalCount == 0 && items.isEmpty {
            throw KMAUpstreamError.noData
        }

        return KMAPageResponse(
            items: items,
            pageNo: pageNo,
            numOfRows: numOfRows,
            totalCount: totalCount
        )
    }

    /// 실황 항목의 격자·발표 시각 정합성 검증 및 카테고리 중복 제거
    public static func validateAndDeduplicateNowcastItems(
        _ items: [KMANowcastRawItem],
        expectedGrid: GridCoordinate,
        expectedSlot: KMABaseSlot
    ) throws -> [KMANowcastRawItem] {
        var byCategory: [String: KMANowcastRawItem] = [:]
        var orderedCategories: [String] = []

        for item in items {
            guard item.nx == expectedGrid.nx, item.ny == expectedGrid.ny else {
                throw KMAUpstreamError.metadataMismatch("Grid mismatch in nowcast response")
            }
            guard item.baseDate == expectedSlot.baseDate, item.baseTime == expectedSlot.baseTime else {
                throw KMAUpstreamError.metadataMismatch("Base slot mismatch in nowcast response")
            }
            if byCategory[item.category] == nil {
                orderedCategories.append(item.category)
            }
            byCategory[item.category] = item
        }

        return orderedCategories.compactMap { byCategory[$0] }
    }

    /// 예보 항목의 격자·발표 시각 정합성 검증 및 `(fcstDate, fcstTime, category)` 기준 중복 제거
    public static func validateAndDeduplicateForecastItems(
        _ items: [KMAForecastRawItem],
        expectedGrid: GridCoordinate,
        expectedSlot: KMABaseSlot
    ) throws -> [KMAForecastRawItem] {
        struct Key: Hashable {
            let fcstDate: String
            let fcstTime: String
            let category: String
        }

        var byKey: [Key: KMAForecastRawItem] = [:]
        var orderedKeys: [Key] = []

        for item in items {
            guard item.nx == expectedGrid.nx, item.ny == expectedGrid.ny else {
                throw KMAUpstreamError.metadataMismatch("Grid mismatch in forecast response")
            }
            guard item.baseDate == expectedSlot.baseDate, item.baseTime == expectedSlot.baseTime else {
                throw KMAUpstreamError.metadataMismatch("Base slot mismatch in forecast response")
            }
            let key = Key(fcstDate: item.fcstDate, fcstTime: item.fcstTime, category: item.category)
            if byKey[key] == nil {
                orderedKeys.append(key)
            }
            byKey[key] = item
        }

        return orderedKeys.compactMap { byKey[$0] }
    }

    public static func mapResultCode(code: String, message: String) -> KMAUpstreamError {
        let normalizedCode = code.count == 1 ? "0\(code)" : code
        switch normalizedCode {
        case "03":
            return .noData
        case "22":
            return .rateLimited(retryAfterSeconds: nil)
        case "20", "30", "31", "32", "33":
            return .authOrConfigurationFailure(code: normalizedCode, message: SensitiveDataRedactor.redactMessage(message))
        case "10", "11", "12", "21":
            return .unsupportedOrInvalidParameter(code: normalizedCode, message: SensitiveDataRedactor.redactMessage(message))
        case "01", "02", "04", "05":
            return .temporaryUpstreamFailure(code: normalizedCode, message: SensitiveDataRedactor.redactMessage(message))
        default:
            return .temporaryUpstreamFailure(code: normalizedCode, message: SensitiveDataRedactor.redactMessage(message))
        }
    }

    private static func looksLikeXML(_ data: Data) -> Bool {
        guard let prefix = String(data: data.prefix(64), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return prefix.hasPrefix("<")
    }

    private static func parseGatewayXMLError(from data: Data) -> KMAUpstreamError {
        guard let xml = String(data: data, encoding: .utf8) else {
            return .decodingFailed("Unreadable XML error payload")
        }
        let reasonCode = extractXMLTag("returnReasonCode", in: xml)
            ?? extractXMLTag("resultCode", in: xml)
            ?? "XML_ERR"
        let authMsg = extractXMLTag("returnAuthMsg", in: xml)
        let errMsg = extractXMLTag("errMsg", in: xml)
            ?? extractXMLTag("resultMsg", in: xml)
            ?? "Gateway XML Error"
        let combinedMessage = [authMsg, errMsg].compactMap { $0 }.joined(separator: " - ")
        return mapResultCode(code: reasonCode, message: combinedMessage)
    }

    private static func extractXMLTag(_ tag: String, in xml: String) -> String? {
        let openTag = "<\(tag)>"
        let closeTag = "</\(tag)>"
        guard let startRange = xml.range(of: openTag),
              let endRange = xml.range(of: closeTag, range: startRange.upperBound..<xml.endIndex) else {
            return nil
        }
        let value = String(xml[startRange.upperBound..<endRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

// MARK: - 필드별 값·단위·결측 디코더

public enum KMAValueDecoder {
    /// 기상청 공식 결측 센티널(`<= -900` 또는 `>= 900`) 여부 판정
    public static func isMissingSentinel(_ numericValue: Double) -> Bool {
        !numericValue.isFinite || numericValue <= -900.0 || numericValue >= 900.0
    }

    /// 기온 (`T1H`, `TMP`, `TMN`, `TMX`, `taMin`, `taMax`, 단위 °C). 정상 음수 기온은 보존한다.
    public static func decodeTemperature(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-",
              let value = Double(trimmed),
              !isMissingSentinel(value),
              (-90.0...70.0).contains(value) else {
            return nil
        }
        return value
    }

    /// 백분율 (`REH`, `POP`, `rnSt`, 범위 0...100%)
    public static func decodePercentage(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-",
              let doubleVal = Double(trimmed),
              !isMissingSentinel(doubleVal) else {
            return nil
        }
        let intVal = Int(doubleVal.rounded())
        guard (0...100).contains(intVal) else { return nil }
        return intVal
    }

    public static func validatePercentage(_ raw: Int?) -> Int? {
        guard let raw, !isMissingSentinel(Double(raw)), (0...100).contains(raw) else {
            return nil
        }
        return raw
    }

    /// 하늘 상태 (`SKY`: `1` 맑음, `3` 구름많음, `4` 흐림)
    public static func decodeSkyCondition(_ raw: String) -> SkyCondition? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        if let num = Double(trimmed), isMissingSentinel(num) {
            return nil
        }
        switch trimmed {
        case "1": return .clear
        case "3": return .partlyCloudy
        case "4": return .overcast
        default: return .unknown(rawCode: trimmed)
        }
    }

    /// 강수 형태 (`PTY`: `0` 없음, `1` 비, `2` 비/눈, `3` 눈, `4` 소나기, `5` 빗방울, `6` 빗방울눈날림, `7` 눈날림)
    public static func decodePrecipitationType(_ raw: String) -> PrecipitationType? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        if let num = Double(trimmed), isMissingSentinel(num) {
            return nil
        }
        switch trimmed {
        case "0": return PrecipitationType.none
        case "1": return .rain
        case "2": return .rainSnow
        case "3": return .snow
        case "4": return .shower
        case "5": return .drizzle
        case "6": return .drizzleSnow
        case "7": return .snowFlurry
        default: return .unknown(rawCode: trimmed)
        }
    }

    /// 낙뢰 (`LGT`: `0` 없음, 양수 kA/km²)
    public static func decodeLightning(_ raw: String) -> LightningStatus? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else { return nil }
        if let num = Double(trimmed) {
            if isMissingSentinel(num) || num < 0 {
                return nil
            }
            if num == 0 {
                return LightningStatus.none
            }
            return .strikes(kiloamperesPerSquareKm: num)
        }
        if trimmed == "낙뢰없음" {
            return LightningStatus.none
        }
        return .unknown(rawValue: trimmed)
    }

    /// 1시간 강수량 (`RN1`, `PCP`)
    public static func decodePrecipitationAmount(_ raw: String) -> PrecipitationAmount {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-", trimmed.lowercased() != "null" else {
            return .unavailable
        }

        if trimmed == "강수없음" {
            return .none
        }

        if let plainNum = Double(trimmed) {
            if isMissingSentinel(plainNum) || plainNum < 0 {
                return .unavailable
            }
            return plainNum == 0 ? .none : .millimeters(plainNum)
        }

        let normalized = trimmed.replacingOccurrences(of: " ", with: "")
        if normalized.hasSuffix("mm미만") {
            let numberPart = normalized.replacingOccurrences(of: "mm미만", with: "")
            if let threshold = Double(numberPart), threshold > 0, !isMissingSentinel(threshold) {
                return .underMillimeters(threshold)
            }
        }
        if normalized.hasSuffix("mm이상") {
            let numberPart = normalized.replacingOccurrences(of: "mm이상", with: "")
            if let threshold = Double(numberPart), threshold > 0, !isMissingSentinel(threshold) {
                return .atLeastMillimeters(threshold)
            }
        }
        if normalized.contains("~") && normalized.hasSuffix("mm") {
            let body = normalized.replacingOccurrences(of: "mm", with: "")
            let parts = body.split(separator: "~")
            if parts.count == 2,
               let minVal = Double(parts[0].replacingOccurrences(of: "mm", with: "")),
               let maxVal = Double(parts[1].replacingOccurrences(of: "mm", with: "")),
               !isMissingSentinel(minVal), !isMissingSentinel(maxVal), minVal <= maxVal {
                return .rangeMillimeters(min: minVal, max: maxVal)
            }
        }
        if normalized.hasSuffix("mm") {
            let numberPart = String(normalized.dropLast(2))
            if let val = Double(numberPart) {
                if isMissingSentinel(val) || val < 0 {
                    return .unavailable
                }
                return val == 0 ? .none : .millimeters(val)
            }
        }

        return .qualitative(trimmed)
    }

    /// 1시간 신적설 (`SNO`)
    public static func decodeSnowfallAmount(_ raw: String) -> SnowfallAmount {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-", trimmed.lowercased() != "null" else {
            return .unavailable
        }

        if trimmed == "적설없음" {
            return .none
        }

        if let plainNum = Double(trimmed) {
            if isMissingSentinel(plainNum) || plainNum < 0 {
                return .unavailable
            }
            return plainNum == 0 ? .none : .centimeters(plainNum)
        }

        let normalized = trimmed.replacingOccurrences(of: " ", with: "")
        if normalized.hasSuffix("cm미만") {
            let numberPart = normalized.replacingOccurrences(of: "cm미만", with: "")
            if let threshold = Double(numberPart), threshold > 0, !isMissingSentinel(threshold) {
                return .underCentimeters(threshold)
            }
        }
        if normalized.hasSuffix("cm이상") {
            let numberPart = normalized.replacingOccurrences(of: "cm이상", with: "")
            if let threshold = Double(numberPart), threshold > 0, !isMissingSentinel(threshold) {
                return .atLeastCentimeters(threshold)
            }
        }
        if normalized.contains("~") && normalized.hasSuffix("cm") {
            let body = normalized.replacingOccurrences(of: "cm", with: "")
            let parts = body.split(separator: "~")
            if parts.count == 2,
               let minVal = Double(parts[0].replacingOccurrences(of: "cm", with: "")),
               let maxVal = Double(parts[1].replacingOccurrences(of: "cm", with: "")),
               !isMissingSentinel(minVal), !isMissingSentinel(maxVal), minVal <= maxVal {
                return .rangeCentimeters(min: minVal, max: maxVal)
            }
        }
        if normalized.hasSuffix("cm") {
            let numberPart = String(normalized.dropLast(2))
            if let val = Double(numberPart) {
                if isMissingSentinel(val) || val < 0 {
                    return .unavailable
                }
                return val == 0 ? .none : .centimeters(val)
            }
        }

        return .qualitative(trimmed)
    }

    /// 풍속 (`WSD`, 단위 m/s, 정성·구간 코드 포함)
    public static func decodeWindSpeed(_ raw: String) -> WindSpeedValue {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-" else {
            return .unavailable
        }

        if let num = Double(trimmed) {
            if isMissingSentinel(num) || num < 0 {
                return .unavailable
            }
            return .metersPerSecond(num)
        }

        let normalized = trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "m/s", with: "")

        if normalized.hasSuffix("이상") {
            let numberPart = normalized.replacingOccurrences(of: "이상", with: "")
            if let threshold = Double(numberPart), threshold >= 0, !isMissingSentinel(threshold) {
                return .atLeastMetersPerSecond(threshold)
            }
        }
        if normalized.contains("~") {
            let parts = normalized.split(separator: "~")
            if parts.count == 2,
               let minVal = Double(parts[0]),
               let maxVal = Double(parts[1]),
               minVal >= 0, maxVal >= minVal, !isMissingSentinel(maxVal) {
                return .rangeMetersPerSecond(min: minVal, max: maxVal)
            }
        }

        return .qualitative(trimmed)
    }

    /// 풍향 (`VEC`, 단위 °, `0...360`)
    public static func decodeWindDirection(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-",
              let deg = Double(trimmed),
              !isMissingSentinel(deg),
              (0.0...360.0).contains(deg) else {
            return nil
        }
        return deg == 360.0 ? 0.0 : deg
    }

    /// 바람 벡터 성분 (`UUU`, `VVV`, 음수 성분 허용, 결측 센티널 제외)
    public static func decodeWindComponent(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-",
              let val = Double(trimmed),
              !isMissingSentinel(val),
              (-150.0...150.0).contains(val) else {
            return nil
        }
        return val
    }

    /// 유의파고 (`WAV`, 단위 m)
    public static func decodeWaveHeight(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-",
              let val = Double(trimmed),
              !isMissingSentinel(val),
              val >= 0 else {
            return nil
        }
        return val
    }

    /// 중기육상예보 한국어 날씨 문자열(`"구름많고 비"` 등)을 `WeatherCondition`으로 변환한다.
    public static func decodeMidTermCondition(_ koreanText: String) -> WeatherCondition {
        let trimmed = koreanText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return WeatherCondition()
        }

        let sky: SkyCondition
        if trimmed.contains("맑음") {
            sky = .clear
        } else if trimmed.contains("구름많") {
            sky = .partlyCloudy
        } else if trimmed.contains("흐림") || trimmed.contains("흐리") {
            sky = .overcast
        } else {
            sky = .unknown(rawCode: trimmed)
        }

        let pty: PrecipitationType
        if trimmed.contains("비/눈") || trimmed.contains("눈/비") {
            pty = .rainSnow
        } else if trimmed.contains("소나기") {
            pty = .shower
        } else if trimmed.contains("눈") {
            pty = .snow
        } else if trimmed.contains("비") {
            pty = .rain
        } else {
            pty = .none
        }

        return WeatherCondition(sky: sky, precipitation: pty, lightning: nil, skyProvenance: nil)
    }
}
