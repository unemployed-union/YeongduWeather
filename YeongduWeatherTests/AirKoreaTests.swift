import Foundation
import Testing

@Suite("에어코리아 선택 기능")
struct AirKoreaTests {
    @Test("PM 등급 경계와 0 농도를 유지한다")
    func gradeBoundaries() {
        for (pollutant, cutoffs) in [(AirPollutant.pm10, [30, 80, 150]), (.pm25, [15, 35, 75])] {
            #expect(pollutant.grade(for: 0) == .good)
            for (index, threshold) in cutoffs.enumerated() {
                #expect(pollutant.grade(for: threshold).rawValue == index)
                #expect(pollutant.grade(for: threshold + 1).rawValue == index + 1)
            }
        }
        #expect(AirQualityReading(id: .now, pm10: nil, pm25: 0).grade == .good)
        #expect(AirQualityReading(id: .now, pm10: 31, pm25: 76).grade == .veryPoor)
    }

    @Test("측정망, 지원 물질, 거리와 권역을 사용하고 먼 측정소는 제외한다")
    func stationSelectionAndRegionalForecast() throws {
        let origin = try Coordinate2D(latitude: 37.50, longitude: 127.0)
        let stations = [
            try station("가까운 도로변", lon: 127.001, network: "도로변대기", pollutants: [.pm10]),
            try station("도시대기", lon: 127.02),
            try station("먼 측정소", lon: 127.9),
            try station("다른 시도", lon: 127.001, address: "경기 광명시"),
        ]
        let matches = AirKoreaRegion.rank(stations, near: origin, province: "서울")
        #expect(matches.map(\.station.name) == ["도시대기", "가까운 도로변"])
        #expect(matches.first?.distanceKm ?? 0 > 1)
        #expect(AirKoreaRegion.forecastRegion(code: "4148000000", name: "경기도 파주시", observedProvince: nil) == "경기북부")
        #expect(AirKoreaRegion.forecastRegion(code: nil, name: "경기도 양평군", observedProvince: "경기도") == "경기남부")
        #expect(AirKoreaRegion.forecastRegion(code: nil, name: "강원특별자치도 강릉시", observedProvince: nil) == "강원영동")
        #expect(AirKoreaRegion.forecastRegion(code: "5176000000", name: "강원특별자치도 평창군 대관령면", observedProvince: nil) == "강원영서")
        #expect(AirKoreaRegion.forecastRegion(code: "1221000000", name: "전남광주통합특별시 동구", observedProvince: nil) == "광주")
        #expect(AirKoreaRegion.forecastRegion(code: "4100000000", name: "경기도", observedProvince: nil) == nil)
    }

    @Test("공식 JSON 배열을 파싱하고 점검, 결측, 다음날 00시를 분리한다")
    func providerPayloads() async throws {
        let transport = AirKoreaFixtureTransport()
        let provider = AirKoreaProvider(credentials: AirKoreaFixtureCredential(), transport: transport)
        let stations = try await provider.stations()
        let location = try #require(stations.first)
        #expect(location.coordinate.latitude == 37.5)
        #expect(location.pollutants == Set([.pm10, .pm25]))
        let observations = try await provider.observations(station: location)
        #expect(observations.count == 2)
        #expect(observations.first?.pm10 == 0)
        #expect(observations.first?.pm25 == nil)
        #expect(observations.last?.pm10 == nil)
        #expect(observations.last?.pm25 == 12)
        let midnight = try #require(KMACalendar.parseKST(dateString: "20261203", timeString: "0000"))
        #expect(observations.last?.id == midnight)
        let daily = try await provider.forecasts(pollutant: .pm10, date: midnight, weekly: false)
        #expect(daily.first?.grade(for: "서울") == "매우 나쁨")
        #expect(daily.first?.grade(for: "강원영동") == "좋음")
        let weekly = try await provider.forecasts(pollutant: .pm25, date: midnight, weekly: true)
        #expect(weekly.first?.grade(for: "서울") == "낮음")
        #expect(weekly.first?.isWeekly == true)
        #expect(weekly.last?.reportingRegion(for: "경기북부") == "수도권")
        #expect(await transport.paths.count == 4)
    }

    @Test("미등록 키와 활용 거부·일일 호출 한도를 구분한다")
    func credentialsAndApproval() async {
        let denied = AirKoreaFixtureTransport(responseCode: "20")
        let missingProvider = AirKoreaProvider(credentials: AirKoreaFixtureCredential(missing: true), transport: denied)
        do {
            try await missingProvider.verifyStations()
            Issue.record("Expected missing key")
        } catch {
            #expect(AirKoreaIssue(error) == .missingKey)
        }
        #expect(await denied.paths.isEmpty)
        let deniedProvider = AirKoreaProvider(credentials: AirKoreaFixtureCredential(), transport: denied)
        do {
            try await deniedProvider.verifyStations()
            Issue.record("Expected denied access")
        } catch {
            #expect(AirKoreaIssue(error) == .denied)
        }
        #expect(AirKoreaIssue(KMAUpstreamError.rateLimited(retryAfterSeconds: nil)) == .quota)
    }

    @Test("동일 측정소를 합치고 점검 시 대체 측정소, 오프라인 시 저장 자료를 사용한다")
    func coalescingAndOfflineCache() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = try #require(KMACalendar.parseKST(dateString: "20261202", timeString: "1420"))
        let provider = AirKoreaRepositoryFixture(date: now, stations: [try station("점검", lon: 127), try station("대체", lon: 127.01)])
        let repository = AirKoreaRepository(root: root, clock: FixedWeatherClock(now: now), provider: provider)
        let target = AirQualityLocation(location: DomesticLocationCatalog.defaultLocation,
                                        coordinate: try Coordinate2D(latitude: 37.5, longitude: 127.0))
        let active = AirKoreaConfiguration(enabled: true, keySource: .shared)
        async let first = repository.airQuality(for: target, configuration: active)
        async let second = repository.airQuality(for: target, configuration: active)
        let results = await [first, second]
        #expect(results.allSatisfy { $0.snapshot?.match.station.name == "대체" })
        #expect(results.allSatisfy { $0.snapshot?.current?.pm10 == 0 })
        #expect(await provider.stationCalls == 1)
        #expect(await provider.observationCalls == ["점검": 1, "대체": 1])

        await provider.goOffline()
        let later = now.addingTimeInterval(2 * 3600)
        let offline = AirKoreaRepository(root: root, clock: FixedWeatherClock(now: later), provider: provider)
        let cached = await offline.cached(for: target)
        #expect(cached?.isStale == true)
        let fallback = await offline.airQuality(for: target, configuration: active)
        #expect(fallback.snapshot?.match.station.name == "대체")
        #expect(fallback.issue == .unavailable)

        let off = await repository.airQuality(for: target, configuration: AirKoreaConfiguration(enabled: false, keySource: .shared))
        #expect(off.snapshot == nil)
    }

    private func station(_ name: String, lon: Double, network: String = "도시대기",
                         address: String = "서울 종로구", pollutants: Set<AirPollutant> = [.pm10, .pm25]) throws -> AirQualityStation {
        AirQualityStation(name: name, address: address, network: network, pollutants: pollutants,
                          coordinate: try Coordinate2D(latitude: 37.5, longitude: lon))
    }
}

private struct AirKoreaFixtureCredential: KMACredentialProviding {
    var missing = false

    func serviceKey() throws -> String {
        if missing { throw KMACredentialError.missingServiceKey }
        return "unit-test+%2F"
    }
}

private actor AirKoreaFixtureTransport: KMAUpstreamTransport {
    nonisolated let isMockTransport = true
    let responseCode: String
    private(set) var paths: [String] = []

    init(responseCode: String = "00") { self.responseCode = responseCode }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        paths.append(url.lastPathComponent)
        #expect(url.absoluteString.contains("serviceKey=unit-test%2B%2F"))
        let items: String
        switch url.lastPathComponent {
        case "getMsrstnList":
            items = #"[{"stationName":"종로구","addr":"서울 종로구","mangName":"도시대기","item":"PM10,PM2.5","dmY":"37.5","dmX":127.0}]"#
        case "getMsrstnAcctoRltmMesureDnsty":
            items = #"[{"dataTime":"2026-12-02 24:00","pm10Value":"30","pm10Flag":"장비점검","pm25Value":12},{"dataTime":"2026-12-02 22:00","pm10Value":0,"pm25Value":"-","pm10Grade":"4"},{"dataTime":"2026-12-02 23:00","pm10Value":"-","pm25Value":null}]"#
        case "getMinuDustFrcstDspth":
            items = #"[{"informCode":"PM10","informData":"2026-12-03","dataTime":"2026-12-02 17시 발표","informGrade":"서울 : 매우나쁨, 영동: 좋음"}]"#
        case "getMinuDustWeekFrcstDspth":
            items = #"[{"presnatnDt":"2026-12-02","frcstOneDt":"2026-12-05","frcstOneCn":"서울: 낮음","frcstTwoDt":"2026-12-06","frcstTwoCn":"수도권: 높음"}]"#
        default:
            Issue.record("Unexpected endpoint")
            items = "[]"
        }
        let json = """
        {"response":{"header":{"resultCode":"\(responseCode)","resultMsg":"fixture"},"body":{"pageNo":1,"items":\(items)}}}
        """
        return (Data(json.utf8), try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    }
}

private actor AirKoreaRepositoryFixture: AirKoreaProviding {
    let date: Date
    let stationList: [AirQualityStation]
    var offline = false
    private(set) var stationCalls = 0
    private(set) var observationCalls: [String: Int] = [:]

    init(date: Date, stations: [AirQualityStation]) {
        self.date = date
        self.stationList = stations
    }

    func goOffline() { offline = true }

    func stations() async throws -> [AirQualityStation] {
        stationCalls += 1
        return stationList
    }

    func observations(station: AirQualityStation) async throws -> [AirQualityReading] {
        observationCalls[station.name, default: 0] += 1
        if offline { throw KMAUpstreamError.networkUnavailable("fixture") }
        if station.name == "점검" { return [] }
        return [AirQualityReading(id: date.addingTimeInterval(-1200), pm10: 0, pm25: 18)]
    }

    func forecasts(pollutant: AirPollutant, date: Date, weekly: Bool) async throws -> [AirQualityForecast] { [] }
}
