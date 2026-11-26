import Foundation

/// 테스트 가능한 시계 추상화
public protocol WeatherClock: Sendable {
    var now: Date { get }
}

public struct SystemWeatherClock: WeatherClock {
    public init() {}
    public var now: Date { Date() }
}

public struct FixedWeatherClock: WeatherClock {
    public let now: Date
    public init(now: Date) {
        self.now = now
    }
}

/// 한국 표준시(`Asia/Seoul`, UTC+09:00) 및 그레고리안 달력 고정 시간 유틸리티.
/// 기기 시간대나 사용자 달력 설정과 무관하게 KMA 발표/유효 시각과 KST 자정 경계를 일관되게 처리한다.
public enum KMACalendar {
    public static let kstTimeZone: TimeZone = {
        guard let tz = TimeZone(identifier: "Asia/Seoul") else {
            return TimeZone(secondsFromGMT: 9 * 3600)!
        }
        return tz
    }()

    public static let utcTimeZone: TimeZone = TimeZone(secondsFromGMT: 0)!

    public static var gregorianKST: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = kstTimeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    public static func components(for date: Date) -> DateComponents {
        gregorianKST.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }

    public static func startOfDayKST(for date: Date) -> Date {
        gregorianKST.startOfDay(for: date)
    }

    public static func addingDaysKST(_ days: Int, to date: Date) -> Date {
        gregorianKST.date(byAdding: .day, value: days, to: date) ?? date.addingTimeInterval(Double(days) * 86_400)
    }

    public static func addingHoursKST(_ hours: Int, to date: Date) -> Date {
        gregorianKST.date(byAdding: .hour, value: hours, to: date) ?? date.addingTimeInterval(Double(hours) * 3_600)
    }

    public static func addingMinutesKST(_ minutes: Int, to date: Date) -> Date {
        gregorianKST.date(byAdding: .minute, value: minutes, to: date) ?? date.addingTimeInterval(Double(minutes) * 60)
    }

    public static func monthKST(for date: Date) -> Int {
        gregorianKST.component(.month, from: date)
    }

    public static func hourKST(for date: Date) -> Int {
        gregorianKST.component(.hour, from: date)
    }

    /// KST 기준 날짜(`yyyyMMdd`) 문자열 생성
    public static func baseDateString(for date: Date) -> String {
        let comps = gregorianKST.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// KST 기준 ISO 날짜(`yyyy-MM-dd`) 문자열 생성
    public static func isoDateStringKST(for date: Date) -> String {
        let comps = gregorianKST.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// KST 기준 시각(`HHmm`) 문자열 생성
    public static func baseTimeString(for date: Date) -> String {
        let comps = gregorianKST.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    /// KST 기준 날짜·시각(`yyyyMMddHHmm`) 문자열 생성 (`tmFc` 등)
    public static func dateTimeString(for date: Date) -> String {
        "\(baseDateString(for: date))\(baseTimeString(for: date))"
    }

    /// KST 연·월·일·시·분으로부터 `Date` 생성
    public static func makeDateKST(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0
    ) -> Date? {
        var comps = DateComponents()
        comps.calendar = gregorianKST
        comps.timeZone = kstTimeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        guard let date = gregorianKST.date(from: comps) else { return nil }
        // 존재하지 않는 날짜(예: 2월 30일) 자동 이월 방지
        let roundTrip = gregorianKST.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard roundTrip.year == year,
              roundTrip.month == month,
              roundTrip.day == day,
              roundTrip.hour == hour,
              roundTrip.minute == minute else {
            return nil
        }
        return date
    }

    /// KST `yyyyMMdd`와 `HHmm` 문자열을 파싱하여 `Date`로 변환한다.
    /// `"2400"` 시각이 입력된 경우 해당 날짜의 다음 날 KST `00:00`으로 정규화한다.
    public static func parseKST(dateString: String, timeString: String) -> Date? {
        let cleanDate = dateString.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTime = timeString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanDate.count == 8,
              let year = Int(cleanDate.prefix(4)),
              let month = Int(cleanDate.dropFirst(4).prefix(2)),
              let day = Int(cleanDate.suffix(2)) else {
            return nil
        }

        let paddedTime = cleanTime.count == 3 ? "0" + cleanTime : cleanTime
        guard paddedTime.count == 4,
              let hour = Int(paddedTime.prefix(2)),
              let minute = Int(paddedTime.suffix(2)),
              (0...59).contains(minute) else {
            return nil
        }

        if hour == 24 && minute == 0 {
            guard let start = makeDateKST(year: year, month: month, day: day, hour: 0, minute: 0) else {
                return nil
            }
            return addingDaysKST(1, to: start)
        }

        guard (0...23).contains(hour) else { return nil }
        return makeDateKST(year: year, month: month, day: day, hour: hour, minute: minute)
    }

    /// KST `yyyyMMddHHmm` 문자열을 파싱한다.
    public static func parseKST(dateTimeString: String) -> Date? {
        let clean = dateTimeString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count == 12 else { return nil }
        return parseKST(
            dateString: String(clean.prefix(8)),
            timeString: String(clean.suffix(4))
        )
    }
}

/// 전송·디스크 저장용 UTC ISO 8601 JSON 인코더·디코더 팩토리
public enum KMAJSONCoding {
    public static func makeEncoder(prettyPrinted: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys]
        if prettyPrinted {
            formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
