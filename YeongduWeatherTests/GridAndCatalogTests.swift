import Foundation
import Testing

@Suite("기상청 격자 좌표 변환 및 중기 지역 매핑 테스트")
struct GridAndCatalogTests {
    @Test("전국 행정구역 검색은 공식 격자와 기존 식별자를 사용한다")
    func nationwideAdministrativeSearch() throws {
        let examples: [(String, String, Int, Int)] = [
            ("서울특별시", "1100000000", 60, 127),
            ("세종특별자치시", "3611000000", 66, 103),
            ("정읍시", "5218000000", 58, 83),
            ("고창군", "5279000000", 56, 80),
            ("울릉군", "4794000000", 127, 127),
            ("안양시동안구평촌동", "4117357000", 60, 123),
            ("전라북도 정읍시 신태인읍", "5218025000", 59, 86),
            ("내장상동", "5218053500", 58, 83),
            ("수유1동", "1130561500", 60, 128)
        ]
        for (query, code, x, y) in examples {
            let match = try #require(DomesticLocationCatalog.search(query: query).first)
            #expect(match.administrativeCode == code, "Wrong match for \(query)")
            #expect(match.grid == GridCoordinate(nx: x, ny: y), "Wrong grid for \(query)")
            #expect(DomesticLocationCatalog.location(for: match.id)?.id == match.id)
        }
        #expect(DomesticLocationCatalog.search(query: "안양시").first?.id == "kr.gyeonggi.anyang")
        #expect(DomesticLocationCatalog.search(query: "강원도 춘천시").first?.id == "kr.gangwon.chuncheon")
        #expect(DomesticLocationCatalog.search(query: "전남 목포시").first?.id == "kr.jeonnam.mokpo")
        #expect(DomesticLocationCatalog.search(query: "패스트푸드").isEmpty)
        let bisan = DomesticLocationCatalog.search(query: "비산동")
        #expect(bisan.first?.displayName == "경상북도 구미시 비산동")
        #expect(bisan.contains { $0.displayName == "경기도 안양시 동안구 비산1동" })
        #expect(Set(bisan.map(\.id)).count == bisan.count)
        #expect(DomesticLocationCatalog.search(query: "안양비산동").first?.displayName.contains("안양시 동안구 비산") == true)
    }

    @Test("기존 저장 지역도 동일한 ID와 격자로 오늘부터 중기까지 10일을 조회한다")
    func searchGridLoadsTenDaysFromStoredLocation() async throws {
        let location = try #require(DomesticLocationCatalog.search(query: "내장상동").first)
        let stored = WeatherLocation(id: location.id, displayName: location.displayName,
                                     administrativeCode: location.administrativeCode, grid: location.grid)
        let encoded = try JSONEncoder().encode(stored)
        let decoded = try JSONDecoder().decode(WeatherLocation.self, from: encoded)

        let now = try #require(KMACalendar.parseKST(dateString: "20261201", timeString: "1420"))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = WeatherServiceFactory.makeRepository(
            configuration: .mockFixtures, accessMode: .readWrite, rootDirectoryURL: folder,
            appGroupIdentifier: nil, clock: FixedWeatherClock(now: now)
        )
        let result = try await repository.weather(for: decoded)
        #expect(result.snapshot.grid == location.grid)
        #expect(result.snapshot.current != nil)
        #expect(!result.snapshot.hourly.isEmpty)
        #expect(result.snapshot.midTermRegion?.landRegId == "11F10000")
        #expect(result.snapshot.midTermRegion?.temperatureRegId == "11F10203")
        let today = KMACalendar.startOfDayKST(for: now)
        let expectedDays = (0..<10).map { KMACalendar.addingDaysKST($0, to: today) }
        #expect(result.freshness.upcomingDailyForecasts.map(\.startOfDayKST) == expectedDays)
        #expect(result.snapshot.daily.first?.minTemperature?.source == .shortTermDailyExtrema)
        #expect(result.snapshot.daily.first?.maxTemperature?.source == .shortTermDailyExtrema)
    }

    @Test("검색명, 저장 지역 표시명과 중기 기온 지점을 독립적으로 유지한다")
    func weatherLocationDisplayNameAndMidTermCodes() throws {
        let examples = [
            ("전북특별자치도 정읍시", "정읍시", "11F10000", "11F10203"),
            ("경기도 안양시", "안양시", "11B00000", "11B20602"),
            ("경기도 수원시", "수원시", "11B00000", "11B20601"),
            ("서울특별시", "서울", "11B00000", "11B10101"),
            ("부산광역시", "부산", "11H20000", "11H20201"),
            ("제주특별자치도 제주시", "제주시", "11G00000", "11G00201"),
            ("전북특별자치도 고창군", "고창군", "11F10000", "21F10601"),
            ("강원특별자치도 고성군", "고성군", "11D20000", "11D20402"),
            ("경상남도 고성군", "고성군", "11H20000", "11H20404"),
            ("인천광역시 옹진군", "옹진군", "11B00000", ""),
        ]
        for (fullName, shortName, land, temp) in examples {
            let match = try #require(DomesticLocationCatalog.search(query: fullName).first)
            #expect(match.displayName == fullName)
            #expect(DomesticLocationCatalog.shortDisplayName(for: match) == shortName)
            let stored = try #require(DomesticLocationCatalog.location(for: match.id))
            #expect(DomesticLocationCatalog.shortDisplayName(for: stored) == shortName)
            let code = try #require(match.administrativeCode)
            let region = try #require(MidTermRegionCatalog.regionCode(forAdministrativeCode: code))
            #expect(region.landRegId == land)
            #expect(region.temperatureRegId == temp)
            #expect(MidTermRegionCatalog.isApproved(regionCode: region))
        }
        let home = WeatherLocation(id: "kr.busan", displayName: "우리 집", grid: try .validated(nx: 98, ny: 76))
        #expect(DomesticLocationCatalog.shortDisplayName(for: home) == "우리 집")
    }

    @Test("기준점 (38°N, 126°E)이 정확히 (43, 136)으로 변환된다")
    func originProjectionExactMatch() throws {
        let grid = try KMAGridConverter.grid(latitude: 38.0, longitude: 126.0)
        #expect(grid == GridCoordinate(nx: 43, ny: 136))

        let inverse = try KMAGridConverter.coordinate(for: grid)
        #expect(abs(inverse.latitude - 38.0) < 1e-4)
        #expect(abs(inverse.longitude - 126.0) < 1e-4)
    }

    @Test("국내 주요 도시·도서·동서남북 경계 지점이 공식 격자표와 일치한다")
    func representativeDomesticLocationsMatchOfficialGrid() throws {
        let cases: [(name: String, lat: Double, lon: Double, nx: Int, ny: Int)] = [
            ("서울특별시", 37.5665, 126.9780, 60, 127),
            ("인천광역시", 37.4563, 126.7052, 55, 124),
            ("부산광역시", 35.1796, 129.0756, 98, 76),
            ("대구광역시", 35.868542, 128.603553, 89, 90),
            ("대전광역시", 36.3504, 127.3845, 67, 100),
            ("광주광역시", 35.1595, 126.8526, 58, 74),
            ("강릉시", 37.749136, 128.878497, 92, 131),
            ("제주시", 33.4996, 126.5312, 53, 38),
            ("서귀포시", 33.252350, 126.512556, 52, 33),
            ("울릉군", 37.4844, 130.9057, 127, 127),
            ("독도", 37.2420, 131.8643, 144, 123),
            ("백령면", 37.9606, 124.7203, 21, 135),
        ]

        for item in cases {
            let converted = try KMAGridConverter.grid(latitude: item.lat, longitude: item.lon)
            #expect(
                converted == GridCoordinate(nx: item.nx, ny: item.ny),
                "Mismatch for \(item.name): got \(converted)"
            )
        }
    }

    @Test("모든 모서리·대표 격자의 중심점 역변환 후 재변환 시 원래 격자로 복원된다")
    func roundTripGridCentersAndCorners() throws {
        let sampleGrids: [GridCoordinate] = [
            try GridCoordinate.validated(nx: 1, ny: 1),
            try GridCoordinate.validated(nx: 1, ny: 253),
            try GridCoordinate.validated(nx: 149, ny: 1),
            try GridCoordinate.validated(nx: 149, ny: 253),
            try GridCoordinate.validated(nx: 60, ny: 127),
            try GridCoordinate.validated(nx: 53, ny: 38),
            try GridCoordinate.validated(nx: 144, ny: 123),
        ]

        for grid in sampleGrids {
            let centerCoord = try KMAGridConverter.coordinate(for: grid)
            let roundTripped = try KMAGridConverter.grid(for: centerCoord)
            #expect(roundTripped == grid)
        }
    }

    @Test("격자 반올림 경계 전후에서 인접 셀로 단조롭게 이동한다")
    func gridRoundingBoundaryTransition() throws {
        let center60 = try KMAGridConverter.coordinate(for: GridCoordinate.validated(nx: 60, ny: 127))
        let center61 = try KMAGridConverter.coordinate(for: GridCoordinate.validated(nx: 61, ny: 127))
        let midLon = (center60.longitude + center61.longitude) * 0.5
        let midLat = (center60.latitude + center61.latitude) * 0.5

        let westSide = try KMAGridConverter.grid(latitude: midLat, longitude: midLon - 0.002)
        let eastSide = try KMAGridConverter.grid(latitude: midLat, longitude: midLon + 0.002)
        #expect(westSide.nx == 60)
        #expect(eastSide.nx == 61)
    }

    @Test("비유한 좌표, 위경도 범위 초과, 기상청 격자 영역 밖 좌표를 정확히 거부한다")
    func invalidAndOutOfDomainCoordinatesRejected() {
        #expect(throws: KMAGridConversionError.nonFiniteCoordinate) {
            _ = try KMAGridConverter.grid(latitude: .nan, longitude: 127.0)
        }
        #expect(throws: KMAGridConversionError.nonFiniteCoordinate) {
            _ = try KMAGridConverter.grid(latitude: 37.5, longitude: .infinity)
        }
        #expect(throws: KMAGridConversionError.outOfCoordinateBounds(latitude: 95.0, longitude: 127.0)) {
            _ = try KMAGridConverter.grid(latitude: 95.0, longitude: 127.0)
        }

        // 국외 좌표(도쿄 35.6762°N, 139.6503°E)는 nx > 149 영역 밖
        #expect {
            _ = try KMAGridConverter.grid(latitude: 35.6762, longitude: 139.6503)
        } throws: { error in
            if case KMAGridConversionError.outsideKMAGridDomain = error {
                return true
            }
            return false
        }

        #expect(GridCoordinate(nx: 0, ny: 100) == nil)
        #expect(GridCoordinate(nx: 150, ny: 100) == nil)
        #expect(GridCoordinate(nx: 60, ny: 254) == nil)
    }

    @Test("중기예보 카탈로그 매핑 및 비관측 해상 격자 비매핑을 검증한다")
    func midTermRegionCatalogMapping() throws {
        let seoul = MidTermRegionCatalog.regionCode(for: "kr.seoul")
        #expect(seoul?.landRegId == "11B00000")
        #expect(seoul?.temperatureRegId == "11B10101")
        #expect(seoul?.outlookStationId == "109")

        // 강원 영서(춘천) vs 영동(강릉) 분리 확인
        let chuncheon = MidTermRegionCatalog.regionCode(for: "kr.gangwon.chuncheon")
        let gangneung = MidTermRegionCatalog.regionCode(for: "kr.gangwon.gangneung")
        #expect(chuncheon?.landRegId == "11D10000")
        #expect(gangneung?.landRegId == "11D20000")

        // 같은 격자(60, 127)를 공유하는 두 지역은 표시 이름을 각각 보존한다
        let locSeoul = try #require(MidTermRegionCatalog.location(for: "kr.seoul"))
        let locJongno = try #require(MidTermRegionCatalog.location(for: "kr.seoul.jongno"))
        #expect(locSeoul.grid == locJongno.grid)
        #expect(locSeoul.displayName != locJongno.displayName)

        // 비관측 남서해상 모서리 격자 (1, 1)는 임의로 인접 도시에 매핑하지 않는다
        let oceanGrid = try GridCoordinate.validated(nx: 1, ny: 1)
        #expect(MidTermRegionCatalog.regionCode(forExactGrid: oceanGrid) == nil)
    }
}
