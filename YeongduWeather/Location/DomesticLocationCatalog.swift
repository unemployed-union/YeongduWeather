import Foundation

/// 국내 주요 시·도 및 시·군·구 검색 카탈로그.
/// `MidTermRegionCatalog`의 기준 항목을 재사용하고 전국 주요 생활권 행정구역을 확장 제공한다.
public enum DomesticLocationCatalog {
    public struct SearchableItem: Identifiable, Hashable, Sendable {
        public var id: LocationID { location.id }
        public let location: WeatherLocation
        public let keywords: [String]
        public let normalizedSearchText: String
    }

    /// 대한민국 영역(독도·마라도·백령도 포함) 대략 경계 검사
    public static func isLikelyWithinKoreaBounds(latitude: Double, longitude: Double) -> Bool {
        (32.9...38.7).contains(latitude) && (124.3...132.1).contains(longitude)
    }

    public static let defaultLocation: WeatherLocation = {
        MidTermRegionCatalog.location(for: "kr.seoul")!
    }()

    public static let allLocations: [WeatherLocation] = {
        var list = MidTermRegionCatalog.entries.map(\.location)
        var existingIDs = Set(list.map(\.id))

        let additional: [(id: String, name: String, admin: String, nx: Int, ny: Int, midLookupID: LocationID)] = [
            // 서울 주요 구
            ("kr.seoul.gangnam", "서울 강남구", "1168000000", 61, 126, "kr.seoul"),
            ("kr.seoul.seocho", "서울 서초구", "1165000000", 61, 125, "kr.seoul"),
            ("kr.seoul.songpa", "서울 송파구", "1171000000", 62, 126, "kr.seoul"),
            ("kr.seoul.mapo", "서울 마포구", "1144000000", 59, 127, "kr.seoul"),
            ("kr.seoul.yeongdeungpo", "서울 영등포구", "1156000000", 58, 126, "kr.seoul"),
            ("kr.seoul.yongsan", "서울 용산구", "1117000000", 60, 126, "kr.seoul"),
            ("kr.seoul.seongdong", "서울 성동구", "1120000000", 61, 127, "kr.seoul"),
            ("kr.seoul.nowon", "서울 노원구", "1135000000", 61, 129, "kr.seoul"),
            ("kr.seoul.gangseo", "서울 강서구", "1150000000", 58, 126, "kr.seoul"),
            ("kr.seoul.gwanak", "서울 관악구", "1162000000", 59, 125, "kr.seoul"),

            // 부산·대구·인천·광주·대전·울산 주요 구·군
            ("kr.busan.haeundae", "부산 해운대구", "2635000000", 99, 75, "kr.busan"),
            ("kr.busan.busanjin", "부산 부산진구", "2623000000", 97, 75, "kr.busan"),
            ("kr.busan.suyeong", "부산 수영구", "2650000000", 99, 75, "kr.busan"),
            ("kr.daegu.suseong", "대구 수성구", "2726000000", 89, 90, "kr.daegu"),
            ("kr.daegu.jung", "대구 중구", "2711000000", 89, 90, "kr.daegu"),
            ("kr.incheon.yeonsu", "인천 연수구", "2818500000", 55, 123, "kr.incheon"),
            ("kr.incheon.bupyeong", "인천 부평구", "2823700000", 55, 125, "kr.incheon"),
            ("kr.incheon.ganghwa", "인천 강화군", "2871000000", 51, 130, "kr.incheon"),
            ("kr.gwangju.seo", "광주 서구", "2914000000", 59, 74, "kr.gwangju"),
            ("kr.daejeon.yuseong", "대전 유성구", "3020000000", 67, 101, "kr.daejeon"),
            ("kr.ulsan.nam", "울산 남구", "3114000000", 102, 84, "kr.ulsan"),

            // 경기 주요 시
            ("kr.gyeonggi.seongnam", "경기도 성남시", "4113000000", 62, 123, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.bundang", "경기도 성남시 분당구", "4113500000", 62, 123, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.goyang", "경기도 고양시", "4128000000", 57, 128, "kr.gyeonggi.paju"),
            ("kr.gyeonggi.yongin", "경기도 용인시", "4146000000", 64, 119, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.hwaseong", "경기도 화성시", "4159000000", 57, 119, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.bucheon", "경기도 부천시", "4119000000", 56, 125, "kr.incheon"),
            ("kr.gyeonggi.anyang", "경기도 안양시", "4117000000", 59, 123, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.ansan", "경기도 안산시", "4127000000", 58, 121, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.pyeongtaek", "경기도 평택시", "4122000000", 62, 114, "kr.gyeonggi.suwon"),
            ("kr.gyeonggi.uijeongbu", "경기도 의정부시", "4115000000", 61, 130, "kr.gyeonggi.paju"),
            ("kr.gyeonggi.gimpo", "경기도 김포시", "4157000000", 55, 128, "kr.incheon"),

            // 강원·충청·전라·경상·제주 주요 시·군
            ("kr.gangwon.donghae", "강원특별자치도 동해시", "5117000000", 97, 127, "kr.gangwon.gangneung"),
            ("kr.gangwon.pyeongchang", "강원특별자치도 평창군", "5176000000", 84, 123, "kr.gangwon.wonju"),
            ("kr.chungbuk.jecheon", "충청북도 제천시", "4315000000", 81, 118, "kr.chungbuk.chungju"),
            ("kr.chungnam.asan", "충청남도 아산시", "4420000000", 60, 110, "kr.chungnam.cheonan"),
            ("kr.chungnam.gongju", "충청남도 공주시", "4415000000", 63, 102, "kr.sejong"),
            ("kr.chungnam.boryeong", "충청남도 보령시", "4418000000", 54, 100, "kr.chungnam.seosan"),
            ("kr.jeonbuk.iksan", "전북특별자치도 익산시", "5214000000", 60, 91, "kr.jeonbuk.jeonju"),
            ("kr.jeonnam.suncheon", "전라남도 순천시", "4615000000", 70, 70, "kr.jeonnam.yeosu"),
            ("kr.jeonnam.naju", "전라남도 나주시", "4617000000", 56, 71, "kr.gwangju"),
            ("kr.gyeongbuk.gyeongju", "경상북도 경주시", "4713000000", 100, 91, "kr.gyeongbuk.pohang"),
            ("kr.gyeongbuk.gumi", "경상북도 구미시", "4719000000", 84, 96, "kr.daegu"),
            ("kr.gyeongnam.gimhae", "경상남도 김해시", "4825000000", 95, 77, "kr.gyeongnam.changwon"),
            ("kr.gyeongnam.geoje", "경상남도 거제시", "4831000000", 90, 69, "kr.gyeongnam.changwon"),
            ("kr.gyeongnam.tongyeong", "경상남도 통영시", "4822000000", 87, 68, "kr.gyeongnam.changwon"),
            ("kr.jeju.seongsan", "제주 서귀포시 성산읍", "5013025900", 60, 37, "kr.jeju.seogwipo"),
            ("kr.jeju.hallim", "제주 제주시 한림읍", "5011025000", 48, 36, "kr.jeju"),
        ]

        for entry in additional {
            let id = LocationID(rawValue: entry.id)
            guard !existingIDs.contains(id),
                  let grid = GridCoordinate(nx: entry.nx, ny: entry.ny) else {
                continue
            }
            let mid = MidTermRegionCatalog.regionCode(for: entry.midLookupID)
                ?? MidTermRegionCatalog.regionCode(forAdministrativeCode: entry.admin)
            list.append(WeatherLocation(
                id: id,
                displayName: entry.name,
                administrativeCode: entry.admin,
                grid: grid,
                midTermRegion: mid
            ))
            existingIDs.insert(id)
        }

        return list
    }()

    private static let searchableItems: [SearchableItem] = {
        allLocations.map { loc in
            let stripped = Self.stripAdministrativeSuffixes(from: loc.displayName)
            let tokens = loc.displayName
                .split(separator: " ")
                .map(String.init)
            let combined = ([loc.displayName, stripped] + tokens)
                .joined(separator: " ")
                .lowercased()
                .replacingOccurrences(of: " ", with: "")
            return SearchableItem(
                location: loc,
                keywords: tokens + [stripped],
                normalizedSearchText: combined
            )
        }
    }()

    /// 검색어로 국내 지역 목록을 조회한다. 빈 문자열이면 주요 대표 도시 목록을 반환한다.
    public static func search(query: String) -> [WeatherLocation] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Array(allLocations.prefix(20))
        }

        let normalizedQuery = trimmed
            .lowercased()
            .replacingOccurrences(of: " ", with: "")

        let queryTokens = trimmed
            .lowercased()
            .split(separator: " ")
            .map(String.init)

        var scored: [(location: WeatherLocation, score: Int)] = []

        for item in searchableItems {
            let nameLower = item.location.displayName.lowercased()
            if nameLower == trimmed.lowercased() || item.keywords.contains(where: { $0.lowercased() == trimmed.lowercased() }) {
                scored.append((item.location, 100))
            } else if nameLower.hasPrefix(trimmed.lowercased()) || item.keywords.contains(where: { $0.lowercased().hasPrefix(trimmed.lowercased()) }) {
                scored.append((item.location, 80))
            } else if item.normalizedSearchText.contains(normalizedQuery) {
                scored.append((item.location, 60))
            } else if queryTokens.allSatisfy({ token in item.normalizedSearchText.contains(token) }) {
                scored.append((item.location, 40))
            }
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.location.displayName < rhs.location.displayName
            }
            .map(\.location)
    }

    public static func location(for id: LocationID) -> WeatherLocation? {
        allLocations.first { $0.id == id }
    }

    /// 정확히 같은 격자를 가진 등록 지역이 있으면 반환한다 (해상·국외 격자는 인접 매핑하지 않음).
    public static func nearestCatalogMatch(for grid: GridCoordinate) -> WeatherLocation? {
        allLocations.first { $0.grid == grid }
    }

    private static func stripAdministrativeSuffixes(from text: String) -> String {
        text
            .replacingOccurrences(of: "특별시", with: "")
            .replacingOccurrences(of: "광역시", with: "")
            .replacingOccurrences(of: "특별자치시", with: "")
            .replacingOccurrences(of: "특별자치도", with: "")
            .replacingOccurrences(of: "경기도", with: "경기")
            .replacingOccurrences(of: "충청북도", with: "충북")
            .replacingOccurrences(of: "충청남도", with: "충남")
            .replacingOccurrences(of: "전라남도", with: "전남")
            .replacingOccurrences(of: "경상북도", with: "경북")
            .replacingOccurrences(of: "경상남도", with: "경남")
    }
}
