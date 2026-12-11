import SwiftUI

/// 화면 전반에서 일관되게 사용하는 여백·모서리·폭 토큰
public enum WeatherLayoutTokens {
    public static let horizontalMargin: CGFloat = 20
    public static let cardSpacing: CGFloat = 12
    public static let cardCornerRadius: CGFloat = 22
    public static let cardPadding: CGFloat = 16
    public static let maxReadableColumnWidth: CGFloat = 680
    public static let metricTileMinHeight: CGFloat = 154
    public static let heroTemperatureSize: CGFloat = 100
    public static let controlsSize: CGFloat = 44
    public static let secondaryText = Color.white.opacity(0.78)
}

/// The scroll layout keeps its original height. Only the card's visible slice shrinks.
struct WeatherCardFold: Equatable {
    let topInset: CGFloat
    let visibleHeight: CGFloat?
    let surfaceOffset: CGFloat
    let opacity: Double
    let isBeingCovered: Bool
    private let heldBandHeight: CGFloat

    init(bounds: CGRect = .zero, pinLine: CGFloat = 0, titleBandHeight: CGFloat = 0,
         successorGap: CGFloat? = nil) {
        let travel = max(0, pinLine - bounds.minY)
        let remaining = bounds.height - travel
        let band = min(bounds.height, titleBandHeight)

        if let successorGap, travel > 0, band > 0 {
            // Adjacent rows keep their layout spacing even while the card surface is pinned.
            let nextTopFromPin = bounds.maxY + successorGap - pinLine
            let uncovered = min(1, max(0, nextTopFromPin / band))
            if uncovered > 0 {
                topInset = min(travel, bounds.height - band)
                visibleHeight = max(remaining, band)
                surfaceOffset = max(0, band - remaining)
                opacity = Double(uncovered * uncovered)
                isBeingCovered = uncovered < 1
                heldBandHeight = band
            } else {
                topInset = bounds.height
                visibleHeight = 0
                surfaceOffset = 0
                opacity = 0
                isBeingCovered = true
                heldBandHeight = 0
            }
        } else {
            topInset = min(bounds.height, travel)
            visibleHeight = travel > 0 ? max(0, remaining) : nil
            surfaceOffset = 0
            opacity = band > 0 ? Double(min(1, max(0, remaining) / band)) : 1
            isBeingCovered = false
            heldBandHeight = 0
        }
    }

    func titleOffset(for bandHeight: CGFloat) -> CGFloat {
        guard let visibleHeight else { return 0 }
        return topInset - max(0, bandHeight - visibleHeight)
    }

    func bodyTopInset(for verticalInsets: CGFloat) -> CGFloat {
        let earlyClip = max(0, heldBandHeight - verticalInsets)
        return topInset + min(topInset, earlyClip)
    }

    func showsBody(startInset: CGFloat, endInset: CGFloat) -> Bool {
        visibleHeight.map { $0 > max(heldBandHeight, startInset + endInset) } ?? true
    }
}

/// 날씨 상태 및 KST 낮·밤 시간대에 따른 장면 분류
public enum WeatherSceneKind: String, Sendable, Equatable {
    case clearDay
    case clearNight
    case partlyCloudyDay
    case partlyCloudyNight
    case overcastDay
    case overcastNight
    case precipitationDay
    case precipitationNight
    case snow
    case thunderstorm
    case neutral
}

/// 장면별 배경 그라디언트 및 전경 대비 팔레트
public struct WeatherSceneTheme: Sendable, Equatable {
    public let kind: WeatherSceneKind
    public let gradientStops: [Color]
    public let ambientAccent: Color
    public let prefersDarkForegroundOnSky: Bool

    /// 검증된 일출·일몰 데이터가 연동되기 전에는 KST 시각(06:00..<18:30)을 기준으로 낮·밤 배경을 결정한다 (`PROJECT_SPEC.md`).
    public static func isDaytimeKST(at date: Date) -> Bool {
        let comps = KMACalendar.components(for: date)
        let minutes = (comps.hour ?? 12) * 60 + (comps.minute ?? 0)
        return (6 * 60 ..< (18 * 60 + 30)).contains(minutes)
    }

    public static func resolve(
        condition: WeatherCondition?,
        at referenceDate: Date,
        colorScheme: ColorScheme
    ) -> WeatherSceneTheme {
        let isDay = isDaytimeKST(at: referenceDate)
        let summary = condition?.representativeSummary ?? .unknown

        let kind: WeatherSceneKind
        switch summary {
        case .thunderstorm:
            kind = .thunderstorm
        case .snow, .rainSnow, .snowFlurry:
            kind = .snow
        case .rain, .shower, .drizzle:
            kind = isDay ? .precipitationDay : .precipitationNight
        case .overcast:
            kind = isDay ? .overcastDay : .overcastNight
        case .partlyCloudy:
            kind = isDay ? .partlyCloudyDay : .partlyCloudyNight
        case .clear:
            kind = isDay ? .clearDay : .clearNight
        case .unknown:
            kind = .neutral
        }

        let isDarkUI = (colorScheme == .dark)

        switch kind {
        case .clearDay:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: isDarkUI
                    ? [Color(red: 0.10, green: 0.23, blue: 0.47), Color(red: 0.16, green: 0.37, blue: 0.64), Color(red: 0.31, green: 0.53, blue: 0.75)]
                    : [Color(red: 0.13, green: 0.30, blue: 0.56), Color(red: 0.21, green: 0.43, blue: 0.70), Color(red: 0.39, green: 0.59, blue: 0.82)],
                ambientAccent: Color(red: 0.98, green: 0.84, blue: 0.42),
                prefersDarkForegroundOnSky: false
            )

        case .clearNight:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.05, green: 0.09, blue: 0.22),
                    Color(red: 0.10, green: 0.16, blue: 0.35),
                    Color(red: 0.15, green: 0.24, blue: 0.46),
                ],
                ambientAccent: Color(red: 0.72, green: 0.80, blue: 0.98),
                prefersDarkForegroundOnSky: false
            )

        case .partlyCloudyDay:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: isDarkUI
                    ? [Color(red: 0.16, green: 0.35, blue: 0.58), Color(red: 0.24, green: 0.46, blue: 0.68), Color(red: 0.32, green: 0.55, blue: 0.75)]
                    : [Color(red: 0.23, green: 0.49, blue: 0.78), Color(red: 0.35, green: 0.60, blue: 0.84), Color(red: 0.48, green: 0.70, blue: 0.89)],
                ambientAccent: Color.white.opacity(0.65),
                prefersDarkForegroundOnSky: false
            )

        case .partlyCloudyNight:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.09, green: 0.13, blue: 0.26),
                    Color(red: 0.15, green: 0.21, blue: 0.37),
                    Color(red: 0.21, green: 0.29, blue: 0.46),
                ],
                ambientAccent: Color(red: 0.64, green: 0.72, blue: 0.88),
                prefersDarkForegroundOnSky: false
            )

        case .overcastDay:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.29, green: 0.34, blue: 0.43),
                    Color(red: 0.34, green: 0.40, blue: 0.49),
                    Color(red: 0.42, green: 0.48, blue: 0.57),
                ],
                ambientAccent: Color.white.opacity(0.45),
                prefersDarkForegroundOnSky: false
            )

        case .overcastNight:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.11, green: 0.15, blue: 0.23),
                    Color(red: 0.17, green: 0.22, blue: 0.31),
                    Color(red: 0.23, green: 0.29, blue: 0.39),
                ],
                ambientAccent: Color(red: 0.55, green: 0.62, blue: 0.72),
                prefersDarkForegroundOnSky: false
            )

        case .precipitationDay:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.18, green: 0.27, blue: 0.40),
                    Color(red: 0.24, green: 0.36, blue: 0.50),
                    Color(red: 0.30, green: 0.44, blue: 0.58),
                ],
                ambientAccent: Color(red: 0.48, green: 0.78, blue: 0.98),
                prefersDarkForegroundOnSky: false
            )

        case .precipitationNight:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.08, green: 0.13, blue: 0.22),
                    Color(red: 0.13, green: 0.20, blue: 0.32),
                    Color(red: 0.18, green: 0.27, blue: 0.40),
                ],
                ambientAccent: Color(red: 0.42, green: 0.72, blue: 0.95),
                prefersDarkForegroundOnSky: false
            )

        case .snow:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.24, green: 0.35, blue: 0.52),
                    Color(red: 0.34, green: 0.46, blue: 0.64),
                    Color(red: 0.45, green: 0.57, blue: 0.74),
                ],
                ambientAccent: Color.white.opacity(0.85),
                prefersDarkForegroundOnSky: false
            )

        case .thunderstorm:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.12, green: 0.14, blue: 0.24),
                    Color(red: 0.19, green: 0.22, blue: 0.34),
                    Color(red: 0.26, green: 0.30, blue: 0.43),
                ],
                ambientAccent: Color(red: 0.96, green: 0.80, blue: 0.36),
                prefersDarkForegroundOnSky: false
            )

        case .neutral:
            return WeatherSceneTheme(
                kind: kind,
                gradientStops: [
                    Color(red: 0.19, green: 0.30, blue: 0.47),
                    Color(red: 0.26, green: 0.39, blue: 0.57),
                    Color(red: 0.34, green: 0.48, blue: 0.65),
                ],
                ambientAccent: Color.white.opacity(0.5),
                prefersDarkForegroundOnSky: false
            )
        }
    }

    /// 기온 구간(°C)에 대응하는 일별 기온 범위 막대 그라디언트 색상
    public static func temperatureBarColors(minCelsius: Double, maxCelsius: Double) -> [Color] {
        let start = color(forTemperatureCelsius: minCelsius)
        let mid = color(forTemperatureCelsius: (minCelsius + maxCelsius) * 0.5)
        let end = color(forTemperatureCelsius: maxCelsius)
        return [start, mid, end]
    }

    public static func color(forTemperatureCelsius temp: Double) -> Color {
        switch temp {
        case ..<(-5):
            return Color(red: 0.28, green: 0.58, blue: 0.98)
        case (-5)..<5:
            return Color(red: 0.34, green: 0.78, blue: 0.96)
        case 5..<15:
            return Color(red: 0.42, green: 0.84, blue: 0.68)
        case 15..<24:
            return Color(red: 0.95, green: 0.78, blue: 0.30)
        case 24..<30:
            return Color(red: 0.98, green: 0.55, blue: 0.25)
        default:
            return Color(red: 0.95, green: 0.32, blue: 0.28)
        }
    }
}

/// 앱(`Canvas`)과 위젯(`Capsule`)이 공통 사용하는 일별 기온 범위 막대 기하 비율 계산기.
/// 렌더링 방식은 각 타깃의 시각·성능 특성에 맞춰 분리하고, 구간 정규화·클램핑 수식만 단일화한다.
public enum TemperatureRangeBarGeometry {
    public struct ActiveSegment: Equatable, Sendable {
        public let startX: CGFloat
        public let width: CGFloat
    }

    public static func activeSegment(
        dayMin: Double?,
        dayMax: Double?,
        overallSpan: (min: Double, max: Double)?,
        totalWidth: CGFloat,
        minimumWidth: CGFloat
    ) -> ActiveSegment? {
        guard let span = overallSpan,
              let dMin = dayMin,
              let dMax = dayMax,
              span.max > span.min else {
            return nil
        }
        let clampedTotal = max(1, totalWidth)
        let denom = span.max - span.min
        let startRatio = min(max(0, (dMin - span.min) / denom), 1)
        let endRatio = min(max(startRatio, (dMax - span.min) / denom), 1)
        let activeWidth = min(clampedTotal, max(minimumWidth, clampedTotal * CGFloat(endRatio - startRatio)))
        let startX = min(clampedTotal * CGFloat(startRatio), clampedTotal - activeWidth)
        return ActiveSegment(startX: startX, width: activeWidth)
    }

    public static func indicatorCenterX(
        value: Double?,
        overallSpan: (min: Double, max: Double)?,
        totalWidth: CGFloat,
        diameter: CGFloat
    ) -> CGFloat? {
        guard let span = overallSpan,
              let value,
              span.max > span.min else {
            return nil
        }
        let clampedTotal = max(1, totalWidth)
        let denom = span.max - span.min
        let ratio = min(max(0, (value - span.min) / denom), 1)
        let clampedDiameter = min(diameter, clampedTotal)
        return min(
            max(clampedDiameter * 0.5, clampedTotal * CGFloat(ratio)),
            clampedTotal - clampedDiameter * 0.5
        )
    }
}
