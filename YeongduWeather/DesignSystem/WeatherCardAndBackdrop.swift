import SwiftUI

/// 날씨 상태 및 낮·밤 시간대에 따라 변화하는 정적 대기 배경.
/// 정교한 입자/구름 루프 애니메이션은 Phase 6 범위이므로, 이번 단계에서는 가볍고 대비가 높은 대기 그라디언트와 부드러운 광원만 표현한다.
public struct WeatherBackdrop: View {
    public let theme: WeatherSceneTheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(theme: WeatherSceneTheme) {
        self.theme = theme
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: theme.gradientStops,
                startPoint: .top,
                endPoint: .bottom
            )

            if !reduceTransparency {
                GeometryReader { proxy in
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [theme.ambientAccent.opacity(0.26), .clear],
                                    center: .center,
                                    startRadius: 8,
                                    endRadius: min(proxy.size.width, 420) * 0.62
                                )
                            )
                            .frame(width: min(proxy.size.width, 420), height: min(proxy.size.width, 420))
                            .offset(x: proxy.size.width * 0.22, y: -proxy.size.height * 0.14)

                        if theme.kind != .clearDay && theme.kind != .clearNight {
                            Ellipse()
                                .fill(Color.white.opacity(0.08))
                                .frame(width: proxy.size.width * 0.95, height: 150)
                                .blur(radius: 26)
                                .offset(x: -proxy.size.width * 0.12, y: -proxy.size.height * 0.05)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Apple 날씨 앱 스타일의 반투명 소재 카드 컨테이너.
/// 투명도 줄이기(`accessibilityReduceTransparency`) 및 대비 증가 설정에 맞춰 자동으로 불투명도와 윤곽선을 보강한다.
public struct WeatherCardContainer<Content: View>: View {
    public let systemImage: String
    public let title: String
    public let trailingBadge: String?
    @ViewBuilder public let content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        systemImage: String,
        title: String,
        trailingBadge: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.systemImage = systemImage
        self.title = title
        self.trailingBadge = trailingBadge
        self.content = content
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: WeatherLayoutTokens.cardCornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                if let trailingBadge {
                    Text(trailingBadge)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                }
            }
            .foregroundStyle(.white.opacity(contrast == .increased ? 0.95 : 0.78))

            Divider()
                .overlay(Color.white.opacity(contrast == .increased ? 0.36 : 0.18))

            content()
        }
        .padding(WeatherLayoutTokens.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if reduceTransparency {
                shape.fill(Color(red: 0.13, green: 0.20, blue: 0.32))
            } else {
                shape
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
            }
        }
        .overlay {
            shape.strokeBorder(
                Color.white.opacity(contrast == .increased ? 0.42 : 0.18),
                lineWidth: contrast == .increased ? 1.2 : 0.7
            )
        }
    }
}

/// 하단 내비게이션 바·페이지 캡슐·툴바 버튼에만 선택적으로 Liquid Glass(`iOS 26.0+`)를 적용하고 하위 버전에서는 시스템 반투명 소재로 폴백하는 보조 수정자
public extension View {
    @ViewBuilder
    func adaptiveNavigationGlassCapsule() -> some View {
        #if !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        self.background(.ultraThinMaterial, in: Capsule())
        #endif
    }

    @ViewBuilder
    func adaptiveGlassControlButtonStyle() -> some View {
        #if !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.plain)
        }
        #else
        self.buttonStyle(.plain)
        #endif
    }
}
