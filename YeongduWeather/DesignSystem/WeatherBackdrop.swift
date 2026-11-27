import SwiftUI

/// 데이터의 유효 시각과 별도로 현재 KST 조명을 갱신하는 장식용 배경.
struct WeatherBackdrop: View {
    let condition: WeatherCondition?
    let clock: any WeatherClock
    var isVisible = true

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var isActive: Bool { scenePhase == .active && isVisible }
    private var canAnimate: Bool { isActive && !reduceMotion && !lowPowerMode && !reduceTransparency }

    var body: some View {
        Group {
            if isActive {
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    sky(at: clock.now)
                }
            } else {
                sky(at: clock.now)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func sky(at date: Date) -> some View {
        let theme = WeatherSceneTheme.resolve(condition: condition, at: date, colorScheme: colorScheme)
        let twilight = WeatherTwilight(at: date)

        return ZStack {
            if let blend = twilight.blend {
                let earlierTheme = WeatherSceneTheme.resolve(
                    condition: condition,
                    at: date.addingTimeInterval(-49 * 60),
                    colorScheme: colorScheme
                )
                let laterTheme = WeatherSceneTheme.resolve(
                    condition: condition,
                    at: date.addingTimeInterval(49 * 60),
                    colorScheme: colorScheme
                )
                gradient(earlierTheme)
                gradient(laterTheme).opacity(blend)
            } else {
                gradient(theme)
                    .id(theme.kind)
                    .transition(.opacity)
            }

            if !reduceTransparency {
                Rectangle()
                    .fill(
                        RadialGradient(
                            colors: [twilight.color.opacity(twilight.intensity), .clear],
                            center: UnitPoint(x: twilight.isMorning ? 0.16 : 0.84, y: 0.39),
                            startRadius: 5,
                            endRadius: 320
                        )
                    )
                    .opacity(theme.kind == .neutral ? 0 : 1)

                WeatherAtmosphereView(theme: theme, animates: canAnimate)
                    .id(theme.kind)
                    .transition(.opacity)
            }

            LinearGradient(
                colors: [.black.opacity(0.12), .clear, Color(red: 0.04, green: 0.09, blue: 0.18).opacity(0.37)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(canAnimate ? .easeInOut(duration: 0.65) : nil, value: theme.kind)
        .animation(canAnimate ? .easeInOut(duration: 1.0) : nil, value: twilight.intensity)
    }

    private func gradient(_ theme: WeatherSceneTheme) -> some View {
        LinearGradient(colors: theme.gradientStops, startPoint: .topLeading, endPoint: .bottom)
    }
}

/// 시간대에 따른 장식용 색상이다. 천문 관측 시각으로 표시하지 않는다.
struct WeatherTwilight {
    let isMorning: Bool
    let intensity: Double
    let blend: Double?

    init(at date: Date) {
        let parts = KMACalendar.components(for: date)
        let minutes = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        isMorning = minutes < 12 * 60
        let center = isMorning ? 6 * 60 : 18 * 60 + 30
        let offset = Double(minutes - center) / 48
        let progress = max(0, 1 - abs(offset))
        intensity = progress * progress * (3 - 2 * progress) * 0.65
        let fraction = (offset + 1) / 2
        blend = abs(offset) < 1 ? fraction * fraction * (3 - 2 * fraction) : nil
    }

    var color: Color {
        isMorning ? Color(red: 0.97, green: 0.63, blue: 0.47) : Color(red: 0.95, green: 0.45, blue: 0.40)
    }
}

private struct WeatherAtmosphereView: View {
    let theme: WeatherSceneTheme
    let animates: Bool

    var body: some View {
        ZStack {
            if theme.kind.hasMovingAtmosphere {
                atmosphereLayer(interval: 1.0 / 12.0, draw: drawClouds)
            }

            Canvas(rendersAsynchronously: true) { context, size in
                if theme.kind == .clearNight || theme.kind == .partlyCloudyNight {
                    drawStars(in: context, size: size)
                }
                if theme.kind == .clearDay || theme.kind == .partlyCloudyDay {
                    drawLight(in: context, size: size)
                }
            }
            switch theme.kind {
            case .precipitationDay, .precipitationNight, .thunderstorm, .snow:
                atmosphereLayer(interval: 1.0 / 24.0) { context, size, time in
                    drawPrecipitation(in: context, size: size, time: time, snow: theme.kind == .snow)
                }
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func atmosphereLayer(
        interval: TimeInterval,
        draw: @escaping (GraphicsContext, CGSize, TimeInterval) -> Void
    ) -> some View {
        if animates {
            TimelineView(.animation(minimumInterval: interval)) { timeline in
                Canvas(rendersAsynchronously: true) { context, size in
                    draw(context, size, timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        } else {
            Canvas { context, size in draw(context, size, 0) }
        }
    }

    private func drawLight(in context: GraphicsContext, size: CGSize) {
        let origin = CGPoint(x: size.width * 0.78, y: size.height * 0.13)
        let radius = min(size.width * 0.48, 260)
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: Color(red: 1, green: 0.93, blue: 0.82).opacity(0.82), location: 0),
                    .init(color: Color(red: 0.81, green: 0.90, blue: 1).opacity(0.28), location: 0.25),
                    .init(color: .clear, location: 1),
                ]),
                center: origin,
                startRadius: 0,
                endRadius: radius
            )
        )
    }

    private func drawStars(in context: GraphicsContext, size: CGSize) {
        for point in Self.points.prefix(33) {
            let diameter = 0.8 + point.depth * 1.5
            let dot = CGRect(
                x: point.x * size.width,
                y: point.y * size.height * 0.58,
                width: diameter,
                height: diameter
            )
            context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.25 + point.depth * 0.47)))
        }
    }

    private func drawClouds(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        guard size.width > 0, size.height > 0 else { return }
        let isPartlyCloudy = theme.kind == .partlyCloudyDay || theme.kind == .partlyCloudyNight
        let opacity = switch theme.kind {
        case .partlyCloudyDay: 0.52
        case .partlyCloudyNight: 0.20
        case .overcastDay, .snow: 0.52
        case .precipitationDay: 0.36
        default: 0.24
        }

        let cloudColor = Color(red: 0.88, green: 0.92, blue: 0.98)
        let shadowColor = Color(red: 0.10, green: 0.15, blue: 0.24)
        for (index, point) in Self.points.prefix(isPartlyCloudy ? 12 : 26).enumerated() {
            let drift = sin(time / (31 + Double(index % 5)) + point.y * 3) * 0.10
            let x = (point.x * 1.45 - 0.23 + drift) * size.width
            let y = (0.01 + point.y * (isPartlyCloudy ? 0.38 : 0.62)) * size.height
            let width = size.width * (0.33 + point.depth * 0.55)
            let height = min(size.height * (0.06 + point.depth * 0.14), width * 0.57)
            let color = index.isMultiple(of: 3) ? shadowColor : cloudColor
            drawVapor(in: context, center: CGPoint(x: x, y: y), width: width, height: height, color: color.opacity(opacity))
        }

        if !isPartlyCloudy {
            drawVapor(
                in: context,
                center: CGPoint(x: size.width * 0.56, y: size.height * 0.62),
                width: size.width * 1.65,
                height: size.height * 0.45,
                color: cloudColor.opacity(opacity * 0.40)
            )
        }
    }

    private func drawVapor(
        in context: GraphicsContext,
        center: CGPoint,
        width: CGFloat,
        height: CGFloat,
        color: Color
    ) {
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.scaleBy(x: width, y: height)
        layer.fill(
            Path(ellipseIn: CGRect(x: -0.5, y: -0.5, width: 1, height: 1)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: color, location: 0),
                    .init(color: color.opacity(0.55), location: 0.42),
                    .init(color: .clear, location: 1),
                ]),
                center: .zero,
                startRadius: 0,
                endRadius: 0.5
            )
        )
    }

    private func drawPrecipitation(in context: GraphicsContext, size: CGSize, time: TimeInterval, snow: Bool) {
        let count = snow ? 40 : 54
        let elapsed = time.truncatingRemainder(dividingBy: 86_400)
        var rain = Path()
        for point in Self.points.prefix(count) {
            let speed = snow ? 0.035 + point.depth * 0.038 : 0.32 + point.depth * 0.26
            let progress = (point.y + elapsed * speed).truncatingRemainder(dividingBy: 1)
            let sway = snow ? sin(elapsed * 0.72 + point.y * 16) * 0.055 : -progress * 0.11
            let x = (point.x + sway) * (size.width + 64) - 32
            let y = progress * (size.height + 40) - 20

            if snow {
                let diameter = 1.3 + point.depth * 3.5
                let flake = CGRect(x: x, y: y, width: diameter, height: diameter)
                context.fill(Path(ellipseIn: flake), with: .color(.white.opacity(0.28 + point.depth * 0.42)))
            } else {
                rain.move(to: CGPoint(x: x, y: y))
                rain.addLine(to: CGPoint(x: x - 2 - 2 * point.depth, y: y + 13 + 12 * point.depth))
            }
        }
        if !snow {
            context.stroke(rain, with: .color(Color(red: 0.73, green: 0.87, blue: 1).opacity(0.31)), lineWidth: 0.8)
        }
    }

    private struct AtmospherePoint: Sendable {
        let x: Double
        let y: Double
        let depth: Double
    }

    /// 고정 시드로 배열을 한 번만 만들고 프레임마다 재사용한다.
    private static let points: [AtmospherePoint] = {
        var seed: UInt32 = 0x59E0_27A1
        func next() -> Double {
            seed = 1_664_525 &* seed &+ 1_013_904_223
            return Double(seed) / Double(UInt32.max)
        }
        return (0..<54).map { _ in AtmospherePoint(x: next(), y: next(), depth: next()) }
    }()
}

private extension WeatherSceneKind {
    var hasMovingAtmosphere: Bool {
        switch self {
        case .clearDay, .clearNight, .neutral:
            false
        default:
            true
        }
    }
}
