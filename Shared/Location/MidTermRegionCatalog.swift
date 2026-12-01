import Foundation

/// 기상청 중기예보 조회용 지역 코드 묶음.
/// - `landRegId`: 중기육상예보(`getMidLandFcst`) 광역 구역 코드
/// - `temperatureRegId`: 중기기온예보(`getMidTa`) 도시별 구역 코드. 해당 지점이 없으면 빈 문자열.
/// - `outlookStationId`: 중기전망조회(`getMidFcst`) 지점 코드
public struct MidTermRegionCode: Codable, Hashable, Sendable {
    public let landRegId: String
    public let landRegionName: String
    public let temperatureRegId: String
    public let temperatureRegionName: String
    public let outlookStationId: String

    public var hasTemperatureForecast: Bool { !temperatureRegId.isEmpty }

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
    public static let referenceDateKST = "2026-11-27"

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

    private static let byGrid: [GridCoordinate: Entry] = {
        var map: [GridCoordinate: Entry] = [:]
        for entry in entries where map[entry.location.grid] == nil {
            map[entry.location.grid] = entry
        }
        return map
    }()

    private static let approvedLandIds: Set<String> = Set(entries.map(\.regionCode.landRegId))
    private static let approvedTemperatureIds: Set<String> = Set(entries.map(\.regionCode.temperatureRegId))
        .union(temperatureByDistrict.values.map(\.id))
        .union(temperatureByMetro.values.map(\.id))
        .union(temperatureByLocality.values.map(\.id))
    private static let approvedOutlookStationIds: Set<String> = Set(entries.map(\.regionCode.outlookStationId)).union(["108"])

    public static func location(for id: LocationID) -> WeatherLocation? {
        byLocationID[id]?.location
    }

    public static func regionCode(for id: LocationID) -> MidTermRegionCode? {
        byLocationID[id]?.regionCode
    }

    // 출처: 공공데이터포털 중기예보 활용가이드 261127의 육상/기온 구역표 및 별첨 지점표(2025.12).
    // 기온 지점은 시군구 코드로 연결하고 공식 지점이 없는 지역은 육상예보만 사용한다.
    private static let temperatureByDistrict: [String: (id: String, name: String)] = [
        "12110": ("21F20801", "목포"),
        "12130": ("11F20401", "여수"),
        "12150": ("11F20405", "순천"),
        "12170": ("11F20503", "나주"),
        "12190": ("11F20402", "광양"),
        "12710": ("11F20504", "담양"),
        "12720": ("11F20602", "곡성"),
        "12730": ("11F20601", "구례"),
        "12740": ("11F20403", "고흥"),
        "12750": ("11F20404", "보성"),
        "12760": ("11F20505", "화순"),
        "12770": ("11F20304", "장흥"),
        "12780": ("11F20303", "강진"),
        "12790": ("11F20302", "해남"),
        "12800": ("21F20802", "영암"),
        "12810": ("21F20804", "무안"),
        "12820": ("21F20101", "함평"),
        "12830": ("21F20102", "영광"),
        "12840": ("11F20502", "장성"),
        "12850": ("11F20301", "완도"),
        "12860": ("21F20201", "진도"),
        "12870": ("21F20803", "신안"),
        "27720": ("11H10707", "군위"),
        "28710": ("11B20101", "강화"),
        "41110": ("11B20601", "수원"),
        "41111": ("11B20601", "수원"),
        "41113": ("11B20601", "수원"),
        "41115": ("11B20601", "수원"),
        "41117": ("11B20601", "수원"),
        "41130": ("11B20605", "성남"),
        "41131": ("11B20605", "성남"),
        "41133": ("11B20605", "성남"),
        "41135": ("11B20605", "성남"),
        "41150": ("11B20301", "의정부"),
        "41170": ("11B20602", "안양"),
        "41171": ("11B20602", "안양"),
        "41173": ("11B20602", "안양"),
        "41190": ("11B20204", "부천"),
        "41192": ("11B20204", "부천"),
        "41194": ("11B20204", "부천"),
        "41196": ("11B20204", "부천"),
        "41210": ("11B10103", "광명"),
        "41220": ("11B20606", "평택"),
        "41250": ("11B20401", "동두천"),
        "41271": ("11B20203", "안산"),
        "41273": ("11B20203", "안산"),
        "41280": ("11B20302", "고양"),
        "41281": ("11B20302", "고양"),
        "41285": ("11B20302", "고양"),
        "41287": ("11B20302", "고양"),
        "41290": ("11B10102", "과천"),
        "41310": ("11B20501", "구리"),
        "41360": ("11B20502", "남양주"),
        "41370": ("11B20603", "오산"),
        "41390": ("11B20202", "시흥"),
        "41410": ("11B20610", "군포"),
        "41430": ("11B20609", "의왕"),
        "41450": ("11B20504", "하남"),
        "41460": ("11B20612", "용인"),
        "41461": ("11B20612", "용인"),
        "41463": ("11B20612", "용인"),
        "41465": ("11B20612", "용인"),
        "41480": ("11B20305", "파주"),
        "41500": ("11B20701", "이천"),
        "41550": ("11B20611", "안성"),
        "41570": ("11B20102", "김포"),
        "41591": ("11B20604", "화성"),
        "41593": ("11B20604", "화성"),
        "41595": ("11B20604", "화성"),
        "41597": ("11B20604", "화성"),
        "41610": ("11B20702", "광주"),
        "41630": ("11B20304", "양주"),
        "41650": ("11B20403", "포천"),
        "41670": ("11B20703", "여주"),
        "41800": ("11B20402", "연천"),
        "41820": ("11B20404", "가평"),
        "41830": ("11B20503", "양평"),
        "43110": ("11C10301", "청주"),
        "43111": ("11C10301", "청주"),
        "43112": ("11C10301", "청주"),
        "43113": ("11C10301", "청주"),
        "43114": ("11C10301", "청주"),
        "43130": ("11C10101", "충주"),
        "43150": ("11C10201", "제천"),
        "43720": ("11C10302", "보은"),
        "43730": ("11C10403", "옥천"),
        "43740": ("11C10402", "영동"),
        "43745": ("11C10304", "증평"),
        "43750": ("11C10102", "진천"),
        "43760": ("11C10303", "괴산"),
        "43770": ("11C10103", "음성"),
        "43800": ("11C10202", "단양"),
        "44130": ("11C20301", "천안"),
        "44131": ("11C20301", "천안"),
        "44133": ("11C20301", "천안"),
        "44150": ("11C20402", "공주"),
        "44180": ("11C20201", "보령"),
        "44200": ("11C20302", "아산"),
        "44210": ("11C20101", "서산"),
        "44230": ("11C20602", "논산"),
        "44250": ("11C20403", "계룡"),
        "44270": ("11C20103", "당진"),
        "44710": ("11C20601", "금산"),
        "44760": ("11C20501", "부여"),
        "44770": ("11C20202", "서천"),
        "44790": ("11C20502", "청양"),
        "44800": ("11C20104", "홍성"),
        "44810": ("11C20303", "예산"),
        "44825": ("11C20102", "태안"),
        "47110": ("11H10201", "포항"),
        "47111": ("11H10201", "포항"),
        "47113": ("11H10201", "포항"),
        "47130": ("11H10202", "경주"),
        "47150": ("11H10601", "김천"),
        "47170": ("11H10501", "안동"),
        "47190": ("11H10602", "구미"),
        "47210": ("11H10401", "영주"),
        "47230": ("11H10702", "영천"),
        "47250": ("11H10302", "상주"),
        "47280": ("11H10301", "문경"),
        "47290": ("11H10703", "경산"),
        "47720": ("11H10707", "군위"), // 대구 편입 전 저장 코드
        "47730": ("11H10502", "의성"),
        "47750": ("11H10503", "청송"),
        "47760": ("11H10403", "영양"),
        "47770": ("11H10102", "영덕"),
        "47820": ("11H10704", "청도"),
        "47830": ("11H10604", "고령"),
        "47840": ("11H10605", "성주"),
        "47850": ("11H10705", "칠곡"),
        "47900": ("11H10303", "예천"),
        "47920": ("11H10402", "봉화"),
        "47930": ("11H10101", "울진"),
        "47940": ("11E00101", "울릉도"),
        "48120": ("11H20301", "창원"),
        "48121": ("11H20301", "창원"),
        "48123": ("11H20301", "창원"),
        "48125": ("11H20301", "창원"),
        "48127": ("11H20301", "창원"),
        "48129": ("11H20301", "창원"),
        "48170": ("11H20701", "진주"),
        "48220": ("11H20401", "통영"),
        "48240": ("11H20402", "사천"),
        "48250": ("11H20304", "김해"),
        "48270": ("11H20601", "밀양"),
        "48310": ("11H20403", "거제"),
        "48330": ("11H20102", "양산"),
        "48720": ("11H20602", "의령"),
        "48730": ("11H20603", "함안"),
        "48740": ("11H20604", "창녕"),
        "48820": ("11H20404", "고성"),
        "48840": ("11H20405", "남해"),
        "48850": ("11H20704", "하동"),
        "48860": ("11H20703", "산청"),
        "48870": ("11H20501", "함양"),
        "48880": ("11H20502", "거창"),
        "48890": ("11H20503", "합천"),
        "50110": ("11G00201", "제주"),
        "50130": ("11G00401", "서귀포"),
        "51110": ("11D10301", "춘천"),
        "51130": ("11D10401", "원주"),
        "51150": ("11D20501", "강릉"),
        "51170": ("11D20601", "동해"),
        "51190": ("11D20301", "태백"),
        "51210": ("11D20401", "속초"),
        "51230": ("11D20602", "삼척"),
        "51720": ("11D10302", "홍천"),
        "51730": ("11D10402", "횡성"),
        "51750": ("11D10501", "영월"),
        "51760": ("11D10503", "평창"),
        "51770": ("11D10502", "정선"),
        "51780": ("11D10101", "철원"),
        "51790": ("11D10102", "화천"),
        "51800": ("11D10202", "양구"),
        "51810": ("11D10201", "인제"),
        "51820": ("11D20402", "고성"),
        "51830": ("11D20403", "양양"),
        "52110": ("11F10201", "전주"),
        "52111": ("11F10201", "전주"),
        "52113": ("11F10201", "전주"),
        "52130": ("21F10501", "군산"),
        "52140": ("11F10202", "익산"),
        "52180": ("11F10203", "정읍"),
        "52190": ("11F10401", "남원"),
        "52210": ("21F10502", "김제"),
        "52710": ("11F10204", "완주"),
        "52720": ("11F10303", "진안"),
        "52730": ("11F10302", "무주"),
        "52740": ("11F10301", "장수"),
        "52750": ("11F10402", "임실"),
        "52770": ("11F10403", "순창"),
        "52790": ("21F10601", "고창"),
        "52800": ("21F10602", "부안"),
    ]

    private static let temperatureByMetro: [String: (id: String, name: String)] = [
        "11": ("11B10101", "서울"),
        "26": ("11H20201", "부산"),
        "27": ("11H10701", "대구"),
        "28": ("11B20201", "인천"),
        "29": ("11F20501", "광주"),
        "30": ("11C20401", "대전"),
        "31": ("11H20101", "울산"),
        "36": ("11C20404", "세종"),
    ]

    private static let temperatureByLocality: [String: (id: String, name: String)] = [
        "2872033000": ("11A00101", "백령도"),
        "4794025027": ("11E00102", "독도"), // 기존 저장 코드
        "4794033000": ("11E00102", "독도"),
        "5011032000": ("11G00800", "추자도"),
        "5176038000": ("11D20201", "대관령"),
        "5013025900": ("11G00101", "성산"),
    ]

    public static func regionCode(forAdministrativeCode code: String) -> MidTermRegionCode? {
        guard code.count == 10, code.allSatisfy(\.isASCII), code.allSatisfy(\.isNumber) else { return nil }
        let province = String(code.prefix(2))
        let district = String(code.prefix(5))
        let land: (String, String, String)
        switch province {
        case "11", "28", "41": land = LandZone.seoulIncheonGyeonggi
        case "51", "42":
            let east = ["150", "170", "190", "210", "230", "820", "830"]
            land = east.contains(String(district.dropFirst(2))) || code == "5176038000"
                ? LandZone.gangwonYeongdong : LandZone.gangwonYeongseo
        case "30", "36", "44": land = LandZone.daejeonSejongChungnam
        case "43": land = LandZone.chungbuk
        case "12", "29", "46": land = LandZone.gwangjuJeonnam
        case "45", "52": land = LandZone.jeonbuk
        case "27", "47": land = LandZone.daeguGyeongbuk
        case "26", "31", "48": land = LandZone.busanUlsanGyeongnam
        case "50": land = LandZone.jeju
        default: return nil
        }

        let modernDistrict: String
        switch province {
        case "42": modernDistrict = "51" + district.dropFirst(2)
        case "45": modernDistrict = "52" + district.dropFirst(2)
        case "46": modernDistrict = "12" + district.dropFirst(2)
        default: modernDistrict = district
        }

        let gwangjuDistricts = ["12210", "12240", "12270", "12300", "12330"]
        let metro = gwangjuDistricts.contains(district) ? "29" : province
        let countyWithoutStation = ["26710", "27710", "28720", "31710"].contains(district)
        let temperature = temperatureByLocality[code] ?? temperatureByDistrict[modernDistrict]
            ?? (countyWithoutStation ? nil : temperatureByMetro[metro])
        return MidTermRegionCode(
            landRegId: land.0, landRegionName: land.1,
            temperatureRegId: temperature?.id ?? "", temperatureRegionName: temperature?.name ?? "",
            outlookStationId: land.2
        )
    }

    /// 정확히 등록된 격자에 대해서만 중기예보 지역 코드를 반환한다.
    /// 미등록 해상·국외 격자는 `nil`을 반환하여 인접 도시로 오표시하지 않는다.
    public static func regionCode(forExactGrid grid: GridCoordinate) -> MidTermRegionCode? {
        byGrid[grid]?.regionCode
    }

    public static func isApproved(regionCode: MidTermRegionCode) -> Bool {
        approvedLandIds.contains(regionCode.landRegId)
            && (!regionCode.hasTemperatureForecast || approvedTemperatureIds.contains(regionCode.temperatureRegId))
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
