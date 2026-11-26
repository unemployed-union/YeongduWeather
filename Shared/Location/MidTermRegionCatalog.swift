import Foundation

/// 기상청 중기예보 조회용 지역 코드 묶음.
/// - `landRegId`: 중기육상예보(`getMidLandFcst`) 광역 구역 코드
/// - `temperatureRegId`: 중기기온예보(`getMidTa`) 도시별 구역 코드
/// - `outlookStationId`: 중기전망조회(`getMidFcst`) 지점 코드
public struct MidTermRegionCode: Codable, Hashable, Sendable {
    public let landRegId: String
    public let landRegionName: String
    public let temperatureRegId: String
    public let temperatureRegionName: String
    public let outlookStationId: String

    public init(
        landRegId: String,
        landRegionName: String,
        temperatureRegId: String,
        temperatureRegionName: String,
        outlookStationId: String
    ) {
        self.landRegId = landRegId
        self.landRegionName = landRegionName
        self.temperatureRegId = temperatureRegId
        self.temperatureRegionName = temperatureRegionName
        self.outlookStationId = outlookStationId
    }
}

/// 기준일이 명시된 국내 대표 행정구역·격자·중기예보 지역 코드 매핑 카탈로그.
/// 비관측 해상·국외 격자를 임의로 인접 도시에 매핑하지 않으며, 등록된 국내 육상/도서 지점만 반환한다.
public enum MidTermRegionCatalog {
    /// 매핑표 기준일 (KST)
    public static let referenceDateKST = "2026-11-26"

    public struct Entry: Sendable, Equatable {
        public let location: WeatherLocation
        public let regionCode: MidTermRegionCode
    }

    // MARK: - 광역 육상예보 구역 상수

    public enum LandZone {
        public static let seoulIncheonGyeonggi = ("11B00000", "서울·인천·경기도", "109")
        public static let gangwonYeongseo = ("11D10000", "강원도영서", "105")
        public static let gangwonYeongdong = ("11D20000", "강원도영동", "105")
        public static let daejeonSejongChungnam = ("11C20000", "대전·세종·충청남도", "133")
        public static let chungbuk = ("11C10000", "충청북도", "131")
        public static let gwangjuJeonnam = ("11F20000", "광주·전라남도", "156")
        public static let jeonbuk = ("11F10000", "전북특별자치도", "146")
        public static let daeguGyeongbuk = ("11H10000", "대구·경상북도", "143")
        public static let busanUlsanGyeongnam = ("11H20000", "부산·울산·경상남도", "159")
        public static let jeju = ("11G00000", "제주특별자치도", "184")
    }

    public static let entries: [Entry] = [
        makeEntry(id: "kr.seoul", name: "서울특별시", adminCode: "1100000000", nx: 60, ny: 127, land: LandZone.seoulIncheonGyeonggi, taId: "11B10101", taName: "서울"),
        makeEntry(id: "kr.seoul.jongno", name: "서울 종로구", adminCode: "1111000000", nx: 60, ny: 127, land: LandZone.seoulIncheonGyeonggi, taId: "11B10101", taName: "서울"),
        makeEntry(id: "kr.incheon", name: "인천광역시", adminCode: "2800000000", nx: 55, ny: 124, land: LandZone.seoulIncheonGyeonggi, taId: "11B20201", taName: "인천"),
        makeEntry(id: "kr.incheon.baengnyeong", name: "인천 옹진군 백령면", adminCode: "2872033000", nx: 21, ny: 135, land: LandZone.seoulIncheonGyeonggi, taId: "11A00101", taName: "백령도"),
        makeEntry(id: "kr.gyeonggi.suwon", name: "경기도 수원시", adminCode: "4111000000", nx: 60, ny: 121, land: LandZone.seoulIncheonGyeonggi, taId: "11B20601", taName: "수원"),
        makeEntry(id: "kr.gyeonggi.paju", name: "경기도 파주시", adminCode: "4148000000", nx: 56, ny: 131, land: LandZone.seoulIncheonGyeonggi, taId: "11B20305", taName: "파주"),
        makeEntry(id: "kr.gangwon.chuncheon", name: "강원특별자치도 춘천시", adminCode: "5111000000", nx: 73, ny: 134, land: LandZone.gangwonYeongseo, taId: "11D10301", taName: "춘천"),
        makeEntry(id: "kr.gangwon.wonju", name: "강원특별자치도 원주시", adminCode: "5113000000", nx: 76, ny: 122, land: LandZone.gangwonYeongseo, taId: "11D10401", taName: "원주"),
        makeEntry(id: "kr.gangwon.gangneung", name: "강원특별자치도 강릉시", adminCode: "5115000000", nx: 92, ny: 131, land: LandZone.gangwonYeongdong, taId: "11D20501", taName: "강릉"),
        makeEntry(id: "kr.gangwon.sokcho", name: "강원특별자치도 속초시", adminCode: "5121000000", nx: 87, ny: 141, land: LandZone.gangwonYeongdong, taId: "11D20401", taName: "속초"),
        makeEntry(id: "kr.daejeon", name: "대전광역시", adminCode: "3000000000", nx: 67, ny: 100, land: LandZone.daejeonSejongChungnam, taId: "11C20401", taName: "대전"),
        makeEntry(id: "kr.sejong", name: "세종특별자치시", adminCode: "3611000000", nx: 66, ny: 103, land: LandZone.daejeonSejongChungnam, taId: "11C20404", taName: "세종"),
        makeEntry(id: "kr.chungnam.seosan", name: "충청남도 서산시", adminCode: "4421000000", nx: 51, ny: 110, land: LandZone.daejeonSejongChungnam, taId: "11C20101", taName: "서산"),
        makeEntry(id: "kr.chungnam.cheonan", name: "충청남도 천안시", adminCode: "4413000000", nx: 63, ny: 110, land: LandZone.daejeonSejongChungnam, taId: "11C20301", taName: "천안"),
        makeEntry(id: "kr.chungbuk.cheongju", name: "충청북도 청주시", adminCode: "4311000000", nx: 69, ny: 107, land: LandZone.chungbuk, taId: "11C10301", taName: "청주"),
        makeEntry(id: "kr.chungbuk.chungju", name: "충청북도 충주시", adminCode: "4313000000", nx: 76, ny: 114, land: LandZone.chungbuk, taId: "11C10101", taName: "충주"),
        makeEntry(id: "kr.jeonbuk.jeonju", name: "전북특별자치도 전주시", adminCode: "5211000000", nx: 63, ny: 89, land: LandZone.jeonbuk, taId: "11F10201", taName: "전주"),
        makeEntry(id: "kr.jeonbuk.gunsan", name: "전북특별자치도 군산시", adminCode: "5213000000", nx: 56, ny: 92, land: LandZone.jeonbuk, taId: "21F10501", taName: "군산"),
        makeEntry(id: "kr.gwangju", name: "광주광역시", adminCode: "2900000000", nx: 58, ny: 74, land: LandZone.gwangjuJeonnam, taId: "11F20501", taName: "광주"),
        makeEntry(id: "kr.jeonnam.mokpo", name: "전라남도 목포시", adminCode: "4611000000", nx: 50, ny: 67, land: LandZone.gwangjuJeonnam, taId: "21F20801", taName: "목포"),
        makeEntry(id: "kr.jeonnam.yeosu", name: "전라남도 여수시", adminCode: "4613000000", nx: 73, ny: 66, land: LandZone.gwangjuJeonnam, taId: "11F20401", taName: "여수"),
        makeEntry(id: "kr.daegu", name: "대구광역시", adminCode: "2700000000", nx: 89, ny: 90, land: LandZone.daeguGyeongbuk, taId: "11H10701", taName: "대구"),
        makeEntry(id: "kr.gyeongbuk.andong", name: "경상북도 안동시", adminCode: "4717000000", nx: 91, ny: 106, land: LandZone.daeguGyeongbuk, taId: "11H10501", taName: "안동"),
        makeEntry(id: "kr.gyeongbuk.pohang", name: "경상북도 포항시", adminCode: "4711000000", nx: 102, ny: 94, land: LandZone.daeguGyeongbuk, taId: "11H10201", taName: "포항"),
        makeEntry(id: "kr.gyeongbuk.ulleung", name: "경상북도 울릉군", adminCode: "4794000000", nx: 127, ny: 127, land: LandZone.daeguGyeongbuk, taId: "11E00101", taName: "울릉도"),
        makeEntry(id: "kr.gyeongbuk.dokdo", name: "경상북도 울릉군 독도", adminCode: "4794025027", nx: 144, ny: 123, land: LandZone.daeguGyeongbuk, taId: "11E00102", taName: "독도"),
        makeEntry(id: "kr.busan", name: "부산광역시", adminCode: "2600000000", nx: 98, ny: 76, land: LandZone.busanUlsanGyeongnam, taId: "11H20201", taName: "부산"),
        makeEntry(id: "kr.ulsan", name: "울산광역시", adminCode: "3100000000", nx: 102, ny: 84, land: LandZone.busanUlsanGyeongnam, taId: "11H20101", taName: "울산"),
        makeEntry(id: "kr.gyeongnam.changwon", name: "경상남도 창원시", adminCode: "4812000000", nx: 90, ny: 77, land: LandZone.busanUlsanGyeongnam, taId: "11H20301", taName: "창원"),
        makeEntry(id: "kr.gyeongnam.jinju", name: "경상남도 진주시", adminCode: "4817000000", nx: 81, ny: 75, land: LandZone.busanUlsanGyeongnam, taId: "11H20701", taName: "진주"),
        makeEntry(id: "kr.jeju", name: "제주특별자치도 제주시", adminCode: "5011000000", nx: 53, ny: 38, land: LandZone.jeju, taId: "11G00201", taName: "제주"),
        makeEntry(id: "kr.jeju.seogwipo", name: "제주특별자치도 서귀포시", adminCode: "5013000000", nx: 52, ny: 33, land: LandZone.jeju, taId: "11G00401", taName: "서귀포"),
    ]

    private static let byLocationID: [LocationID: Entry] = {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.location.id, $0) })
    }()

    private static let byAdminCode: [String: Entry] = {
        var map: [String: Entry] = [:]
        for entry in entries {
            if let code = entry.location.administrativeCode {
                map[code] = entry
            }
        }
        return map
    }()

    private static let byGrid: [GridCoordinate: Entry] = {
        var map: [GridCoordinate: Entry] = [:]
        for entry in entries where map[entry.location.grid] == nil {
            map[entry.location.grid] = entry
        }
        return map
    }()

    private static let approvedLandIds: Set<String> = Set(entries.map(\.regionCode.landRegId))
    private static let approvedTemperatureIds: Set<String> = Set(entries.map(\.regionCode.temperatureRegId))
    private static let approvedOutlookStationIds: Set<String> = Set(entries.map(\.regionCode.outlookStationId)).union(["108"])

    public static func location(for id: LocationID) -> WeatherLocation? {
        byLocationID[id]?.location
    }

    public static func regionCode(for id: LocationID) -> MidTermRegionCode? {
        byLocationID[id]?.regionCode
    }

    public static func regionCode(forAdministrativeCode code: String) -> MidTermRegionCode? {
        if let exact = byAdminCode[code] {
            return exact.regionCode
        }
        // 시·도 상위 2자리 행정코드 매핑 (광역 기본 대표 코드)
        guard code.count >= 2 else { return nil }
        let prefix2 = String(code.prefix(2))
        switch prefix2 {
        case "11": return byLocationID["kr.seoul"]?.regionCode
        case "26": return byLocationID["kr.busan"]?.regionCode
        case "27": return byLocationID["kr.daegu"]?.regionCode
        case "28": return byLocationID["kr.incheon"]?.regionCode
        case "29": return byLocationID["kr.gwangju"]?.regionCode
        case "30": return byLocationID["kr.daejeon"]?.regionCode
        case "31": return byLocationID["kr.ulsan"]?.regionCode
        case "36": return byLocationID["kr.sejong"]?.regionCode
        case "41": return byLocationID["kr.gyeonggi.suwon"]?.regionCode
        case "43": return byLocationID["kr.chungbuk.cheongju"]?.regionCode
        case "44": return byLocationID["kr.chungnam.cheonan"]?.regionCode
        case "46": return byLocationID["kr.jeonnam.mokpo"]?.regionCode
        case "47": return byLocationID["kr.gyeongbuk.andong"]?.regionCode
        case "48": return byLocationID["kr.gyeongnam.changwon"]?.regionCode
        case "50": return byLocationID["kr.jeju"]?.regionCode
        case "51": return byLocationID["kr.gangwon.chuncheon"]?.regionCode
        case "52": return byLocationID["kr.jeonbuk.jeonju"]?.regionCode
        default: return nil
        }
    }

    /// 정확히 등록된 격자에 대해서만 중기예보 지역 코드를 반환한다.
    /// 미등록 해상·국외 격자는 `nil`을 반환하여 인접 도시로 오표시하지 않는다.
    public static func regionCode(forExactGrid grid: GridCoordinate) -> MidTermRegionCode? {
        byGrid[grid]?.regionCode
    }

    public static func isApproved(regionCode: MidTermRegionCode) -> Bool {
        approvedLandIds.contains(regionCode.landRegId)
            && approvedTemperatureIds.contains(regionCode.temperatureRegId)
            && approvedOutlookStationIds.contains(regionCode.outlookStationId)
    }

    private static func makeEntry(
        id: String,
        name: String,
        adminCode: String,
        nx: Int,
        ny: Int,
        land: (String, String, String),
        taId: String,
        taName: String
    ) -> Entry {
        guard let grid = GridCoordinate(nx: nx, ny: ny) else {
            preconditionFailure("Invalid catalog grid (\(nx), \(ny)) for \(id)")
        }
        let regionCode = MidTermRegionCode(
            landRegId: land.0,
            landRegionName: land.1,
            temperatureRegId: taId,
            temperatureRegionName: taName,
            outlookStationId: land.2
        )
        let location = WeatherLocation(
            id: LocationID(rawValue: id),
            displayName: name,
            administrativeCode: adminCode,
            grid: grid,
            midTermRegion: regionCode
        )
        return Entry(location: location, regionCode: regionCode)
    }
}
