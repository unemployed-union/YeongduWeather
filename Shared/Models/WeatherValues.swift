import Foundation

/// 기상청 공식 데이터 상품 구분
public enum WeatherProduct: String, Codable, CaseIterable, Hashable, Sendable {
    /// 초단기실황 (`getUltraSrtNcst`)
    case ultraShortNowcast
    /// 초단기예보 (`getUltraSrtFcst`)
    case ultraShortForecast
    /// 단기예보 (`getVilageFcst`)
    case shortTermForecast
    /// 중기육상예보 (`getMidLandFcst`)
    case midTermLandForecast
    /// 중기기온예보 (`getMidTa`)
    case midTermTemperatureForecast
    /// 중기전망조회 (`getMidFcst`)
    case midTermOutlook
}

/// 개별 날씨 섹션 또는 값의 출처 및 시각 메타데이터
public struct DataProvenance: Codable, Hashable, Sendable {
    public let product: WeatherProduct
    public let issuedAt: Date
    public let observedAt: Date?
    public let validAt: Date?
    public let fetchedAt: Date
    public let isMockData: Bool

    public init(
        product: WeatherProduct,
        issuedAt: Date,
        observedAt: Date? = nil,
        validAt: Date? = nil,
        fetchedAt: Date,
        isMockData: Bool = false
    ) {
        self.product = product
        self.issuedAt = issuedAt
        self.observedAt = observedAt
        self.validAt = validAt
        self.fetchedAt = fetchedAt
        self.isMockData = isMockData
    }
}

/// 하늘 상태 (`SKY` 코드 및 중기 텍스트 대응)
public enum SkyCondition: Codable, Hashable, Sendable {
    case clear
    case partlyCloudy
    case overcast
    case unknown(rawCode: String)
}

/// 강수 형태 (`PTY` 코드 및 중기 텍스트 대응)
public enum PrecipitationType: Codable, Hashable, Sendable {
    /// 강수 없음 (`0`)
    case none
    /// 비 (`1`)
    case rain
    /// 비/눈 (`2`)
    case rainSnow
    /// 눈 (`3`)
    case snow
    /// 소나기 (`4` — 단기예보·중기예보)
    case shower
    /// 빗방울 (`5` — 초단기실황·초단기예보)
    case drizzle
    /// 빗방울눈날림 (`6` — 초단기실황·초단기예보)
    case drizzleSnow
    /// 눈날림 (`7` — 초단기실황·초단기예보)
    case snowFlurry
    /// 미지 코드 보존
    case unknown(rawCode: String)

    public var hasActivePrecipitation: Bool {
        switch self {
        case .none, .unknown:
            return false
        case .rain, .rainSnow, .snow, .shower, .drizzle, .drizzleSnow, .snowFlurry:
            return true
        }
    }
}

/// 낙뢰 정보 (`LGT` — 초단기예보 에너지 밀도 kA/km² 또는 코드)
public enum LightningStatus: Codable, Hashable, Sendable {
    case none
    case strikes(kiloamperesPerSquareKm: Double)
    case unknown(rawValue: String)

    public var isPresent: Bool {
        if case .strikes(let value) = self {
            return value > 0
        }
        return false
    }
}

/// 화면에서 대표 상태 선택에 사용할 수 있는 요약 라벨.
/// 결측을 맑음으로 대체하지 않는다.
public enum WeatherRepresentativeSummary: String, Codable, Hashable, Sendable {
    case thunderstorm
    case snow
    case rainSnow
    case shower
    case rain
    case drizzle
    case snowFlurry
    case overcast
    case partlyCloudy
    case clear
    case unknown
}

/// 하늘·강수·낙뢰를 독립적으로 유지하는 날씨 상태 모델.
/// 실황에서 하늘 상태를 최신 유효 예보로 보완한 경우 `skyProvenance`로 예보 출처를 분리 보존한다.
public struct WeatherCondition: Codable, Hashable, Sendable {
    public let sky: SkyCondition?
    public let precipitation: PrecipitationType?
    public let lightning: LightningStatus?
    public let skyProvenance: DataProvenance?

    public init(
        sky: SkyCondition? = nil,
        precipitation: PrecipitationType? = nil,
        lightning: LightningStatus? = nil,
        skyProvenance: DataProvenance? = nil
    ) {
        self.sky = sky
        self.precipitation = precipitation
        self.lightning = lightning
        self.skyProvenance = skyProvenance
    }

    public var representativeSummary: WeatherRepresentativeSummary {
        if lightning?.isPresent == true {
            return .thunderstorm
        }
        if let precipitation {
            switch precipitation {
            case .rain: return .rain
            case .rainSnow, .drizzleSnow: return .rainSnow
            case .snow: return .snow
            case .shower: return .shower
            case .drizzle: return .drizzle
            case .snowFlurry: return .snowFlurry
            case .none, .unknown: break
            }
        }
        if let sky {
            switch sky {
            case .clear: return .clear
            case .partlyCloudy: return .partlyCloudy
            case .overcast: return .overcast
            case .unknown: return .unknown
            }
        }
        return .unknown
    }
}

/// 1시간 강수량 (`RN1`, `PCP`). 명시적 무강수, 수치, 구간/미만/이상 범주, 결측을 엄격히 구분한다.
public enum PrecipitationAmount: Codable, Hashable, Sendable {
    case none
    case millimeters(Double)
    case underMillimeters(Double)
    case rangeMillimeters(min: Double, max: Double)
    case atLeastMillimeters(Double)
    case qualitative(String)
    case unavailable

    public var isAvailable: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

/// 1시간 신적설 (`SNO`). 명시적 적설없음, 수치, 구간/미만/이상 범주, 결측을 엄격히 구분한다.
public enum SnowfallAmount: Codable, Hashable, Sendable {
    case none
    case centimeters(Double)
    case underCentimeters(Double)
    case rangeCentimeters(min: Double, max: Double)
    case atLeastCentimeters(Double)
    case qualitative(String)
    case unavailable

    public var isAvailable: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

/// 풍속 (`WSD`, 기본 단위 m/s). 연장 단기 구간의 정성/구간 코드도 원형대로 보존한다.
public enum WindSpeedValue: Codable, Hashable, Sendable {
    case metersPerSecond(Double)
    case rangeMetersPerSecond(min: Double, max: Double)
    case atLeastMetersPerSecond(Double)
    case qualitative(String)
    case unavailable

    public var exactMetersPerSecond: Double? {
        if case .metersPerSecond(let value) = self {
            return value
        }
        return nil
    }
}

/// 16방위 풍향
public enum CardinalDirection: String, Codable, CaseIterable, Hashable, Sendable {
    case N, NNE, NE, ENE, E, ESE, SE, SSE, S, SSW, SW, WSW, W, WNW, NW, NNW

    public init?(degrees: Double) {
        guard degrees.isFinite, (0.0...360.0).contains(degrees) else {
            return nil
        }
        let index = Int(((degrees + 11.25) / 22.5).rounded(.down)) % 16
        self = Self.allCases[index]
    }

    public var koreanLabel: String {
        switch self {
        case .N: return "북"
        case .NNE: return "북북동"
        case .NE: return "북동"
        case .ENE: return "동북동"
        case .E: return "동"
        case .ESE: return "동남동"
        case .SE: return "남동"
        case .SSE: return "남남동"
        case .S: return "남"
        case .SSW: return "남남서"
        case .SW: return "남서"
        case .WSW: return "서남서"
        case .W: return "서"
        case .WNW: return "서북서"
        case .NW: return "북서"
        case .NNW: return "북북서"
        }
    }
}

/// 바람 벡터 (`VEC`, `WSD`, `UUU`, `VVV`)
public struct WindVector: Codable, Hashable, Sendable {
    public let directionDegrees: Double?
    public let speed: WindSpeedValue
    /// 동서바람성분 (`UUU`, +동 / -서, m/s)
    public let eastWestComponent: Double?
    /// 남북바람성분 (`VVV`, +북 / -남, m/s)
    public let northSouthComponent: Double?

    public init(
        directionDegrees: Double? = nil,
        speed: WindSpeedValue = .unavailable,
        eastWestComponent: Double? = nil,
        northSouthComponent: Double? = nil
    ) {
        self.directionDegrees = directionDegrees
        self.speed = speed
        self.eastWestComponent = eastWestComponent
        self.northSouthComponent = northSouthComponent
    }

    public var cardinalDirection: CardinalDirection? {
        guard let directionDegrees else { return nil }
        return CardinalDirection(degrees: directionDegrees)
    }
}

/// 기상청 체감온도 산출식 구분
public enum ApparentTemperatureFormula: String, Codable, Hashable, Sendable {
    /// 기상청 여름철(5~9월) 체감온도 (Stull 2011 습구온도 추정식 기반, 2022년 개정)
    case kmaSummerWetBulbStull
    /// 기상청 겨울철(10~4월) 체감온도 (JAG/TI 풍속냉각지수, 기온 10°C 이하 및 풍속 1.3m/s 이상)
    case kmaWinterWindChillJAGTI
}

/// 체감온도 값. 공식 API 직접 제공값, 기상청 산출식 계산값, 실제 기온 대체 추정값, 입력 부족, 기온 결측을 명시적으로 구분한다.
public enum ApparentTemperatureValue: Hashable, Sendable {
    /// 공식 API 응답 필드로 직접 제공된 체감온도
    case officialProvided(celsius: Double)
    /// 기상청 공식 산출식으로 계산한 추정값
    case calculated(celsius: Double, formula: ApparentTemperatureFormula)
    /// 공식 산출식 적용 범위 밖이지만 실제 기온과 필수 입력 데이터가 정상 존재하여 실제 기온을 사용한 대체 추정값
    case airTemperatureFallback(celsius: Double)
    /// 실제 기온은 존재하나 계산에 필요한 습도·정량 풍속 데이터가 부족한 상태
    case insufficientInput
    /// 실제 기온 데이터 자체가 없는 상태
    case unavailable

    public var celsiusValue: Double? {
        switch self {
        case .officialProvided(let value),
             .calculated(let value, _),
             .airTemperatureFallback(let value):
            return value
        case .insufficientInput, .unavailable:
            return nil
        }
    }

    public var isOfficialProvided: Bool {
        if case .officialProvided = self { return true }
        return false
    }

    public var isCalculatedEstimate: Bool {
        if case .calculated = self { return true }
        return false
    }

    public var isAirTemperatureFallback: Bool {
        if case .airTemperatureFallback = self { return true }
        return false
    }
}

extension ApparentTemperatureValue: Codable {
    private enum CodingKeys: String, CodingKey {
        case officialProvided
        case calculated
        case airTemperatureFallback
        case insufficientInput
        case unavailable
        case outsideFormulaDomain
    }

    private struct CelsiusPayload: Codable {
        let celsius: Double
    }

    private struct CalculatedPayload: Codable {
        let celsius: Double
        let formula: ApparentTemperatureFormula
    }

    private struct EmptyPayload: Codable {}

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.officialProvided) {
            let payload = try container.decode(CelsiusPayload.self, forKey: .officialProvided)
            self = .officialProvided(celsius: payload.celsius)
        } else if container.contains(.calculated) {
            let payload = try container.decode(CalculatedPayload.self, forKey: .calculated)
            self = .calculated(celsius: payload.celsius, formula: payload.formula)
        } else if container.contains(.airTemperatureFallback) {
            let payload = try container.decode(CelsiusPayload.self, forKey: .airTemperatureFallback)
            self = .airTemperatureFallback(celsius: payload.celsius)
        } else if container.contains(.insufficientInput) {
            _ = try? container.decode(EmptyPayload.self, forKey: .insufficientInput)
            self = .insufficientInput
        } else if container.contains(.outsideFormulaDomain) {
            // 구버전 캐시의 `outsideFormulaDomain`은 상위 스냅샷 디코딩 시 저장된 기온·풍속·습도로 재평가된다.
            _ = try? container.decode(EmptyPayload.self, forKey: .outsideFormulaDomain)
            self = .insufficientInput
        } else if container.contains(.unavailable) {
            _ = try? container.decode(EmptyPayload.self, forKey: .unavailable)
            self = .unavailable
        } else {
            self = .unavailable
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .officialProvided(let celsius):
            try container.encode(CelsiusPayload(celsius: celsius), forKey: .officialProvided)
        case .calculated(let celsius, let formula):
            try container.encode(CalculatedPayload(celsius: celsius, formula: formula), forKey: .calculated)
        case .airTemperatureFallback(let celsius):
            try container.encode(CelsiusPayload(celsius: celsius), forKey: .airTemperatureFallback)
        case .insufficientInput:
            try container.encode(EmptyPayload(), forKey: .insufficientInput)
        case .unavailable:
            try container.encode(EmptyPayload(), forKey: .unavailable)
        }
    }
}

/// 대한민국 기상청 공식 체감온도 산출기 및 대체 추정 정책
/// - 여름철(5~9월, KST): Stull(2011) 습구온도 추정식 + 기상청 2022년 개정 체감온도 공식
/// - 겨울철(10~4월, KST): JAG/TI 공식 (`Ta <= 10.0°C` 및 `V >= 1.3 m/s` 조건 만족 시 공식 산출)
/// - 공식 산출식 적용 범위를 벗어났으나 기온과 필수 입력값(여름 습도 / 겨울 정량 풍속)이 정상 존재하면
///   공식 산출식을 임의 확장하지 않고 실제 기온을 대체 추정값(`.airTemperatureFallback`)으로 구분해 반환한다.
public enum ApparentTemperatureCalculator {
    public static func calculate(
        temperatureCelsius: Double?,
        humidityPercent: Int?,
        windSpeed: WindSpeedValue,
        at referenceDate: Date
    ) -> ApparentTemperatureValue {
        guard let ta = temperatureCelsius, ta.isFinite else {
            return .unavailable
        }

        let month = KMACalendar.monthKST(for: referenceDate)
        if (5...9).contains(month) {
            guard let rhInt = humidityPercent, (0...100).contains(rhInt) else {
                return .insufficientInput
            }
            guard (-20.0...50.0).contains(ta), (5...100).contains(rhInt) else {
                return .airTemperatureFallback(celsius: roundToTenths(ta))
            }
            let rh = Double(rhInt)
            let tw = wetBulbTemperatureStull(temperatureCelsius: ta, relativeHumidityPercent: rh)
            let raw = -0.2442
                + 0.55399 * tw
                + 0.45535 * ta
                - 0.0022 * tw * tw
                + 0.00278 * tw * ta
                + 3.0
            return .calculated(celsius: roundToTenths(raw), formula: .kmaSummerWetBulbStull)
        } else {
            guard let windMetersPerSec = windSpeed.exactMetersPerSecond,
                  windMetersPerSec.isFinite,
                  windMetersPerSec >= 0 else {
                return .insufficientInput
            }
            guard ta <= 10.0, windMetersPerSec >= 1.3 else {
                return .airTemperatureFallback(celsius: roundToTenths(ta))
            }
            let windKmPerHour = windMetersPerSec * 3.6
            let vPow = pow(windKmPerHour, 0.16)
            let raw = 13.12 + 0.6215 * ta - 11.37 * vPow + 0.3965 * vPow * ta
            return .calculated(celsius: roundToTenths(raw), formula: .kmaWinterWindChillJAGTI)
        }
    }

    /// 기존 디스크 캐시에 저장된 구버전 상태(`outsideFormulaDomain` 등)를 저장된 관측·예보 입력값으로 안전하게 재평가한다.
    public static func upgradedIfNeeded(
        _ stored: ApparentTemperatureValue,
        temperatureCelsius: Double?,
        humidityPercent: Int?,
        windSpeed: WindSpeedValue,
        at referenceDate: Date
    ) -> ApparentTemperatureValue {
        switch stored {
        case .officialProvided, .calculated, .airTemperatureFallback:
            return stored
        case .insufficientInput, .unavailable:
            return calculate(
                temperatureCelsius: temperatureCelsius,
                humidityPercent: humidityPercent,
                windSpeed: windSpeed,
                at: referenceDate
            )
        }
    }

    /// Stull (2011) 습구온도 추정식 (`atan` 라디안 사용)
    public static func wetBulbTemperatureStull(
        temperatureCelsius ta: Double,
        relativeHumidityPercent rh: Double
    ) -> Double {
        let term1 = ta * atan(0.151977 * sqrt(rh + 8.313659))
        let term2 = atan(ta + rh)
        let term3 = -atan(rh - 1.67633)
        let term4 = 0.00391838 * pow(rh, 1.5) * atan(0.023101 * rh)
        return term1 + term2 + term3 + term4 - 4.686035
    }

    private static func roundToTenths(_ value: Double) -> Double {
        (value * 10.0).rounded() / 10.0
    }
}
