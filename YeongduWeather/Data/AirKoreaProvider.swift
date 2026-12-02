import CoreLocation
import Foundation

enum AirPollutant: String, CaseIterable, Codable, Sendable, Identifiable {
    case pm10 = "PM10"
    case pm25 = "PM25"

    var id: Self { self }
    var title: String { self == .pm10 ? "미세먼지" : "초미세먼지" }
    var symbol: String { self == .pm10 ? "PM10" : "PM2.5" }
    var thresholds: [Int] { self == .pm10 ? [30, 80, 150] : [15, 35, 75] }

    func grade(for concentration: Int) -> AirQualityGrade {
        let index = thresholds.firstIndex { concentration <= $0 } ?? thresholds.count
        return AirQualityGrade.allCases[index]
    }
}

enum AirQualityGrade: Int, CaseIterable, Sendable, Identifiable {
    case good, moderate, poor, veryPoor

    var id: Self { self }
    var title: String {
        switch self {
        case .good: "좋음"
        case .moderate: "보통"
        case .poor: "나쁨"
        case .veryPoor: "매우 나쁨"
        }
    }
}

struct AirQualityReading: Codable, Equatable, Sendable, Identifiable {
    let id: Date
    let pm10: Int?
    let pm25: Int?

    subscript(_ pollutant: AirPollutant) -> Int? { pollutant == .pm10 ? pm10 : pm25 }

    var grade: AirQualityGrade? {
        AirPollutant.allCases.compactMap { pollutant in self[pollutant].map(pollutant.grade(for:)) }
            .max { $0.rawValue < $1.rawValue }
    }
}

struct AirQualityForecast: Codable, Sendable, Identifiable {
    let id: Date
    let issuedAt: Date
    let grades: [String: String]
    let isWeekly: Bool

    func grade(for region: String) -> String? { grades[region] }

    func reportingRegion(for region: String) -> String? {
        if grades[region] != nil { return region }
        guard isWeekly, let broad = AirKoreaRegion.weeklyRegion(for: region), grades[broad] != nil else { return nil }
        return broad
    }
}

struct AirQualityStation: Codable, Sendable {
    var code: String? = nil
    let name: String
    let address: String
    let network: String
    let pollutants: Set<AirPollutant>
    let coordinate: Coordinate2D
}

struct AirQualityStationMatch: Sendable {
    let station: AirQualityStation
    let distanceKm: Double
}

struct AirQualityLocation: Hashable, Sendable {
    let location: WeatherLocation
    var coordinate: Coordinate2D?
    var administrativeName: CurrentLocationAdministrativeName?

    var region: String? {
        let name = administrativeName?.displayName(for: .full) ?? location.displayName
        let area = administrativeName?.displayName(for: .full).split(separator: " ").first.map(String.init)
        return AirKoreaRegion.forecastRegion(code: location.administrativeCode, name: name, observedProvince: area)
    }

    var province: String? {
        AirKoreaRegion.locationProvince(code: location.administrativeCode,
            name: administrativeName?.displayName(for: .full) ?? location.displayName,
            observedProvince: administrativeName?.displayName(for: .full).split(separator: " ").first.map(String.init))
    }

    static func selected(in state: SavedLocationsState) -> Self? {
        switch state.selectedPage {
        case .currentLocation:
            return state.lastKnownCurrentLocation.map {
                Self(location: $0.location, coordinate: $0.coordinate, administrativeName: $0.administrativeName)
            }
        case .saved(let id):
            return state.favorites.first { $0.id == id }.map { Self(location: $0) }
        }
    }
}

enum AirKoreaRegion {
    private static let provinces: [String: String] = [
        "11": "서울", "26": "부산", "27": "대구", "28": "인천", "29": "광주", "30": "대전",
        "31": "울산", "36": "세종", "41": "경기", "42": "강원", "43": "충북", "44": "충남",
        "45": "전북", "46": "전남", "47": "경북", "48": "경남", "50": "제주", "51": "강원", "52": "전북",
    ]
    private static let northGyeonggi = ["가평", "고양", "구리", "김포", "남양주", "양주", "연천", "동두천", "의정부", "파주", "포천"]
    private static let southGyeonggi = ["과천", "광명", "광주", "군포", "부천", "성남", "수원", "시흥", "안산", "여주", "안성", "안양", "양평", "오산", "용인", "의왕", "이천", "평택", "하남", "화성"]
    private static let eastGangwon = ["고성", "속초", "양양", "강릉", "동해", "삼척", "태백"]
    private static let westGangwon = ["양구", "인제", "홍천", "평창", "정선", "철원", "화천", "춘천", "횡성", "원주", "영월"]
    private static let combinedGwangjuDistricts = ["12210", "12240", "12270", "12300", "12330"]

    static func province(for label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let longNames = ["경기도": "경기", "충청북도": "충북", "충청남도": "충남", "전라북도": "전북",
                         "전라남도": "전남", "경상북도": "경북", "경상남도": "경남"]
        if let name = longNames[trimmed] { return name }
        return provinces.values.first { short in
            trimmed == short || ["특별시", "광역시", "특별자치도", "특별자치시", "도"].contains {
                trimmed == short + $0
            }
        }
    }

    static func locationProvince(code: String?, name: String, observedProvince: String?) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace).map(String.init)
        if let observed = observedProvince.flatMap(province(for:)) { return observed }
        if let code {
            let prefix = code.prefix(2)
            if prefix == "12" {
                let district = String(code.prefix(5))
                return district == "12000" ? nil : (combinedGwangjuDistricts.contains(district) ? "광주" : "전남")
            }
            if let region = provinces[String(prefix)] { return region }
        }
        return words.first.flatMap(province(for:))
    }

    static func forecastRegion(code: String?, name: String, observedProvince: String?) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace).map(String.init)
        let provinceName = locationProvince(code: code, name: name, observedProvince: observedProvince)
        func belongs(to names: [String]) -> Bool {
            words.contains { word in names.contains { word == $0 + "시" || word == $0 + "군" } }
        }
        switch provinceName {
        case "경기":
            if belongs(to: northGyeonggi) { return "경기북부" }
            return belongs(to: southGyeonggi) ? "경기남부" : nil
        case "강원":
            if belongs(to: eastGangwon) { return "강원영동" }
            return belongs(to: westGangwon) ? "강원영서" : nil
        default: return provinceName
        }
    }

    static func weeklyRegion(for region: String) -> String? {
        switch region {
        case "서울", "인천", "경기북부", "경기남부": "수도권"
        case "강원영서", "강원영동": "강원"
        case "대전", "세종", "충남", "충북": "충청"
        case "광주", "전북", "전남": "호남"
        case "부산", "대구", "울산", "경북", "경남": "영남"
        case "제주": "제주"
        default: nil
        }
    }

    static func stationProvince(_ address: String) -> String? {
        guard let first = address.split(whereSeparator: \.isWhitespace).first else { return nil }
        if first == "전남광주통합특별시" {
            return address.split(whereSeparator: \.isWhitespace).dropFirst().first?.hasSuffix("구") == true ? "광주" : "전남"
        }
        return province(for: String(first))
    }

    static func rank(_ stations: [AirQualityStation], near point: Coordinate2D, province: String?) -> [AirQualityStationMatch] {
        let origin = CLLocation(latitude: point.latitude, longitude: point.longitude)
        let ambiguousNames = Set(Dictionary(grouping: stations, by: \.name).filter { $0.value.count > 1 }.keys)
        return stations.compactMap { station -> AirQualityStationMatch? in
            guard !ambiguousNames.contains(station.name), !station.pollutants.isEmpty,
                  province == nil || stationProvince(station.address) == province else { return nil }
            let distance = origin.distance(from: CLLocation(latitude: station.coordinate.latitude,
                                                            longitude: station.coordinate.longitude)) / 1_000
            guard distance <= 20 else { return nil }
            return AirQualityStationMatch(station: station, distanceKm: distance)
        }.sorted { lhs, rhs in
            func rank(_ match: AirQualityStationMatch) -> Double {
                match.distanceKm + (match.station.network == "도시대기" ? 0 : 4)
                    + (match.station.pollutants.count == 2 ? 0 : 3)
            }
            let l = rank(lhs), r = rank(rhs)
            return l == r ? lhs.station.name < rhs.station.name : l < r
        }
    }
}

protocol AirKoreaProviding: Sendable {
    func stations() async throws -> [AirQualityStation]
    func observations(station: AirQualityStation) async throws -> [AirQualityReading]
    func forecasts(pollutant: AirPollutant, date: Date, weekly: Bool) async throws -> [AirQualityForecast]
}

struct AirKoreaProvider: AirKoreaProviding {
    private let credentials: any KMACredentialProviding
    private let transport: any KMAUpstreamTransport

    init(credentials: any KMACredentialProviding, transport: any KMAUpstreamTransport = URLSessionKMATransport()) {
        self.credentials = credentials
        self.transport = transport
    }

    func stations() async throws -> [AirQualityStation] {
        var rows: [StationRow] = []
        for pageNo in 1...10 {
            let result: KMAPageResponse<StationRow> = try await page(
                "MsrstnInfoInqireSvc/getMsrstnList",
                parameters: ["numOfRows": "1000", "pageNo": String(pageNo), "ver": "1.1"]
            )
            guard result.pageNo == pageNo, !result.items.isEmpty else {
                throw KMAUpstreamError.decodingFailed("Unexpected station page")
            }
            rows += result.items
            if rows.count >= result.totalCount {
                return rows.compactMap(\.station).reduce(into: [String: AirQualityStation]()) {
                    $0[$1.code ?? $1.name + "|" + $1.address] = $1
                }.values.sorted { $0.name < $1.name }
            }
        }
        throw KMAUpstreamError.decodingFailed("Incomplete station list")
    }

    func observations(station: AirQualityStation) async throws -> [AirQualityReading] {
        let result: KMAPageResponse<ObservationRow> = try await page(
            "ArpltnInforInqireSvc/getMsrstnAcctoRltmMesureDnsty",
            parameters: ["stationName": station.name, "dataTerm": "DAILY", "ver": "1.4", "numOfRows": "100"]
        )
        var byTime: [Date: AirQualityReading] = [:]
        for row in result.items {
            guard let time = Self.timestamp(row.dataTime),
                  row.stationName == nil || row.stationName == station.name,
                  row.stationCode == nil || station.code == nil || row.stationCode?.value == station.code else { continue }
            let previous = byTime[time]
            let a = station.pollutants.contains(.pm10) ? row.concentration(row.pm10Value, flag: row.pm10Flag) : nil
            let b = station.pollutants.contains(.pm25) ? row.concentration(row.pm25Value, flag: row.pm25Flag) : nil
            guard a != nil || b != nil else { continue }
            byTime[time] = AirQualityReading(id: time, pm10: previous?.pm10 ?? a, pm25: previous?.pm25 ?? b)
        }
        return byTime.values.sorted { $0.id < $1.id }
    }

    func forecasts(pollutant: AirPollutant, date: Date, weekly: Bool) async throws -> [AirQualityForecast] {
        let day = KMACalendar.isoDateStringKST(for: date)
        if weekly {
            let result: KMAPageResponse<WeeklyRow> = try await page(
                "ArpltnInforInqireSvc/getMinuDustWeekFrcstDspth", parameters: ["searchDate": day, "numOfRows": "100"]
            )
            return result.items.flatMap(\.forecasts)
        }
        let result: KMAPageResponse<ForecastRow> = try await page(
            "ArpltnInforInqireSvc/getMinuDustFrcstDspth",
            parameters: ["searchDate": day, "informCode": pollutant.rawValue, "numOfRows": "100"]
        )
        return result.items.filter { $0.informCode == pollutant.rawValue }.compactMap(\.forecast)
    }

    func verifyObservations() async throws {
        let _: KMAPageResponse<ObservationRow> = try await page(
            "ArpltnInforInqireSvc/getMsrstnAcctoRltmMesureDnsty",
            parameters: ["stationName": "종로구", "dataTerm": "DAILY", "ver": "1.4", "numOfRows": "1"]
        )
    }

    func verifyStations() async throws {
        let _: KMAPageResponse<StationRow> = try await page(
            "MsrstnInfoInqireSvc/getMsrstnList", parameters: ["numOfRows": "1"]
        )
    }

    private func page<Item: Decodable & Sendable>(
        _ operation: String, parameters: [String: String]
    ) async throws -> KMAPageResponse<Item> {
        try Task.checkCancellation()
        let key = try credentials.serviceKey()
        var url = URLComponents()
        url.scheme = "https"
        url.host = "apis.data.go.kr"
        url.path = "/B552584/" + operation
        var query = ["returnType": "json", "pageNo": "1"]
        query.merge(parameters) { _, new in new }
        url.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        url.percentEncodedQueryItems = (url.percentEncodedQueryItems ?? []) + [
            URLQueryItem(name: "serviceKey", value: KMAKeyPercentEncoder.encodeOnce(key)),
        ]
        guard let target = url.url else { throw KMAUpstreamError.decodingFailed("Invalid AirKorea endpoint") }
        let (data, response) = try await transport.send(URLRequest(url: target, timeoutInterval: 8))
        if response.statusCode == 429 {
            throw KMAUpstreamError.rateLimited(retryAfterSeconds: KMAUpstreamClient.parseRetryAfterSeconds(from: response))
        }
        if !(200..<300).contains(response.statusCode) {
            do {
                let _: KMAPageResponse<Item> = try KMAResponseParser.parsePage(from: data)
            } catch let error as KMAUpstreamError {
                if case .authOrConfigurationFailure = error { throw error }
                if case .rateLimited = error { throw error }
            }
            if [401, 403].contains(response.statusCode) {
                throw KMAUpstreamError.authOrConfigurationFailure(code: "20", message: "AirKorea access denied")
            }
            throw KMAUpstreamError.temporaryUpstreamFailure(code: "HTTP_\(response.statusCode)", message: "AirKorea response")
        }
        return try KMAResponseParser.parsePage(from: data)
    }

    static func timestamp(_ value: String?) -> Date? {
        guard let words = value?.split(separator: " "), let day = words.first,
              let midnight = KMACalendar.parseKST(dateString: day.replacingOccurrences(of: "-", with: ""), timeString: "0000") else {
            return nil
        }
        guard let hour = words.dropFirst().first else { return midnight }
        let time = hour.replacingOccurrences(of: "시", with: ":00").replacingOccurrences(of: ":", with: "")
        if time == "2400" { return KMACalendar.addingDaysKST(1, to: midnight) }
        return KMACalendar.parseKST(dateString: KMACalendar.baseDateString(for: midnight), timeString: time)
    }

    private static func regionalGrades(_ raw: String?) -> [String: String] {
        var grades: [String: String] = [:]
        for entry in (raw ?? "").split(whereSeparator: { ",，;\n".contains($0) }) {
            let pair = entry.split(whereSeparator: { ":：".contains($0) })
            guard pair.count == 2 else { continue }
            let rawRegion = pair[0].filter { !$0.isWhitespace }.replacingOccurrences(of: "강원도", with: "강원")
            let region = ["영동", "영서"].contains(rawRegion) ? "강원" + rawRegion : rawRegion
            let compactGrade = pair[1].filter { !$0.isWhitespace }
            let name = AirQualityGrade.allCases.first { $0.title.filter { !$0.isWhitespace } == compactGrade }?.title
            if let name { grades[region] = name }
            if ["낮음", "높음"].contains(compactGrade) { grades[region] = compactGrade }
        }
        return grades
    }

    private struct StationRow: Decodable {
        let stationName: String?
        let stationCode: FlexibleString?
        let addr: String?
        let mangName: String?
        let item: String?
        let dmX: FlexibleString?
        let dmY: FlexibleString?

        var station: AirQualityStation? {
            guard let name = stationName, !name.isEmpty, let addr,
                  let lat = dmY.flatMap({ Double($0.value) }), let lon = dmX.flatMap({ Double($0.value) }),
                  DomesticLocationCatalog.isLikelyWithinKoreaBounds(latitude: lat, longitude: lon),
                  let coordinate = try? Coordinate2D(latitude: lat, longitude: lon) else { return nil }
            let symbols = Set((item ?? "").uppercased().components(separatedBy: CharacterSet(charactersIn: " ,/;\t")))
            let pollutants = Set(AirPollutant.allCases.filter { symbols.contains($0.symbol) || symbols.contains($0.rawValue) })
            return AirQualityStation(code: stationCode?.value, name: name, address: addr, network: mangName ?? "", pollutants: pollutants, coordinate: coordinate)
        }
    }

    private struct ObservationRow: Decodable {
        let dataTime: String?
        let stationName: String?
        let stationCode: FlexibleString?
        let pm10Value: FlexibleString?
        let pm25Value: FlexibleString?
        let pm10Flag: FlexibleString?
        let pm25Flag: FlexibleString?

        func concentration(_ raw: FlexibleString?, flag: FlexibleString?) -> Int? {
            let state = flag?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard state.isEmpty || state == "-" || state == "정상",
                  let raw, let value = Int(raw.value.trimmingCharacters(in: .whitespacesAndNewlines)),
                  value >= 0 else { return nil }
            return value
        }
    }

    private struct ForecastRow: Decodable {
        let informCode: String?
        let informData: String?
        let dataTime: String?
        let informGrade: String?

        var forecast: AirQualityForecast? {
            guard let id = timestamp(informData), let issued = timestamp(dataTime) else { return nil }
            let grades = regionalGrades(informGrade)
            return grades.isEmpty ? nil : AirQualityForecast(id: id, issuedAt: issued, grades: grades, isWeekly: false)
        }
    }

    private struct WeeklyRow: Decodable {
        let presnatnDT: String?
        let presnatnDt: String?
        let frcstOneDt: String?
        let frcstTwoDt: String?
        let frcstThreeDt: String?
        let frcstFourDt: String?
        let frcstOneCn: String?
        let frcstTwoCn: String?
        let frcstThreeCn: String?
        let frcstFourCn: String?

        var forecasts: [AirQualityForecast] {
            guard let issued = timestamp(presnatnDt ?? presnatnDT) else { return [] }
            return zip([frcstOneDt, frcstTwoDt, frcstThreeDt, frcstFourDt],
                       [frcstOneCn, frcstTwoCn, frcstThreeCn, frcstFourCn]).compactMap { day, value in
                guard let id = timestamp(day) else { return nil }
                let grades = regionalGrades(value)
                return grades.isEmpty ? nil : AirQualityForecast(id: id, issuedAt: issued, grades: grades, isWeekly: true)
            }
        }
    }
}
