import SwiftUI

/// SF Symbols 날씨 기호 매핑 정보
public struct WeatherSymbolDescriptor: Equatable, Sendable {
    public let systemName: String
    public let primaryColor: Color
    public let secondaryColor: Color

    public init(systemName: String, primaryColor: Color, secondaryColor: Color = .white) {
        self.systemName = systemName
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
    }
}

/// 도메인 날씨 모델(`WeatherSnapshot`)을 한국어 화면 텍스트·단위·접근성 설명·SF Symbols로 변환하는 일관된 포맷터.
/// 누락·결측 데이터를 0이나 맑음으로 표시하지 않는다.
public enum WeatherPresentationFormatter {
    // MARK: - SF Symbols 매핑

    public static func symbol(for condition: WeatherCondition?, isDaytime: Bool = true) -> WeatherSymbolDescriptor {
        guard let condition else {
            return WeatherSymbolDescriptor(systemName: "cloud", primaryColor: .white.opacity(0.8))
        }

        if condition.lightning?.isPresent == true {
            if condition.precipitation?.hasActivePrecipitation == true {
                return WeatherSymbolDescriptor(
                    systemName: "cloud.bolt.rain.fill",
                    primaryColor: .white,
                    secondaryColor: Color(red: 1.0, green: 0.84, blue: 0.28)
                )
            }
            return WeatherSymbolDescriptor(
                systemName: "cloud.bolt.fill",
                primaryColor: .white,
                secondaryColor: Color(red: 1.0, green: 0.84, blue: 0.28)
            )
        }

        if let pty = condition.precipitation {
            switch pty {
            case .rain:
                return WeatherSymbolDescriptor(
                    systemName: "cloud.rain.fill",
                    primaryColor: .white,
                    secondaryColor: Color(red: 0.45, green: 0.80, blue: 1.0)
                )
            case .shower:
                return WeatherSymbolDescriptor(
                    systemName: isDaytime ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill",
                    primaryColor: .white,
                    secondaryColor: Color(red: 0.45, green: 0.80, blue: 1.0)
                )
            case .drizzle:
                return WeatherSymbolDescriptor(
                    systemName: "cloud.drizzle.fill",
                    primaryColor: .white,
                    secondaryColor: Color(red: 0.55, green: 0.84, blue: 1.0)
                )
            case .rainSnow, .drizzleSnow:
                return WeatherSymbolDescriptor(
                    systemName: "cloud.sleet.fill",
                    primaryColor: .white,
                    secondaryColor: Color(red: 0.68, green: 0.88, blue: 1.0)
                )
            case .snow:
                return WeatherSymbolDescriptor(
                    systemName: "cloud.snow.fill",
                    primaryColor: .white,
                    secondaryColor: Color(red: 0.82, green: 0.94, blue: 1.0)
                )
            case .snowFlurry:
                return WeatherSymbolDescriptor(
                    systemName: "wind.snow",
                    primaryColor: .white,
                    secondaryColor: Color(red: 0.82, green: 0.94, blue: 1.0)
                )
            case .none, .unknown:
                break
            }
        }

        if let sky = condition.sky {
            switch sky {
            case .clear:
                return isDaytime
                    ? WeatherSymbolDescriptor(
                        systemName: "sun.max.fill",
                        primaryColor: Color(red: 1.0, green: 0.84, blue: 0.26),
                        secondaryColor: Color(red: 1.0, green: 0.84, blue: 0.26)
                    )
                    : WeatherSymbolDescriptor(
                        systemName: "moon.stars.fill",
                        primaryColor: Color(red: 0.88, green: 0.92, blue: 1.0),
                        secondaryColor: Color(red: 0.88, green: 0.92, blue: 1.0)
                    )
            case .partlyCloudy:
                return isDaytime
                    ? WeatherSymbolDescriptor(
                        systemName: "cloud.sun.fill",
                        primaryColor: .white,
                        secondaryColor: Color(red: 1.0, green: 0.84, blue: 0.28)
                    )
                    : WeatherSymbolDescriptor(
                        systemName: "cloud.moon.fill",
                        primaryColor: .white,
                        secondaryColor: Color(red: 0.84, green: 0.90, blue: 1.0)
                    )
            case .overcast:
                return WeatherSymbolDescriptor(systemName: "cloud.fill", primaryColor: .white.opacity(0.92))
            case .unknown:
                return WeatherSymbolDescriptor(systemName: "questionmark.circle", primaryColor: .white.opacity(0.75))
            }
        }

        return WeatherSymbolDescriptor(systemName: "questionmark.circle", primaryColor: .white.opacity(0.75))
    }

    // MARK: - 날씨 상태 문자열

    public static func conditionText(for condition: WeatherCondition?) -> String {
        guard let condition else { return "상태 정보 없음" }

        let hasBolt = condition.lightning?.isPresent == true
        var base: String?

        if let pty = condition.precipitation {
            switch pty {
            case .rain:
                if condition.sky == .partlyCloudy { base = "구름많고 비" }
                else if condition.sky == .overcast { base = "흐리고 비" }
                else { base = "비" }
            case .rainSnow:
                base = "비 또는 눈"
            case .snow:
                base = "눈"
            case .shower:
                base = "소나기"
            case .drizzle:
                base = "빗방울"
            case .drizzleSnow:
                base = "빗방울·눈날림"
            case .snowFlurry:
                base = "눈날림"
            case .none:
                break
            case .unknown:
                base = "강수 형태 미확인"
            }
        }

        if base == nil, let sky = condition.sky {
            switch sky {
            case .clear: base = "맑음"
            case .partlyCloudy: base = "구름많음"
            case .overcast: base = "흐림"
            case .unknown: base = "하늘 상태 미확인"
            }
        }

        if base == nil, condition.precipitation == PrecipitationType.none {
            base = "강수 없음"
        }

        let resolved = base ?? "상태 정보 없음"
        return hasBolt ? "\(resolved) · 낙뢰" : resolved
    }

    // MARK: - 기온·체감온도 포맷

    public static func degreeText(_ celsius: Double?, unit: TemperatureUnit = .celsius) -> String {
        guard let celsius, celsius.isFinite else { return "--" }
        let converted = unit.convert(fromCelsius: celsius)
        let rounded = Int(converted.rounded())
        return "\(rounded)°"
    }

    public static func preciseDegreeText(_ celsius: Double?, unit: TemperatureUnit = .celsius) -> String {
        guard let celsius, celsius.isFinite else { return "데이터 없음" }
        let converted = unit.convert(fromCelsius: celsius)
        return String(format: "%.1f%@", converted, unit.symbol)
    }

    public static func accessibilityDegreeText(_ celsius: Double?, unit: TemperatureUnit = .celsius) -> String {
        guard let celsius, celsius.isFinite else { return "기온 정보 없음" }
        let converted = unit.convert(fromCelsius: celsius)
        let rounded = Int(converted.rounded())
        let unitSpoken = unit == .celsius ? "섭씨" : "화씨"
        if rounded < 0 {
            return "\(unitSpoken) 영하 \(abs(rounded))도"
        }
        return "\(unitSpoken) \(rounded)도"
    }

    public static func apparentTemperatureHeroText(
        _ apparent: ApparentTemperatureValue,
        unit: TemperatureUnit = .celsius
    ) -> String? {
        switch apparent {
        case .officialProvided(let celsius):
            return "체감 \(degreeText(celsius, unit: unit))"
        case .calculated(let celsius, _):
            return "체감 \(degreeText(celsius, unit: unit)) (산출식 추정)"
        case .airTemperatureFallback(let celsius):
            return "체감 \(degreeText(celsius, unit: unit)) (실제 기온 대체)"
        case .insufficientInput, .unavailable:
            return nil
        }
    }

    public static func apparentTemperatureDetail(
        _ apparent: ApparentTemperatureValue,
        unit: TemperatureUnit = .celsius
    ) -> (headline: String, caption: String)? {
        switch apparent {
        case .officialProvided(let celsius):
            return (degreeText(celsius, unit: unit), "기상청 공식 제공 체감온도")
        case .calculated(let celsius, let formula):
            switch formula {
            case .kmaSummerWetBulbStull:
                return (degreeText(celsius, unit: unit), "기상청 여름철(5~9월) 습구온도 산출식 계산값")
            case .kmaWinterWindChillJAGTI:
                return (degreeText(celsius, unit: unit), "기상청 겨울철(10~4월) 풍속냉각 산출식 계산값")
            }
        case .airTemperatureFallback(let celsius):
            return (degreeText(celsius, unit: unit), "산출식 적용 범위 밖 · 실제 기온 대체 추정값")
        case .insufficientInput, .unavailable:
            return nil
        }
    }

    public static func apparentTemperatureUnavailableReason(_ apparent: ApparentTemperatureValue) -> String? {
        switch apparent {
        case .insufficientInput:
            return "체감온도 계산에 필요한 습도·풍속 자료가 부족합니다."
        case .unavailable:
            return "기온 자료가 없어 체감온도를 표시할 수 없습니다."
        case .officialProvided, .calculated, .airTemperatureFallback:
            return nil
        }
    }

    // MARK: - 강수·적설·바람·습도 포맷

    public static func precipitationText(_ amount: PrecipitationAmount) -> String {
        switch amount {
        case .none:
            return "0mm"
        case .millimeters(let mm):
            return mm.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(mm))mm"
                : String(format: "%.1fmm", mm)
        case .underMillimeters(let mm):
            return mm.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(mm))mm 미만"
                : String(format: "%.1fmm 미만", mm)
        case .rangeMillimeters(let minVal, let maxVal):
            return "\(cleanNumber(minVal))~\(cleanNumber(maxVal))mm"
        case .atLeastMillimeters(let mm):
            return "\(cleanNumber(mm))mm 이상"
        case .qualitative(let raw):
            return raw
        case .unavailable:
            return "데이터 없음"
        }
    }

    public static func snowfallText(_ amount: SnowfallAmount) -> String {
        switch amount {
        case .none:
            return "0cm"
        case .centimeters(let cm):
            return "\(cleanNumber(cm))cm"
        case .underCentimeters(let cm):
            return "\(cleanNumber(cm))cm 미만"
        case .rangeCentimeters(let minVal, let maxVal):
            return "\(cleanNumber(minVal))~\(cleanNumber(maxVal))cm"
        case .atLeastCentimeters(let cm):
            return "\(cleanNumber(cm))cm 이상"
        case .qualitative(let raw):
            return raw
        case .unavailable:
            return "데이터 없음"
        }
    }

    public static func windSpeedText(_ speed: WindSpeedValue, unit: WindSpeedUnit = .metersPerSecond) -> String {
        switch speed {
        case .metersPerSecond(let ms):
            let converted = unit.convert(fromMetersPerSecond: ms)
            return String(format: "%.1f%@", converted, unit.symbol)
        case .rangeMetersPerSecond(let minVal, let maxVal):
            let cMin = unit.convert(fromMetersPerSecond: minVal)
            let cMax = unit.convert(fromMetersPerSecond: maxVal)
            return "\(cleanNumber(cMin))~\(cleanNumber(cMax))\(unit.symbol)"
        case .atLeastMetersPerSecond(let ms):
            let converted = unit.convert(fromMetersPerSecond: ms)
            return "\(cleanNumber(converted))\(unit.symbol) 이상"
        case .qualitative(let label):
            return label
        case .unavailable:
            return "데이터 없음"
        }
    }

    public static func windDirectionSummary(_ wind: WindVector) -> String {
        guard let cardinal = wind.cardinalDirection, let deg = wind.directionDegrees else {
            return "풍향 정보 없음"
        }
        return "\(cardinal.koreanLabel)풍 (\(Int(deg.rounded()))°)"
    }

    public static func windVectorComponentSummary(_ wind: WindVector, unit: WindSpeedUnit = .metersPerSecond) -> String? {
        guard let uuu = wind.eastWestComponent, let vvv = wind.northSouthComponent else {
            return nil
        }
        let uConv = unit.convert(fromMetersPerSecond: uuu)
        let vConv = unit.convert(fromMetersPerSecond: vvv)
        let ew = uConv >= 0 ? String(format: "동 +%.1f", uConv) : String(format: "서 %.1f", uConv)
        let ns = vConv >= 0 ? String(format: "북 +%.1f", vConv) : String(format: "남 %.1f", vConv)
        return "성분 \(ew) · \(ns) \(unit.symbol)"
    }

    // MARK: - KST 시각·요일 포맷

    private static let koreanWeekdaySymbols = ["일", "월", "화", "수", "목", "금", "토"]

    public static func hourSlotLabelKST(for validAt: Date, now: Date) -> String {
        let nowComps = KMACalendar.components(for: now)
        let slotComps = KMACalendar.components(for: validAt)
        if nowComps.year == slotComps.year,
           nowComps.month == slotComps.month,
           nowComps.day == slotComps.day,
           nowComps.hour == slotComps.hour {
            return "지금"
        }

        return clockHourStringKST(for: validAt)
    }

    public static func clockHourStringKST(for date: Date) -> String {
        weatherClock.hour.string(from: date)
    }

    public static func koreanWeekdayKST(for date: Date) -> String {
        let index = KMACalendar.gregorianKST.component(.weekday, from: date) - 1
        guard koreanWeekdaySymbols.indices.contains(index) else {
            return KMACalendar.isoDateStringKST(for: date)
        }
        return koreanWeekdaySymbols[index]
    }

    public static func dayRowTitleKST(for startOfDayKST: Date, now: Date) -> String {
        let todayStart = KMACalendar.startOfDayKST(for: now)
        if startOfDayKST == todayStart {
            return "오늘"
        }
        return koreanWeekdayKST(for: startOfDayKST)
    }

    public static func shortMonthDayKST(for date: Date) -> String {
        let comps = KMACalendar.components(for: date)
        return "\(comps.month ?? 1)/\(comps.day ?? 1)"
    }

    public static func fullDateKST(for date: Date) -> String {
        let comps = KMACalendar.components(for: date)
        return "\(comps.year ?? 0)년 \(comps.month ?? 0)월 \(comps.day ?? 0)일 \(koreanWeekdayKST(for: date))요일"
    }

    private static let systemTimeFormat = SystemWeatherTimeFormat()
    static var weatherClock: WeatherTimeFormat { systemTimeFormat.formatters }

    static func refreshSystemTimeFormat() {
        systemTimeFormat.refresh()
    }

    public static func clockHMStringKST(for date: Date) -> String {
        weatherClock.hourMinute.string(from: date)
    }

    public static func timestampKST(for date: Date) -> String {
        "\(KMACalendar.isoDateStringKST(for: date)) \(clockHMStringKST(for: date)) KST"
    }

    public static func highLowSummaryText(
        highCelsius: Double?,
        lowCelsius: Double?,
        unit: TemperatureUnit = .celsius
    ) -> String {
        "최고:\(degreeText(highCelsius, unit: unit)) 최저:\(degreeText(lowCelsius, unit: unit))"
    }

    private static func cleanNumber(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(value))"
        }
        return String(format: "%.1f", value)
    }
}

/// The locale selects the clock cycle and wording. Weather dates always use KST.
struct WeatherTimeFormat {
    let locale: Locale
    let hour: DateFormatter
    let hourMinute: DateFormatter

    init(locale: Locale) {
        self.locale = locale
        hour = Self.makeFormatter(template: "j", locale: locale)
        hourMinute = Self.makeFormatter(template: "jm", locale: locale)
    }

    private static func makeFormatter(template: String, locale: Locale) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = KMACalendar.gregorianKST
        formatter.timeZone = KMACalendar.kstTimeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        if locale.language.languageCode?.identifier == "ko" {
            // Korean 24-hour labels use two digits and represent midnight as 00.
            let pattern = formatter.dateFormat.replacingOccurrences(
                of: "[Hk]+", with: "HH", options: .regularExpression
            )
            if pattern != formatter.dateFormat { formatter.dateFormat = pattern }
        }
        return formatter
    }
}

@Observable
private final class SystemWeatherTimeFormat: @unchecked Sendable {
    private let lock = NSLock()
    @ObservationIgnored private var cached = WeatherTimeFormat(locale: .current)
    @ObservationIgnored private var localeObserver: NSObjectProtocol?

    init() {
        localeObserver = NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        if let localeObserver { NotificationCenter.default.removeObserver(localeObserver) }
    }

    var formatters: WeatherTimeFormat {
        access(keyPath: \.formatters)
        return lock.withLock { cached }
    }

    func refresh() {
        let next = WeatherTimeFormat(locale: .current)
        let previous = lock.withLock { cached }
        guard next.locale != previous.locale
                || next.hour.dateFormat != previous.hour.dateFormat
                || next.hourMinute.dateFormat != previous.hourMinute.dateFormat else { return }
        withMutation(keyPath: \.formatters) {
            lock.withLock { cached = next }
        }
    }
}

/// 일관된 SF Symbol 날씨 아이콘 뷰
public struct WeatherConditionIconView: View {
    public let condition: WeatherCondition?
    public let isDaytime: Bool
    public var font: Font = .title3

    public init(condition: WeatherCondition?, isDaytime: Bool = true, font: Font = .title3) {
        self.condition = condition
        self.isDaytime = isDaytime
        self.font = font
    }

    public var body: some View {
        let descriptor = WeatherPresentationFormatter.symbol(for: condition, isDaytime: isDaytime)
        Image(systemName: descriptor.systemName)
            .symbolRenderingMode(.palette)
            .foregroundStyle(descriptor.primaryColor, descriptor.secondaryColor)
            .font(font)
            .accessibilityHidden(true)
    }
}
