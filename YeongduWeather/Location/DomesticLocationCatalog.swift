import Foundation

/// 즐겨찾기 호환용 기존 지역과 기상청 공식 행정구역 검색 자료.
public enum DomesticLocationCatalog {
    private final class ResourceMarker: NSObject {}

    private struct SearchableItem: Sendable {
        let location: WeatherLocation
        let displayKey: String
        let ownName: String
        let ownNames: Set<String>
        let searchPaths: Set<String>
        let depth: Int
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

    private static let legacyByID = Dictionary(uniqueKeysWithValues: allLocations.map { ($0.id, $0) })
    private static let legacyByCode = Dictionary(
        allLocations.compactMap { location in location.administrativeCode.map { ($0, location) } },
        uniquingKeysWith: { first, _ in first }
    )
    private static let exactMidTermByCode = Dictionary(
        MidTermRegionCatalog.entries.compactMap { entry in
            entry.location.administrativeCode.map { ($0, entry.regionCode) }
        },
        uniquingKeysWith: { first, _ in first }
    )

    private static let searchableItems: [SearchableItem] = {
        let url = Bundle(for: ResourceMarker.self).url(forResource: "KMAForecastLocations", withExtension: "tsv")
        let data = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        var addedIDs = Set<LocationID>()
        var items: [SearchableItem] = []
        let districtPattern = /^(.+시)([^ ]+구)$/

        for line in data.split(separator: "\n") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 8,
                  let lat = Double(fields[4]), let lon = Double(fields[5]),
                  let nx = Int(fields[6]), let ny = Int(fields[7]),
                  let officialGrid = GridCoordinate(nx: nx, ny: ny),
                  let calculatedGrid = try? KMAGridConverter.grid(latitude: lat, longitude: lon) else { continue }

            let code = String(fields[0])
            let province = String(fields[1])
            let district = String(fields[2])
            let place = String(fields[3])
            let districts = district.wholeMatch(of: districtPattern).map { [String($0.1), String($0.2)] }
                ?? [district]
            let names = [province] + districts.filter { !$0.isEmpty && $0 != province }
                + (place.isEmpty ? [] : [place])
            let predecessors = predecessorCodes(for: code)
            let legacy = ([code] + predecessors).compactMap { legacyByCode[$0] }.first
            let id = legacy?.id ?? LocationID(rawValue: "kr.admin.\(code)")
            guard addedIDs.insert(id).inserted else { continue }

            // 일부 지점은 대표 위경도에서 환산한 격자와 기상청에 등록된 예보 격자가 다르다.
            let grid = calculatedGrid == officialGrid ? calculatedGrid : officialGrid
            let municipalityCode = String(code.prefix(5)) + "00000"
            let parentCodes = [code, municipalityCode] + predecessors + predecessorCodes(for: municipalityCode)
            let midTerm = legacy?.midTermRegion ?? parentCodes.lazy.compactMap { exactMidTermByCode[$0] }.first
            let location = WeatherLocation(id: id, displayName: names.joined(separator: " "),
                                           administrativeCode: code, grid: grid, midTermRegion: midTerm)
            items.append(makeItem(location: location, names: names, legacyName: legacy?.displayName))
        }

        for location in allLocations where !addedIDs.contains(location.id) {
            items.append(makeItem(location: location, names: location.displayName.split(separator: " ").map(String.init)))
        }
        var byFullName: [String: SearchableItem] = [:]
        for item in items {
            if let previous = byFullName[item.displayKey],
               legacyByID[previous.location.id] != nil || legacyByID[item.location.id] == nil { continue }
            byFullName[item.displayKey] = item
        }
        return Array(byFullName.values)
    }()

    private static let searchableByID = Dictionary(uniqueKeysWithValues: searchableItems.map { ($0.location.id, $0.location) })

    /// 전국 동네예보 행정구역을 조회한다. 빈 검색은 기존 추천 지역을 사용한다.
    public static func search(query: String) -> [WeatherLocation] {
        let tokens = query.precomposedStringWithCanonicalMapping.lowercased().split(whereSeparator: \.isWhitespace)
        let key = tokens.joined()
        guard !key.isEmpty else { return Array(allLocations.prefix(20)) }

        var scores: [(item: SearchableItem, score: Int)] = []
        for item in searchableItems {
            if Task.isCancelled { return [] }
            let score: Int
            if item.displayKey == key { score = 120 }
            else if item.ownName == key { score = 115 }
            else if item.ownNames.contains(key) { score = 110 }
            else if item.searchPaths.contains(key) { score = 100 }
            else if item.ownNames.contains(where: { $0.hasPrefix(key) }) { score = 80 }
            else if item.searchPaths.contains(where: { $0.contains(key) }) { score = 60 }
            else if tokens.count > 1 && item.searchPaths.contains(where: { path in tokens.allSatisfy { path.contains($0) } }) {
                score = 40
            } else { continue }
            scores.append((item, score))
        }

        return scores.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.item.depth != rhs.item.depth { return lhs.item.depth < rhs.item.depth }
            return lhs.item.location.displayName < rhs.item.location.displayName
        }.map(\.item.location)
    }

    public static func location(for id: LocationID) -> WeatherLocation? {
        legacyByID[id] ?? searchableByID[id]
    }

    /// 현재 위치의 기존 대표 격자 매핑은 검색 목록의 확장과 독립적으로 유지한다.
    public static func nearestCatalogMatch(for grid: GridCoordinate) -> WeatherLocation? {
        allLocations.first { $0.grid == grid }
    }

    private static func makeItem(location: WeatherLocation, names: [String], legacyName: String? = nil) -> SearchableItem {
        let variants = names.enumerated().map { index, name in
            nameVariants(name, isProvince: index == 0, code: location.administrativeCode)
        }
        var paths: Set<String> = [""]
        for group in variants {
            // 상위 지역을 생략해도 계층 순서는 유지한다. 예: 안양비산동.
            let newPaths = paths.flatMap { prefix in group.map { prefix + $0 } }
            paths.formUnion(newPaths)
        }
        paths.remove("")
        if let legacyName { paths.insert(compact(legacyName)) }
        return SearchableItem(location: location, displayKey: compact(location.displayName),
                              ownName: compact(names.last ?? location.displayName),
                              ownNames: variants.last ?? [], searchPaths: paths, depth: names.count)
    }

    private static func nameVariants(_ name: String, isProvince: Bool, code: String?) -> Set<String> {
        var variants: Set<String> = [compact(name), compact(withoutSuffix(name))]
        if isProvince {
            variants.formUnion((provinceAliases[name] ?? []).map(compact))
            if name == "전남광주통합특별시", let code {
                let oldNames = ["1221", "1224", "1227", "1230", "1233"].contains(String(code.prefix(4)))
                    ? ["광주광역시", "광주"] : ["전라남도", "전남"]
                variants.formUnion(oldNames)
            }
        }
        if let numberedDong = name.wholeMatch(of: /^(.+?)(?:제)?[0-9]+동$/) {
            variants.insert(String(numberedDong.1) + "동")
        }
        if name == "미추홀구", code?.hasPrefix("28177") == true { variants.insert("남구") }
        variants.remove("")
        return variants
    }

    private static func compact(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.lowercased().filter { !$0.isWhitespace }
    }

    private static func withoutSuffix(_ name: String) -> String {
        let suffixes = ["통합특별시", "특별자치도", "특별자치시", "특별시", "광역시", "도", "시", "군", "구", "읍", "면", "동"]
        guard let suffix = suffixes.first(where: { name.hasSuffix($0) && name.count > $0.count }) else { return name }
        return String(name.dropLast(suffix.count))
    }

    private static let provinceAliases: [String: [String]] = [
        "강원특별자치도": ["강원도", "강원"],
        "전북특별자치도": ["전라북도", "전북"],
        "충청북도": ["충북"], "충청남도": ["충남"],
        "전라남도": ["전남"], "경상북도": ["경북"], "경상남도": ["경남"],
        "제주특별자치도": ["제주도", "제주"]
    ]

    private static func predecessorCodes(for code: String) -> [String] {
        let prefix = String(code.prefix(5))
        let formerGwangju = ["12210": "29110", "12240": "29140", "12270": "29155",
                              "12300": "29170", "12330": "29200"]
        if let previous = formerGwangju[prefix] {
            return [previous + code.dropFirst(5)]
        }
        if code.hasPrefix("12"), code != "1200000000" {
            return ["46" + code.dropFirst(2)]
        }
        return []
    }
}
