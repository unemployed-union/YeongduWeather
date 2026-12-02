import Foundation

/// 즐겨찾기 호환용 기존 지역과 기상청 공식 행정구역 검색 자료.
public enum DomesticLocationCatalog {
    private final class ResourceMarker: NSObject {}

    private struct SearchableItem: Sendable {
        let location: WeatherLocation
        let displayKey: String
        let shortName: String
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

        let additional: [(id: String, name: String, admin: String, nx: Int, ny: Int)] = [
            // 서울 주요 구
            ("kr.seoul.gangnam", "서울 강남구", "1168000000", 61, 126),
            ("kr.seoul.seocho", "서울 서초구", "1165000000", 61, 125),
            ("kr.seoul.songpa", "서울 송파구", "1171000000", 62, 126),
            ("kr.seoul.mapo", "서울 마포구", "1144000000", 59, 127),
            ("kr.seoul.yeongdeungpo", "서울 영등포구", "1156000000", 58, 126),
            ("kr.seoul.yongsan", "서울 용산구", "1117000000", 60, 126),
            ("kr.seoul.seongdong", "서울 성동구", "1120000000", 61, 127),
            ("kr.seoul.nowon", "서울 노원구", "1135000000", 61, 129),
            ("kr.seoul.gangseo", "서울 강서구", "1150000000", 58, 126),
            ("kr.seoul.gwanak", "서울 관악구", "1162000000", 59, 125),

            // 부산·대구·인천·광주·대전·울산 주요 구·군
            ("kr.busan.haeundae", "부산 해운대구", "2635000000", 99, 75),
            ("kr.busan.busanjin", "부산 부산진구", "2623000000", 97, 75),
            ("kr.busan.suyeong", "부산 수영구", "2650000000", 99, 75),
            ("kr.daegu.suseong", "대구 수성구", "2726000000", 89, 90),
            ("kr.daegu.jung", "대구 중구", "2711000000", 89, 90),
            ("kr.incheon.yeonsu", "인천 연수구", "2818500000", 55, 123),
            ("kr.incheon.bupyeong", "인천 부평구", "2823700000", 55, 125),
            ("kr.incheon.ganghwa", "인천 강화군", "2871000000", 51, 130),
            ("kr.gwangju.seo", "광주 서구", "2914000000", 59, 74),
            ("kr.daejeon.yuseong", "대전 유성구", "3020000000", 67, 101),
            ("kr.ulsan.nam", "울산 남구", "3114000000", 102, 84),

            // 경기 주요 시
            ("kr.gyeonggi.seongnam", "경기도 성남시", "4113000000", 62, 123),
            ("kr.gyeonggi.bundang", "경기도 성남시 분당구", "4113500000", 62, 123),
            ("kr.gyeonggi.goyang", "경기도 고양시", "4128000000", 57, 128),
            ("kr.gyeonggi.yongin", "경기도 용인시", "4146000000", 64, 119),
            ("kr.gyeonggi.hwaseong", "경기도 화성시", "4159000000", 57, 119),
            ("kr.gyeonggi.bucheon", "경기도 부천시", "4119000000", 56, 125),
            ("kr.gyeonggi.anyang", "경기도 안양시", "4117000000", 59, 123),
            ("kr.gyeonggi.ansan", "경기도 안산시", "4127000000", 58, 121),
            ("kr.gyeonggi.pyeongtaek", "경기도 평택시", "4122000000", 62, 114),
            ("kr.gyeonggi.uijeongbu", "경기도 의정부시", "4115000000", 61, 130),
            ("kr.gyeonggi.gimpo", "경기도 김포시", "4157000000", 55, 128),

            // 강원·충청·전라·경상·제주 주요 시·군
            ("kr.gangwon.donghae", "강원특별자치도 동해시", "5117000000", 97, 127),
            ("kr.gangwon.pyeongchang", "강원특별자치도 평창군", "5176000000", 84, 123),
            ("kr.chungbuk.jecheon", "충청북도 제천시", "4315000000", 81, 118),
            ("kr.chungnam.asan", "충청남도 아산시", "4420000000", 60, 110),
            ("kr.chungnam.gongju", "충청남도 공주시", "4415000000", 63, 102),
            ("kr.chungnam.boryeong", "충청남도 보령시", "4418000000", 54, 100),
            ("kr.jeonbuk.iksan", "전북특별자치도 익산시", "5214000000", 60, 91),
            ("kr.jeonnam.suncheon", "전라남도 순천시", "4615000000", 70, 70),
            ("kr.jeonnam.naju", "전라남도 나주시", "4617000000", 56, 71),
            ("kr.gyeongbuk.gyeongju", "경상북도 경주시", "4713000000", 100, 91),
            ("kr.gyeongbuk.gumi", "경상북도 구미시", "4719000000", 84, 96),
            ("kr.gyeongnam.gimhae", "경상남도 김해시", "4825000000", 95, 77),
            ("kr.gyeongnam.geoje", "경상남도 거제시", "4831000000", 90, 69),
            ("kr.gyeongnam.tongyeong", "경상남도 통영시", "4822000000", 87, 68),
            ("kr.jeju.seongsan", "제주 서귀포시 성산읍", "5013025900", 60, 37),
            ("kr.jeju.hallim", "제주 제주시 한림읍", "5011025000", 48, 36),
        ]

        for entry in additional {
            let id = LocationID(rawValue: entry.id)
            guard !existingIDs.contains(id),
                  let grid = GridCoordinate(nx: entry.nx, ny: entry.ny) else {
                continue
            }
            let mid = MidTermRegionCatalog.regionCode(forAdministrativeCode: entry.admin)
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

    private struct CatalogRecord: Sendable {
        let location: WeatherLocation
        let names: [String]
        let shortName: String
        let legacyName: String?
        var coordinate: Coordinate2D? = nil
    }

    private struct ShortNameEntry: Sendable {
        let fullDisplayName: String
        let shortName: String
    }

    private static let legacyByID = Dictionary(uniqueKeysWithValues: allLocations.map { ($0.id, $0) })
    private static let legacyByCode = Dictionary(
        allLocations.compactMap { location in location.administrativeCode.map { ($0, location) } },
        uniquingKeysWith: { first, _ in first }
    )

    /// 메인 화면 지역명 축약(`shortDisplayName`) 전용 초경량 테이블.
    /// 위경도·격자·중기구역·검색 인덱스 생성을 완전히 건너뛰고 TSV의 앞 4개 행정명 컬럼만 읽어 메인 스레드 콜드 지연을 제거한다.
    private static let shortNameByID: [LocationID: ShortNameEntry] = {
        var result: [LocationID: ShortNameEntry] = [:]
        result.reserveCapacity(4000)

        if let url = Bundle(for: ResourceMarker.self).url(forResource: "KMAForecastLocations", withExtension: "tsv"),
           let data = try? String(contentsOf: url, encoding: .utf8) {
            for line in data.split(separator: "\n") {
                var iter = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).makeIterator()
                guard let codeSub = iter.next(),
                      let provinceSub = iter.next(),
                      let districtSub = iter.next(),
                      let placeSub = iter.next(),
                      iter.next() != nil else { continue }

                let code = String(codeSub)
                let legacy = legacyMatch(for: code)
                let id = legacy?.id ?? LocationID(rawValue: "kr.admin.\(code)")
                guard result[id] == nil else { continue }

                let province = String(provinceSub)
                let district = String(districtSub)
                let place = String(placeSub)
                let districts = splitDistrict(district)
                var names: [String] = []
                names.reserveCapacity(4)
                names.append(province)
                for part in districts where !part.isEmpty && part != province {
                    names.append(part)
                }
                if !place.isEmpty {
                    names.append(place)
                }
                let fullDisplayName = names.joined(separator: " ")
                let shortName = computeShortName(names: names, fallback: fullDisplayName)
                result[id] = ShortNameEntry(fullDisplayName: fullDisplayName, shortName: shortName)
            }
        }

        for location in allLocations where result[location.id] == nil {
            let names = location.displayName.split(separator: " ").map(String.init)
            result[location.id] = ShortNameEntry(
                fullDisplayName: location.displayName,
                shortName: computeShortName(names: names, fallback: location.displayName)
            )
        }
        return result
    }()

    private static func legacyMatch(for code: String) -> WeatherLocation? {
        if let direct = legacyByCode[code] {
            return direct
        }
        for predecessor in predecessorCodes(for: code) {
            if let match = legacyByCode[predecessor] {
                return match
            }
        }
        return nil
    }

    /// `shortDisplayName` 및 `location(for:)` 조회를 위해 검색 인덱스(`searchPaths`, 정규식, Unicode 정규화) 없이
    /// 경량으로 구성되는 행정구역 레코드 테이블.
    private static let catalogRecords: [CatalogRecord] = {
        let url = Bundle(for: ResourceMarker.self).url(forResource: "KMAForecastLocations", withExtension: "tsv")
        let data = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        var addedIDs = Set<LocationID>()
        var records: [CatalogRecord] = []
        records.reserveCapacity(4000)

        for line in data.split(separator: "\n") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 8,
                  let lat = Double(fields[4]), let lon = Double(fields[5]),
                  lat.isFinite, lon.isFinite,
                  let nx = Int(fields[6]), let ny = Int(fields[7]),
                  let officialGrid = GridCoordinate(nx: nx, ny: ny) else { continue }

            let code = String(fields[0])
            let province = String(fields[1])
            let district = String(fields[2])
            let place = String(fields[3])
            let districts = splitDistrict(district)
            let names = [province] + districts.filter { !$0.isEmpty && $0 != province }
                + (place.isEmpty ? [] : [place])
            let predecessors = predecessorCodes(for: code)
            let legacy = ([code] + predecessors).compactMap { legacyByCode[$0] }.first
            let id = legacy?.id ?? LocationID(rawValue: "kr.admin.\(code)")
            guard addedIDs.insert(id).inserted else { continue }

            let midTerm = MidTermRegionCatalog.regionCode(forAdministrativeCode: code)
            let location = WeatherLocation(id: id, displayName: names.joined(separator: " "),
                                           administrativeCode: code, grid: officialGrid, midTermRegion: midTerm)
            records.append(CatalogRecord(
                location: location,
                names: names,
                shortName: computeShortName(names: names, fallback: location.displayName),
                legacyName: legacy?.displayName,
                coordinate: try? Coordinate2D(latitude: lat, longitude: lon)
            ))
        }

        for location in allLocations where !addedIDs.contains(location.id) {
            let names = location.displayName.split(separator: " ").map(String.init)
            records.append(CatalogRecord(
                location: location,
                names: names,
                shortName: computeShortName(names: names, fallback: location.displayName),
                legacyName: nil
            ))
        }

        var byFullName: [String: CatalogRecord] = [:]
        byFullName.reserveCapacity(records.count)
        for record in records {
            let displayKey = fastWhitespaceStrippedKey(record.location.displayName)
            if let previous = byFullName[displayKey],
               legacyByID[previous.location.id] != nil || legacyByID[record.location.id] == nil { continue }
            byFullName[displayKey] = record
        }
        return Array(byFullName.values)
    }()

    private static let catalogRecordsByID: [LocationID: CatalogRecord] = Dictionary(
        uniqueKeysWithValues: catalogRecords.map { ($0.location.id, $0) }
    )

    private static let searchableItems: [SearchableItem] = {
        catalogRecords.map { record in
            makeItem(location: record.location, names: record.names, shortName: record.shortName, legacyName: record.legacyName)
        }
    }()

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
        legacyByID[id] ?? catalogRecordsByID[id]?.location
    }

    static func representativeCoordinate(for id: LocationID) -> Coordinate2D? {
        catalogRecordsByID[id]?.coordinate
    }

    /// 저장하는 이름과 검색 결과의 상위 행정구역은 그대로 유지한다.
    public static func shortDisplayName(for location: WeatherLocation) -> String {
        guard let entry = shortNameByID[location.id],
              location.displayName == entry.fullDisplayName
                  || location.displayName == legacyByID[location.id]?.displayName else {
            return location.displayName
        }
        return entry.shortName
    }

    /// 현재 위치의 기존 대표 격자 매핑은 검색 목록의 확장과 독립적으로 유지한다.
    public static func nearestCatalogMatch(for grid: GridCoordinate) -> WeatherLocation? {
        allLocations.first { $0.grid == grid }
    }

    private static func computeShortName(names: [String], fallback: String) -> String {
        let leaf = names.last ?? fallback
        let isMetropolitanName = names.count == 1
            && ["특별시", "광역시", "특별자치시"].contains(where: { leaf.hasSuffix($0) })
        return isMetropolitanName ? withoutSuffix(leaf) : leaf
    }

    private static func splitDistrict(_ district: String) -> [String] {
        guard district.hasSuffix("구"),
              let siIndex = district.lastIndex(of: "시"),
              siIndex > district.startIndex else {
            return [district]
        }
        let afterSi = district.index(after: siIndex)
        guard afterSi < district.endIndex, !district[afterSi...].contains(" ") else {
            return [district]
        }
        return [String(district[..<afterSi]), String(district[afterSi...])]
    }

    private static func fastWhitespaceStrippedKey(_ value: String) -> String {
        if !value.contains(" ") { return value }
        return value.filter { !$0.isWhitespace }
    }

    private static func makeItem(
        location: WeatherLocation,
        names: [String],
        shortName: String,
        legacyName: String? = nil
    ) -> SearchableItem {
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
        let leaf = names.last ?? location.displayName
        return SearchableItem(location: location, displayKey: compact(location.displayName),
                              shortName: shortName,
                              ownName: compact(leaf),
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
        if let baseDong = numberedDongBase(name) {
            variants.insert(baseDong)
        }
        if name == "미추홀구", code?.hasPrefix("28177") == true { variants.insert("남구") }
        variants.remove("")
        return variants
    }

    private static func numberedDongBase(_ name: String) -> String? {
        guard name.hasSuffix("동") else { return nil }
        var idx = name.index(before: name.endIndex)
        var digitCount = 0
        while idx > name.startIndex {
            let prev = name.index(before: idx)
            let ch = name[prev]
            if ch.isASCII && ch.isNumber {
                digitCount += 1
                idx = prev
            } else {
                break
            }
        }
        guard digitCount > 0, idx > name.startIndex else { return nil }
        let beforeDigits = name.index(before: idx)
        if name[beforeDigits] == "제", beforeDigits > name.startIndex {
            idx = beforeDigits
        }
        return String(name[..<idx]) + "동"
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
