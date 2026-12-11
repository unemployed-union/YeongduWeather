import SwiftUI

private struct WeatherCardTintKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    @Entry var usesTranslucentWeatherCards = false
    @Entry var weatherCardPinLine: CGFloat? = nil
    @Entry fileprivate var weatherCardFoldMotion: WeatherCardFoldMotion? = nil

    var weatherCardTint: Color? {
        get { self[WeatherCardTintKey.self] }
        set { self[WeatherCardTintKey.self] = newValue }
    }
}

/// 날씨 배경 위에서 대비를 유지하는 반투명 카드.
public struct WeatherCardContainer<Content: View>: View {
    public let systemImage: String
    public let title: String
    public let trailingBadge: String?
    public let showsDivider: Bool
    private let onSelectHeader: (() -> Void)?
    @ViewBuilder public let content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.weatherCardTint) private var tint
    @Environment(\.usesTranslucentWeatherCards) private var usesTranslucentWeatherCards
    @Environment(\.weatherCardPinLine) private var pinLine
    @Environment(\.weatherCardFoldMotion) private var rowMotion
    @State private var cardMotion = WeatherCardFoldMotion()
    @State private var titleHeight: CGFloat = 0

    public init(
        systemImage: String,
        title: String,
        trailingBadge: String? = nil,
        showsDivider: Bool = true,
        onSelectHeader: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.systemImage = systemImage
        self.title = title
        self.trailingBadge = trailingBadge
        self.showsDivider = showsDivider
        self.onSelectHeader = onSelectHeader
        self.content = content
    }

    public var body: some View {
        let motion = pinLine.map { _ in rowMotion ?? cardMotion }
        let padding = WeatherLayoutTokens.cardPadding

        VStack(alignment: .leading, spacing: 10) {
            if let motion {
                headerControl
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { titleHeight = $0 }
                    .modifier(WeatherFoldingCardTitle(motion: motion, titleBandHeight: titleHeight + 2 * padding))
            } else {
                headerControl
            }

            VStack(alignment: .leading, spacing: 10) {
                if showsDivider {
                    Rectangle()
                        .fill(.white.opacity(contrast == .increased ? 0.36 : 0.16))
                        .frame(height: 0.5)
                        .accessibilityHidden(true)
                }
                content()
            }
            .frame(maxWidth: .infinity, maxHeight: rowMotion == nil ? nil : .infinity, alignment: .topLeading)
            .modifier(WeatherFoldingCardBody(motion: motion, bodyEndInset: padding,
                                           bodyStartInset: padding + titleHeight + 10))
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(WeatherCardSurface(motion: motion, reduceTransparency: reduceTransparency, contrast: contrast,
                                     tint: tint, usesTranslucentMaterial: usesTranslucentWeatherCards))
        .modifier(WeatherCardFoldTracking(pinLine: rowMotion == nil ? pinLine : nil, motion: cardMotion))
    }

    @ViewBuilder
    private var headerControl: some View {
        if let onSelectHeader {
            Button(action: onSelectHeader) { header.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("상세 정보 열기")
        } else {
            header
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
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
        .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.86))
    }
}

@Observable
fileprivate final class WeatherCardFoldMotion {
    var fold = WeatherCardFold()
}

private struct WeatherCardFoldTracking: ViewModifier {
    let pinLine: CGFloat?
    let motion: WeatherCardFoldMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if let pinLine {
            content.onGeometryChange(for: WeatherCardFold.self) { geometry in
                let bounds = geometry.frame(in: .named(WeatherPageScrollSpace.viewport))
                return WeatherCardFold(bounds: bounds, pinLine: pinLine)
            } action: { motion.fold = $0 }
        } else {
            content
        }
    }
}

/// The two card surfaces in a metric row share one measurement and one scroll state.
struct WeatherCardFoldRow: ViewModifier {
    @Environment(\.weatherCardPinLine) private var pinLine
    @State private var motion = WeatherCardFoldMotion()

    func body(content: Content) -> some View {
        content
            .environment(\.weatherCardFoldMotion, pinLine == nil ? nil : motion)
            .modifier(WeatherCardFoldTracking(pinLine: pinLine, motion: motion))
    }
}

private struct WeatherFoldingCardTitle: ViewModifier {
    let motion: WeatherCardFoldMotion
    let titleBandHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let fold = motion.fold
        content
            .offset(y: reduceMotion ? fold.topInset : fold.titleOffset(for: titleBandHeight))
            .opacity(fold.titleOpacity(for: titleBandHeight))
    }
}

private struct WeatherFoldingCardBody: ViewModifier {
    let motion: WeatherCardFoldMotion?
    let bodyEndInset: CGFloat
    let bodyStartInset: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if let motion {
            let fold = motion.fold
            let showsBody = fold.showsBody(startInset: bodyStartInset, endInset: bodyEndInset)
            let clip = WeatherCardFoldShape(topInset: fold.topInset, cornerRadius: 0)
            content
                .clipShape(clip)
                .contentShape(clip)
                .allowsHitTesting(showsBody)
                .accessibilityHidden(!showsBody)
        } else {
            content
        }
    }
}

struct WeatherCardFoldFooter: ViewModifier {
    @Environment(\.weatherCardPinLine) private var pinLine
    @State private var motion = WeatherCardFoldMotion()

    func body(content: Content) -> some View {
        content
            .modifier(WeatherFoldingCardBody(motion: pinLine == nil ? nil : motion,
                                           bodyEndInset: 0, bodyStartInset: 0))
            .modifier(WeatherCardFoldTracking(pinLine: pinLine, motion: motion))
    }
}

private struct WeatherCardFoldShape: InsettableShape {
    let topInset: CGFloat
    var cornerRadius = WeatherLayoutTokens.cardCornerRadius
    var borderInset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let visibleHeight = rect.height - topInset
        guard visibleHeight > 2 * borderInset else { return Path() }
        let slice = CGRect(x: rect.minX, y: rect.minY + topInset, width: rect.width, height: visibleHeight)
        let radius = min(cornerRadius, visibleHeight / 2)
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .inset(by: borderInset)
            .path(in: slice)
    }

    func inset(by amount: CGFloat) -> Self {
        var shape = self
        shape.borderInset += amount
        return shape
    }
}

private struct WeatherCardSurface: ViewModifier {
    let motion: WeatherCardFoldMotion?
    let reduceTransparency: Bool
    let contrast: ColorSchemeContrast
    let tint: Color?
    let usesTranslucentMaterial: Bool

    func body(content: Content) -> some View {
        let fold = motion?.fold ?? WeatherCardFold()
        let shape = WeatherCardFoldShape(topInset: fold.topInset)
        content
            .clipShape(shape)
            .contentShape(shape)
            .background {
                if reduceTransparency {
                    shape.fill(Color(red: 0.13, green: 0.20, blue: 0.32))
                } else if usesTranslucentMaterial {
                    shape.fill(.thinMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay {
                            shape.fill((tint ?? Color(red: 0.09, green: 0.17, blue: 0.30))
                                .opacity(contrast == .increased ? 0.50 : 0.23))
                        }
                } else {
                    shape.fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay {
                            shape.fill(tint?.opacity(contrast == .increased ? 0.84 : 0.72)
                                ?? Color(red: 0.09, green: 0.17, blue: 0.30).opacity(contrast == .increased ? 0.54 : 0.34))
                        }
                }
            }
            .overlay {
                shape.strokeBorder(
                    Color.white.opacity(contrast == .increased ? 0.42 : 0.12),
                    lineWidth: contrast == .increased ? 1 : 0.5
                )
                .allowsHitTesting(false)
            }
            .allowsHitTesting(fold.visibleHeight != 0)
            .accessibilityHidden(fold.visibleHeight == 0)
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
                .background(.ultraThinMaterial, in: Circle())
        }
        #else
        self.buttonStyle(.plain)
        #endif
    }
}
