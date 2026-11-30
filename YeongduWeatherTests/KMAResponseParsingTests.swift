import Foundation
import Testing

@Suite("기상청 API 응답 파싱·결측 처리·민감 정보 마스킹 테스트")
struct KMAResponseParsingTests {
    @Test("정상 단기예보 JSON, 숫자·문자열 혼합 필드 및 중복 항목 제거 검증")
    func parseForecastJSONAndDeduplicate() throws {
        let json = """
        {
          "response": {
            "header": { "resultCode": "00", "resultMsg": "NORMAL_SERVICE" },
            "body": {
              "dataType": "JSON",
              "pageNo": 1,
              "numOfRows": 100,
              "totalCount": 3,
              "items": {
                "item": [
                  { "baseDate": "20261126", "baseTime": "0500", "category": "TMP", "fcstDate": "20261126", "fcstTime": "0600", "fcstValue": "-4.5", "nx": 60, "ny": 127 },
                  { "baseDate": "20261126", "baseTime": "0500", "category": "TMP", "fcstDate": "20261126", "fcstTime": "0600", "fcstValue": "-4.2", "nx": "60", "ny": "127" },
                  { "baseDate": "20261126", "baseTime": "0500", "category": "PCP", "fcstDate": "20261126", "fcstTime": "0600", "fcstValue": "30.0~50.0mm", "nx": 60, "ny": 127 }
                ]
              }
            }
          }
        }
        """.data(using: .utf8)!

        let page: KMAPageResponse<KMAForecastRawItem> = try KMAResponseParser.parsePage(from: json)
        #expect(page.totalCount == 3)
        #expect(page.items.count == 3)

        let slot = KMABaseSlot(
            product: .shortTermForecast,
            baseDate: "20261126",
            baseTime: "0500",
            issuedAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0500")!,
            availableAt: KMACalendar.parseKST(dateString: "20261126", timeString: "0510")!
        )
        let deduped = try KMAResponseParser.validateAndDeduplicateForecastItems(
            page.items,
            expectedGrid: GridCoordinate.validated(nx: 60, ny: 127),
            expectedSlot: slot
        )
        #expect(deduped.count == 2)
        #expect(deduped.first(where: { $0.category == "TMP" })?.fcstValue == "-4.2")
    }

    @Test("빈 items 문자열 및 NO_DATA(03) 응답을 크래시 없이 .noData로 변환한다")
    func parseEmptyItemsStringAndNoData() {
        let emptyItemsJSON = """
        {
          "response": {
            "header": { "resultCode": "00", "resultMsg": "NORMAL_SERVICE" },
            "body": { "dataType": "JSON", "items": "", "pageNo": 1, "numOfRows": 10, "totalCount": 0 }
          }
        }
        """.data(using: .utf8)!

        #expect(throws: KMAUpstreamError.noData) {
            let _: KMAPageResponse<KMANowcastRawItem> = try KMAResponseParser.parsePage(from: emptyItemsJSON)
        }

        let code03JSON = """
        {
          "response": {
            "header": { "resultCode": "03", "resultMsg": "NO_DATA" }
          }
        }
        """.data(using: .utf8)!

        #expect(throws: KMAUpstreamError.noData) {
            let _: KMAPageResponse<KMANowcastRawItem> = try KMAResponseParser.parsePage(from: code03JSON)
        }
    }

    @Test("공공데이터포털 XML 게이트웨이 오류(호출량 초과 22, 미등록 키 30)를 정확히 해석한다")
    func parseGatewayXMLErrors() {
        let quotaXML = """
        <OpenAPI_ServiceResponse>
            <cmmMsgHeader>
                <errMsg>SERVICE ERROR</errMsg>
                <returnAuthMsg>LIMITED_NUMBER_OF_SERVICE_REQUESTS_EXCEEDS_ERROR</returnAuthMsg>
                <returnReasonCode>22</returnReasonCode>
            </cmmMsgHeader>
        </OpenAPI_ServiceResponse>
        """.data(using: .utf8)!

        #expect(throws: KMAUpstreamError.rateLimited(retryAfterSeconds: nil)) {
            let _: KMAPageResponse<KMANowcastRawItem> = try KMAResponseParser.parsePage(from: quotaXML)
        }

        let authXML = """
        <OpenAPI_ServiceResponse>
            <cmmMsgHeader>
                <errMsg>SERVICE ERROR</errMsg>
                <returnAuthMsg>SERVICE_KEY_IS_NOT_REGISTERED_ERROR</returnAuthMsg>
                <returnReasonCode>30</returnReasonCode>
            </cmmMsgHeader>
        </OpenAPI_ServiceResponse>
        """.data(using: .utf8)!

        #expect {
            let _: KMAPageResponse<KMANowcastRawItem> = try KMAResponseParser.parsePage(from: authXML)
        } throws: { error in
            if case KMAUpstreamError.authOrConfigurationFailure(let code, _) = error {
                return code == "30"
            }
            return false
        }
    }

    @Test("결측 센티널(-900/+999) 필터링, 영하 기온 보존, 강수·적설·풍속 범주 구분 검증")
    func decodeValuesAndMissingSentinels() {
        // 기온: 영하 기온 보존, -900/+999 결측 처리
        #expect(KMAValueDecoder.decodeTemperature("-18.7") == -18.7)
        #expect(KMAValueDecoder.decodeTemperature("0.0") == 0.0)
        #expect(KMAValueDecoder.decodeTemperature("-900") == nil)
        #expect(KMAValueDecoder.decodeTemperature("-999") == nil)
        #expect(KMAValueDecoder.decodeTemperature("999") == nil)

        // 강수량: 무강수 vs 수치 vs 미만/구간/이상 vs 결측 구분
        #expect(KMAValueDecoder.decodePrecipitationAmount("강수없음") == .none)
        #expect(KMAValueDecoder.decodePrecipitationAmount("0") == .none)
        #expect(KMAValueDecoder.decodePrecipitationAmount("1.0mm 미만") == .underMillimeters(1.0))
        #expect(KMAValueDecoder.decodePrecipitationAmount("12.5mm") == .millimeters(12.5))
        #expect(KMAValueDecoder.decodePrecipitationAmount("30.0~50.0mm") == .rangeMillimeters(min: 30.0, max: 50.0))
        #expect(KMAValueDecoder.decodePrecipitationAmount("50.0mm 이상") == .atLeastMillimeters(50.0))
        #expect(KMAValueDecoder.decodePrecipitationAmount("-900") == .unavailable)
        #expect(KMAValueDecoder.decodePrecipitationAmount("999") == .unavailable)
        #expect(KMAValueDecoder.decodePrecipitationAmount("") == .unavailable)

        // 적설량: 적설없음 vs 미만/이상 vs 결측 구분
        #expect(KMAValueDecoder.decodeSnowfallAmount("적설없음") == .none)
        #expect(KMAValueDecoder.decodeSnowfallAmount("0.5cm 미만") == .underCentimeters(0.5))
        #expect(KMAValueDecoder.decodeSnowfallAmount("5.0cm 이상") == .atLeastCentimeters(5.0))
        #expect(KMAValueDecoder.decodeSnowfallAmount("-998") == .unavailable)

        // 풍속 및 바람 벡터 성분
        #expect(KMAValueDecoder.decodeWindSpeed("3.2") == .metersPerSecond(3.2))
        #expect(KMAValueDecoder.decodeWindSpeed("9~13") == .rangeMetersPerSecond(min: 9, max: 13))
        #expect(KMAValueDecoder.decodeWindSpeed("14m/s 이상") == .atLeastMetersPerSecond(14))
        #expect(KMAValueDecoder.decodeWindSpeed("약강") == .qualitative("약강"))
        #expect(KMAValueDecoder.decodeWindSpeed("-999") == .unavailable)
        #expect(KMAValueDecoder.decodeWindComponent("-6.4") == -6.4)
        #expect(KMAValueDecoder.decodeWindComponent("-900") == nil)

        // 미지 하늘/강수 코드는 맑음으로 둔갑시키지 않고 unknown 보존, 명시적 0은 결측(nil)과 구분
        #expect(KMAValueDecoder.decodeSkyCondition("9") == .unknown(rawCode: "9"))
        #expect(KMAValueDecoder.decodePrecipitationType("0") == PrecipitationType.none)
        #expect(KMAValueDecoder.decodePrecipitationType("-900") == nil)
        #expect(KMAValueDecoder.decodePrecipitationType("9") == .unknown(rawCode: "9"))
        #expect(KMAValueDecoder.decodeLightning("0") == LightningStatus.none)
        #expect(KMAValueDecoder.decodeLightning("낙뢰없음") == LightningStatus.none)
        #expect(KMAValueDecoder.decodeLightning("-900") == nil)
    }

    @Test("페이지 내 격자 불일치 응답을 거부한다")
    func rejectGridMismatchInForecastPage() throws {
        let slot = KMABaseSlot(
            product: .ultraShortNowcast,
            baseDate: "20261126",
            baseTime: "1200",
            issuedAt: KMACalendar.parseKST(dateString: "20261126", timeString: "1200")!,
            availableAt: KMACalendar.parseKST(dateString: "20261126", timeString: "1210")!
        )
        let wrongItem = KMANowcastRawItem(
            baseDate: "20261126",
            baseTime: "1200",
            category: "T1H",
            nx: 98,
            ny: 76,
            obsrValue: "10.0"
        )

        #expect {
            _ = try KMAResponseParser.validateAndDeduplicateNowcastItems(
                [wrongItem],
                expectedGrid: GridCoordinate.validated(nx: 60, ny: 127),
                expectedSlot: slot
            )
        } throws: { error in
            if case KMAUpstreamError.metadataMismatch = error { return true }
            return false
        }
    }

    @Test("단기예보 연결이 실패한 후보는 키체인 교체 전에 거부한다")
    func rejectsUnverifiedReplacement() throws {
        let candidate = try CandidateKMACredential(MockKMACredentialProvider().serviceKey())
        let failedReport = KMAConnectionReport(checkedAt: Date(), statuses: [.short: .invalidKey])
        let store = KMAKeychainStore(service: "kma-keychain-test.\(UUID().uuidString)")
        #expect(throws: KMAKeychainStore.StoreError.unverifiedKey) {
            try store.save(candidate, validatedBy: failedReport)
        }
    }

    @Test("서비스 키 단일 URL 인코딩 및 로그 민감 정보 마스킹 검증")
    func serviceKeySingleEncodingAndRedaction() throws {
        let rawDecodedKey = "abc+def/ghi=="
        let encodedOnce = KMAKeyPercentEncoder.encodeOnce(rawDecodedKey)
        #expect(encodedOnce == "abc%2Bdef%2Fghi%3D%3D")
        // 이미 인코딩된 키는 이중 인코딩하지 않는다
        #expect(KMAKeyPercentEncoder.encodeOnce(encodedOnce) == encodedOnce)
        #expect(try CandidateKMACredential("  " + encodedOnce + "\n").value == rawDecodedKey)
        #expect(throws: KMACredentialError.emptyServiceKey) {
            try CandidateKMACredential("abc%2Bxyz&extra=value")
        }

        let url = try #require(URL(string: "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/getUltraSrtNcst?serviceKey=abc%2Bdef%2Fghi%3D%3D&nx=60&ny=127"))
        let redactedURL = SensitiveDataRedactor.redactURL(url)
        #expect(!redactedURL.contains("abc"))
        #expect(redactedURL.contains("serviceKey=[REDACTED]"))

        let summary = SensitiveDataRedactor.sanitizedEndpointSummary(for: url)
        #expect(summary == "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/getUltraSrtNcst")

        let logLine = "Request failed for authKey=SECRET_TOKEN_12345 with Authorization: Bearer MY_JWT_TOKEN"
        let cleaned = SensitiveDataRedactor.redactMessage(logLine)
        #expect(!cleaned.contains("SECRET_TOKEN_12345"))
        #expect(!cleaned.contains("MY_JWT_TOKEN"))
    }
}
