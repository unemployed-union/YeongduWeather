import Foundation
import Testing

@Suite("API별 발표·조회 가능 시각 계산, 자정·날짜 경계 및 직전 회차 되감기 테스트")
struct KMABaseTimeAndBoundaryTests {
    private let calculator = KMABaseTimeCalculator()

    @Test("초단기실황(HH:10), 초단기예보(HH:45), 단기예보(02:10), 중기예보(06:10/18:10) 전후 슬롯 선택")
    func slotSelectionAroundReleaseBoundaries() throws {
        // 1. 단기예보: 02:05 KST -> 전날 23:00 / 02:10 KST -> 당일 02:00
        let at0205 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 2, minute: 5))
        let at0210 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 2, minute: 10))

        let shortBefore = calculator.latestAvailableSlot(for: .shortTermForecast, at: at0205)
        #expect(shortBefore.baseDate == "20261125")
        #expect(shortBefore.baseTime == "2300")

        let shortAfter = calculator.latestAvailableSlot(for: .shortTermForecast, at: at0210)
        #expect(shortAfter.baseDate == "20261126")
        #expect(shortAfter.baseTime == "0200")

        // 2. 초단기실황: 14:09 -> 13:00 / 14:10 -> 14:00
        let at1409 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 14, minute: 9))
        let at1410 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 14, minute: 10))
        #expect(calculator.latestAvailableSlot(for: .ultraShortNowcast, at: at1409).baseTime == "1300")
        #expect(calculator.latestAvailableSlot(for: .ultraShortNowcast, at: at1410).baseTime == "1400")

        // 3. 초단기예보: 14:44 -> 13:30 / 14:45 -> 14:30
        let at1444 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 14, minute: 44))
        let at1445 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 14, minute: 45))
        #expect(calculator.latestAvailableSlot(for: .ultraShortForecast, at: at1444).baseTime == "1330")
        #expect(calculator.latestAvailableSlot(for: .ultraShortForecast, at: at1445).baseTime == "1430")

        // 4. 중기예보: 06:09 -> 전날 18:00 / 06:10 -> 당일 06:00
        let at0609 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 6, minute: 9))
        let at0610 = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 6, minute: 10))
        #expect(calculator.latestAvailableSlot(for: .midTermLandForecast, at: at0609).tmFcString == "202611251800")
        #expect(calculator.latestAvailableSlot(for: .midTermLandForecast, at: at0610).tmFcString == "202611260600")
    }

    @Test("중기예보 정책 변경 후 06시 회차를 건너뛴다")
    func midTermEveningOnlyTransition() throws {
        let before = try #require(KMACalendar.parseKST(dateString: "20261127", timeString: "1809"))
        let after = try #require(KMACalendar.parseKST(dateString: "20261127", timeString: "1810"))
        let product = WeatherProduct.midTermLandForecast
        #expect(calculator.latestAvailableSlot(for: product, at: before).tmFcString == "202611261800")
        #expect(calculator.nextAvailableDate(for: product, after: before) == after)
        let current = calculator.latestAvailableSlot(for: product, at: after)
        #expect(current.tmFcString == "202611271800")
        #expect(calculator.previousSlot(before: current).tmFcString == "202611261800")
    }

    @Test("단기예보 검증과 선택 API의 권한·호출량 오류를 개별 처리한다")
    func portalValidationDistinguishesAPIs() async throws {
        let now = try #require(KMACalendar.parseKST(dateString: "20261130", timeString: "1910"))
        let client = KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(),
            transport: SlotRequestRecorder(mode: .optionalRestrictions)
        )
        let report = await KMAConnectionValidator(client: client).check(at: now)
        #expect(report.statuses[.short] == .connected)
        #expect(report.statuses[.mid] == .forbidden)
        #expect(report.statuses[.warnings] == .rateLimited)
        #expect(KMAConnectionStatus(error: KMAUpstreamError.timeout) == .offline)
        #expect(KMAConnectionStatus(error: KMAUpstreamError.authOrConfigurationFailure(code: "30", message: "")) == .invalidKey)
    }

    @Test("자정, 월말, 연말·연초 경계에서 전일 날짜로 정확히 이월된다")
    func midnightMonthEndAndYearEndBoundaries() throws {
        // 연초 자정 직후: 2027-01-01 00:05 KST
        let newYear0005 = try #require(KMACalendar.makeDateKST(year: 2027, month: 1, day: 1, hour: 0, minute: 5))

        let nowcast = calculator.latestAvailableSlot(for: .ultraShortNowcast, at: newYear0005)
        #expect(nowcast.baseDate == "20261231")
        #expect(nowcast.baseTime == "2300")

        let ultra = calculator.latestAvailableSlot(for: .ultraShortForecast, at: newYear0005)
        #expect(ultra.baseDate == "20261231")
        #expect(ultra.baseTime == "2330")

        let short = calculator.latestAvailableSlot(for: .shortTermForecast, at: newYear0005)
        #expect(short.baseDate == "20261231")
        #expect(short.baseTime == "2300")

        let mid = calculator.latestAvailableSlot(for: .midTermTemperatureForecast, at: newYear0005)
        #expect(mid.tmFcString == "202612311800")

        // 월말 익일 00:10 KST 실황은 새 달 00:00이지만 초단기예보는 아직 전월 말일 23:30
        let dec1At0010 = try #require(KMACalendar.makeDateKST(year: 2026, month: 12, day: 1, hour: 0, minute: 10))
        #expect(calculator.latestAvailableSlot(for: .ultraShortNowcast, at: dec1At0010).baseDate == "20261201")
        #expect(calculator.latestAvailableSlot(for: .ultraShortNowcast, at: dec1At0010).baseTime == "0000")
        #expect(calculator.latestAvailableSlot(for: .ultraShortForecast, at: dec1At0010).baseDate == "20261130")
        #expect(calculator.latestAvailableSlot(for: .ultraShortForecast, at: dec1At0010).baseTime == "2330")

        // "2400" 시각 문자열은 익일 00:00 KST로 정규화된다
        let normalizedMidnight = try #require(KMACalendar.parseKST(dateString: "20261130", timeString: "2400"))
        #expect(KMACalendar.isoDateStringKST(for: normalizedMidnight) == "2026-12-01")
        #expect(KMACalendar.baseTimeString(for: normalizedMidnight) == "0000")
    }

    @Test("최신 회차 미등록(NO_DATA) 시 직전 회차로 1회만 되감고, 인증·호출량 제한 오류에는 되감지 않는다")
    func singleRewindOnNoDataAndNoRewindOnAuthOrQuota() async throws {
        let fixedNow = try #require(KMACalendar.makeDateKST(year: 2026, month: 11, day: 26, hour: 2, minute: 15))
        let grid = try GridCoordinate.validated(nx: 60, ny: 127)

        let recorder = SlotRequestRecorder(mode: .latestNoDataPreviousSuccess)
        let upstream = KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(),
            transport: recorder
        )
        let engine = KMAWeatherGatewayEngine(
            upstreamClient: upstream,
            clock: FixedWeatherClock(now: fixedNow)
        )

        let response = await engine.fetchNormalizedWeather(grid: grid)
        #expect(response.snapshot.hourly.isEmpty == false)

        let shortCalls = await recorder.calls(for: "getVilageFcst")
        // 1차: 20261126 0200 (NO_DATA) -> 2차: 20261125 2300 (성공) 총 2회
        #expect(shortCalls == ["20261126-0200", "20261125-2300"])

        // 인증 실패(30) 시에는 직전 회차로 되감지 않고 1회 시도 후 즉시 중단한다
        let authRecorder = SlotRequestRecorder(mode: .alwaysAuthFailure)
        let authUpstream = KMAUpstreamClient(
            credentialProvider: MockKMACredentialProvider(),
            transport: authRecorder
        )
        let authEngine = KMAWeatherGatewayEngine(
            upstreamClient: authUpstream,
            clock: FixedWeatherClock(now: fixedNow)
        )

        let authResponse = await authEngine.fetchNormalizedWeather(grid: grid)
        #expect(authResponse.snapshot.current == nil)
        #expect(authResponse.snapshot.sectionStatuses.current == .unavailable(reason: .authOrConfigurationFailure))
        let authShortCalls = await authRecorder.calls(for: "getVilageFcst")
        #expect(authShortCalls == ["20261126-0200"])
    }
}

private actor SlotRequestRecorder: KMAUpstreamTransport {
    enum Mode: Sendable {
        case latestNoDataPreviousSuccess
        case alwaysAuthFailure
        case optionalRestrictions
    }

    nonisolated let isMockTransport: Bool = true
    private let mode: Mode
    private let mockFallback = KMAMockUpstreamTransport()
    private var recordedByOperation: [String: [String]] = [:]

    init(mode: Mode) {
        self.mode = mode
    }

    func calls(for operation: String) -> [String] {
        recordedByOperation[operation] ?? []
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let op = url.lastPathComponent
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = Dictionary(uniqueKeysWithValues: (comps?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let slotTag = "\(query["base_date"] ?? query["tmFc"] ?? "")-\(query["base_time"] ?? "")"
        recordedByOperation[op, default: []].append(slotTag)

        switch mode {
        case .alwaysAuthFailure:
            let xml = """
            <OpenAPI_ServiceResponse>
              <cmmMsgHeader>
                <returnAuthMsg>SERVICE_KEY_IS_NOT_REGISTERED_ERROR</returnAuthMsg>
                <returnReasonCode>30</returnReasonCode>
              </cmmMsgHeader>
            </OpenAPI_ServiceResponse>
            """.data(using: .utf8)!
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (xml, http)

        case .optionalRestrictions:
            if op == "getMidLandFcst" || op == "getWthrWrnList" {
                let code = op == "getMidLandFcst" ? "20" : "22"
                let xml = "<OpenAPI_ServiceResponse><cmmMsgHeader><returnReasonCode>\(code)</returnReasonCode></cmmMsgHeader></OpenAPI_ServiceResponse>"
                let http = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!
                return (Data(xml.utf8), http)
            }
            return try await mockFallback.send(request)

        case .latestNoDataPreviousSuccess:
            if op == "getVilageFcst", query["base_date"] == "20261126", query["base_time"] == "0200" {
                let noData = """
                {"response":{"header":{"resultCode":"03","resultMsg":"NO_DATA"}}}
                """.data(using: .utf8)!
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (noData, http)
            }
            return try await mockFallback.send(request)
        }
    }
}
