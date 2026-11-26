import Foundation

/// API 키가 없는 로컬·시뮬레이터·테스트 환경용 Mock 자격증명 공급자 (실제 키 아님)
public struct MockKMACredentialProvider: KMACredentialProviding {
    public init() {}

    public func serviceKey() throws -> String {
        "MOCK_FIXTURE_MODE_NO_SECRET"
    }
}

/// API 키 없이도 파서·회차 계산·정규화·캐시 전체 파이프라인을 동일하게 구동하는 결정적 기상청 JSON 픽스처 전송기.
/// `isMockTransport = true`를 반환하여 생성되는 모든 `DataProvenance.isMockData`가 `true`로 기록된다.
public struct KMAMockUpstreamTransport: KMAUpstreamTransport {
    public let isMockTransport: Bool = true

    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw KMAUpstreamError.unsupportedOrInvalidParameter(code: "MOCK_URL", message: "Missing URL")
        }

        let query = Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        let operation = url.lastPathComponent

        let bodyObject: [String: Any]
        switch operation {
        case "getUltraSrtNcst":
            bodyObject = Self.makeNowcastJSON(query: query)
        case "getUltraSrtFcst":
            bodyObject = Self.makeUltraShortForecastJSON(query: query)
        case "getVilageFcst":
            bodyObject = Self.makeShortTermForecastJSON(query: query)
        case "getFcstVersion":
            bodyObject = Self.makeVersionJSON(query: query)
        case "getMidLandFcst":
            bodyObject = Self.makeMidLandJSON(query: query)
        case "getMidTa":
            bodyObject = Self.makeMidTemperatureJSON(query: query)
        case "getMidFcst":
            bodyObject = Self.makeMidOutlookJSON(query: query)
        default:
            throw KMAUpstreamError.unsupportedOrInvalidParameter(code: "10", message: "Unsupported mock operation \(operation)")
        }

        let data = try JSONSerialization.data(withJSONObject: bodyObject, options: [.sortedKeys])
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        return (data, response)
    }

    // MARK: - 결정적 픽스처 빌더

    private static func wrapItems(_ items: [[String: Any]]) -> [String: Any] {
        [
            "response": [
                "header": [
                    "resultCode": "00",
                    "resultMsg": "NORMAL_SERVICE",
                ],
                "body": [
                    "dataType": "JSON",
                    "items": [
                        "item": items,
                    ],
                    "pageNo": 1,
                    "numOfRows": max(items.count, 10),
                    "totalCount": items.count,
                ],
            ],
        ]
    }

    private static func baselineTemp(nx: Int, ny: Int, baseDate: String) -> Double {
        let month = Int(baseDate.dropFirst(4).prefix(2)) ?? 11
        let seasonalBase: Double
        switch month {
        case 6, 7, 8: seasonalBase = 27.0
        case 5, 9: seasonalBase = 21.0
        case 3, 4, 10: seasonalBase = 13.5
        case 11: seasonalBase = 6.5
        default: seasonalBase = 0.5
        }
        // 남북 격자 차이에 따른 결정적 기온 편차
        let latOffset = Double(100 - ny) * 0.06
        return ((seasonalBase + latOffset) * 10.0).rounded() / 10.0
    }

    private static func makeNowcastJSON(query: [String: String]) -> [String: Any] {
        let baseDate = query["base_date"] ?? "20261126"
        let baseTime = query["base_time"] ?? "2200"
        let nx = Int(query["nx"] ?? "60") ?? 60
        let ny = Int(query["ny"] ?? "127") ?? 127
        let temp = baselineTemp(nx: nx, ny: ny, baseDate: baseDate)

        let pairs: [(String, String)] = [
            ("T1H", String(format: "%.1f", temp)),
            ("RN1", "0"),
            ("UUU", "1.4"),
            ("VVV", "-1.9"),
            ("REH", "54"),
            ("PTY", "0"),
            ("VEC", "315"),
            ("WSD", "2.4"),
        ]

        let items = pairs.map { category, value -> [String: Any] in
            [
                "baseDate": baseDate,
                "baseTime": baseTime,
                "category": category,
                "nx": nx,
                "ny": ny,
                "obsrValue": value,
            ]
        }
        return wrapItems(items)
    }

    private static func makeUltraShortForecastJSON(query: [String: String]) -> [String: Any] {
        let baseDate = query["base_date"] ?? "20261126"
        let baseTime = query["base_time"] ?? "2230"
        let nx = Int(query["nx"] ?? "60") ?? 60
        let ny = Int(query["ny"] ?? "127") ?? 127
        let issued = KMACalendar.parseKST(dateString: baseDate, timeString: baseTime) ?? Date()
        let baseTemp = baselineTemp(nx: nx, ny: ny, baseDate: baseDate)

        // 발표 정시 기준 향후 6개 정시 슬롯
        let issuedComps = KMACalendar.components(for: issued)
        let hourAnchor = KMACalendar.makeDateKST(
            year: issuedComps.year ?? 2026,
            month: issuedComps.month ?? 11,
            day: issuedComps.day ?? 26,
            hour: issuedComps.hour ?? 0,
            minute: 0
        ) ?? issued

        var items: [[String: Any]] = []
        for step in 1...6 {
            let validAt = KMACalendar.addingHoursKST(step, to: hourAnchor)
            let fcstDate = KMACalendar.baseDateString(for: validAt)
            let fcstTime = KMACalendar.baseTimeString(for: validAt)
            let temp = baseTemp + Double(step % 3) - 1.0
            let sky = step <= 2 ? "1" : "3"

            let pairs: [(String, String)] = [
                ("T1H", String(format: "%.1f", temp)),
                ("RN1", "강수없음"),
                ("SKY", sky),
                ("UUU", "1.2"),
                ("VVV", "-1.6"),
                ("REH", "\(52 + step * 2)"),
                ("PTY", "0"),
                ("LGT", "0"),
                ("VEC", "310"),
                ("WSD", "2.2"),
            ]

            for (cat, val) in pairs {
                items.append([
                    "baseDate": baseDate,
                    "baseTime": baseTime,
                    "category": cat,
                    "fcstDate": fcstDate,
                    "fcstTime": fcstTime,
                    "fcstValue": val,
                    "nx": nx,
                    "ny": ny,
                ])
            }
        }
        return wrapItems(items)
    }

    private static func makeShortTermForecastJSON(query: [String: String]) -> [String: Any] {
        let baseDate = query["base_date"] ?? "20261126"
        let baseTime = query["base_time"] ?? "2000"
        let nx = Int(query["nx"] ?? "60") ?? 60
        let ny = Int(query["ny"] ?? "127") ?? 127
        let issued = KMACalendar.parseKST(dateString: baseDate, timeString: baseTime) ?? Date()
        let baseTemp = baselineTemp(nx: nx, ny: ny, baseDate: baseDate)

        var items: [[String: Any]] = []
        for step in 1...72 {
            let validAt = KMACalendar.addingHoursKST(step, to: issued)
            let fcstDate = KMACalendar.baseDateString(for: validAt)
            let fcstTime = KMACalendar.baseTimeString(for: validAt)
            let hour = KMACalendar.hourKST(for: validAt)

            let diurnalDelta: Double
            switch hour {
            case 5...7: diurnalDelta = -3.5
            case 13...16: diurnalDelta = 4.5
            default: diurnalDelta = 0.0
            }
            let temp = baseTemp + diurnalDelta
            let isRainSlot = (step >= 30 && step <= 33)

            var pairs: [(String, String)] = [
                ("TMP", String(format: "%.0f", temp.rounded())),
                ("UUU", "1.1"),
                ("VVV", "-1.4"),
                ("VEC", "295"),
                ("WSD", "2.5"),
                ("SKY", isRainSlot ? "4" : (hour >= 12 ? "3" : "1")),
                ("PTY", isRainSlot ? "1" : "0"),
                ("POP", isRainSlot ? "60" : "10"),
                ("PCP", isRainSlot ? "1.0mm 미만" : "강수없음"),
                ("REH", isRainSlot ? "80" : "55"),
                ("SNO", "적설없음"),
            ]

            if hour == 6 {
                pairs.append(("TMN", String(format: "%.1f", baseTemp - 4.0)))
            }
            if hour == 15 {
                pairs.append(("TMX", String(format: "%.1f", baseTemp + 5.0)))
            }

            for (cat, val) in pairs {
                items.append([
                    "baseDate": baseDate,
                    "baseTime": baseTime,
                    "category": cat,
                    "fcstDate": fcstDate,
                    "fcstTime": fcstTime,
                    "fcstValue": val,
                    "nx": nx,
                    "ny": ny,
                ])
            }
        }
        return wrapItems(items)
    }

    private static func makeVersionJSON(query: [String: String]) -> [String: Any] {
        let fileType = query["ftype"] ?? "SHRT"
        let baseDateTime = query["basedatetime"] ?? "202611262000"
        return wrapItems([
            [
                "filetype": fileType,
                "version": baseDateTime,
            ],
        ])
    }

    private static func makeMidLandJSON(query: [String: String]) -> [String: Any] {
        let regId = query["regId"] ?? "11B00000"
        return wrapItems([
            [
                "regId": regId,
                "rnSt4Am": 20, "rnSt4Pm": 30,
                "rnSt5Am": 10, "rnSt5Pm": 20,
                "rnSt6Am": 30, "rnSt6Pm": 60,
                "rnSt7Am": 20, "rnSt7Pm": 10,
                "rnSt8": 20,
                "rnSt9": 10,
                "rnSt10": 20,
                "wf4Am": "맑음", "wf4Pm": "구름많음",
                "wf5Am": "맑음", "wf5Pm": "맑음",
                "wf6Am": "구름많음", "wf6Pm": "흐리고 비",
                "wf7Am": "구름많음", "wf7Pm": "맑음",
                "wf8": "구름많음",
                "wf9": "맑음",
                "wf10": "구름많음",
            ],
        ])
    }

    private static func makeMidTemperatureJSON(query: [String: String]) -> [String: Any] {
        let regId = query["regId"] ?? "11B10101"
        return wrapItems([
            [
                "regId": regId,
                "taMin4": 1, "taMin4Low": 1, "taMin4High": 1, "taMax4": 10, "taMax4Low": 1, "taMax4High": 1,
                "taMin5": 2, "taMin5Low": 1, "taMin5High": 1, "taMax5": 11, "taMax5Low": 1, "taMax5High": 1,
                "taMin6": 3, "taMin6Low": 1, "taMin6High": 2, "taMax6": 9, "taMax6Low": 1, "taMax6High": 2,
                "taMin7": -1, "taMin7Low": 2, "taMin7High": 1, "taMax7": 7, "taMax7Low": 1, "taMax7High": 2,
                "taMin8": -2, "taMin8Low": 2, "taMin8High": 2, "taMax8": 6, "taMax8Low": 2, "taMax8High": 2,
                "taMin9": 0, "taMin9Low": 2, "taMin9High": 2, "taMax9": 8, "taMax9Low": 2, "taMax9High": 2,
                "taMin10": 1, "taMin10Low": 2, "taMin10High": 2, "taMax10": 9, "taMax10Low": 2, "taMax10High": 2,
            ],
        ])
    }

    private static func makeMidOutlookJSON(query: [String: String]) -> [String: Any] {
        [
            "response": [
                "header": [
                    "resultCode": "00",
                    "resultMsg": "NORMAL_SERVICE",
                ],
                "body": [
                    "dataType": "JSON",
                    "items": [
                        "item": [
                            [
                                "wfSv": "[예시 Mock 전망] 기압골의 영향으로 기간 중반 구름많고 비가 내리는 날이 있겠으며, 기온은 평년과 비슷하겠습니다.",
                            ],
                        ],
                    ],
                    "pageNo": 1,
                    "numOfRows": 10,
                    "totalCount": 1,
                ],
            ],
        ]
    }
}
