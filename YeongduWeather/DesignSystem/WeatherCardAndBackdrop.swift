import SwiftUI

extension EnvironmentValues {
    @Entry var weatherCardPinLine: CGFloat? = nil
    @Entry var weatherCardHasSuccessor = true
    @Entry fileprivate var weatherCardFoldMotion: WeatherCardFoldMotion? = nil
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
    @Environment(\.weatherCardPinLine) private var pinLine
    @Environment(\.weatherCardHasSuccessor) private var hasSuccessor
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
        .modifier(WeatherCardSurface(motion: motion, reduceTransparency: reduceTransparency, contrast: contrast))
        .preference(key: WeatherCardTitleBandKey.self, value: motion == nil ? 0 : titleHeight + 2 * padding)
        .modifier(WeatherCardFoldTracking(pinLine: rowMotion == nil ? pinLine : nil, motion: cardMotion,
                                         successorGap: hasSuccessor ? WeatherLayoutTokens.cardSpacing : nil))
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
        .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.72))
    }
}

@Observable
fileprivate final class WeatherCardFoldMotion {
    var fold = WeatherCardFold()
}

private struct WeatherCardTitleBandKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct WeatherCardFoldTracking: ViewModifier {
    let pinLine: CGFloat?
    let motion: WeatherCardFoldMotion
    var successorGap: CGFloat?
    @State private var titleBandHeight: CGFloat = 0

    @ViewBuilder
    func body(content: Content) -> some View {
        if let pinLine {
            let bandHeight = titleBandHeight
            let gap = successorGap
            content
                .onPreferenceChange(WeatherCardTitleBandKey.self) { titleBandHeight = $0 }
                .onGeometryChange(for: WeatherCardFold.self) { geometry in
                    let bounds = geometry.frame(in: .named(WeatherPageScrollSpace.viewport))
                    return WeatherCardFold(bounds: bounds, pinLine: pinLine,
                                           titleBandHeight: bandHeight, successorGap: gap)
                } action: { motion.fold = $0 }
        } else {
            content
        }
    }
}

/// The two card surfaces in a metric row share one measurement and one scroll state.
struct WeatherCardFoldRow: ViewModifier {
    @Environment(\.weatherCardPinLine) private var pinLine
    @Environment(\.weatherCardHasSuccessor) private var hasSuccessor
    @State private var motion = WeatherCardFoldMotion()

    func body(content: Content) -> some View {
        content
            .environment(\.weatherCardFoldMotion, pinLine == nil ? nil : motion)
            .modifier(WeatherCardFoldTracking(pinLine: pinLine, motion: motion,
                                             successorGap: hasSuccessor ? WeatherLayoutTokens.cardSpacing : nil))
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
            let clip = WeatherCardFoldShape(topInset: fold.bodyTopInset(for: bodyStartInset + bodyEndInset),
                                            cornerRadius: 0)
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

private struct WeatherCardFoldShape: Shape {
    let topInset: CGFloat
    var cornerRadius = WeatherLayoutTokens.cardCornerRadius

    func path(in rect: CGRect) -> Path {
        let visibleHeight = rect.height - topInset
        guard visibleHeight > 0 else { return Path() }
        let slice = CGRect(x: rect.minX, y: rect.minY + topInset, width: rect.width, height: visibleHeight)
        let radius = min(cornerRadius, visibleHeight / 2)
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .path(in: slice)
    }
}

private struct WeatherCardSurface: ViewModifier {
    let motion: WeatherCardFoldMotion?
    let reduceTransparency: Bool
    let contrast: ColorSchemeContrast

    func body(content: Content) -> some View {
        let fold = motion?.fold ?? WeatherCardFold()
        let shape = WeatherCardFoldShape(topInset: fold.topInset)
        content
            .clipShape(shape)
            .contentShape(shape)
            .background {
                if reduceTransparency {
                    shape.fill(Color(uiColor: .secondarySystemBackground))
                } else if contrast == .increased {
                    shape.fill(Material.regular)
                } else {
                    Color.clear.anchorPreference(key: WeatherCardWindows.self, value: .bounds) { bounds in
                        fold.opacity > 0 ? [WeatherCardWindow(bounds: bounds, inset: fold.topInset, opacity: fold.opacity)] : []
                    }
                }
            }
            .opacity(fold.opacity)
            .offset(y: fold.surfaceOffset)
            .allowsHitTesting(fold.visibleHeight != 0 && !fold.isBeingCovered)
            .accessibilityHidden(fold.visibleHeight == 0 || fold.isBeingCovered)
    }
}

private struct WeatherCardWindow {
    let bounds: Anchor<CGRect>
    let inset: CGFloat
    let opacity: Double
}

private struct WeatherCardWindows: PreferenceKey {
    static let defaultValue: [WeatherCardWindow] = []
    static func reduce(value: inout [WeatherCardWindow], nextValue: () -> [WeatherCardWindow]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    // Blur the sky before masking. Overlapping cards share one surface and one tint.
    func weatherCardBackdrop(_ sky: WeatherBackdrop) -> some View {
        backgroundPreferenceValue(WeatherCardWindows.self) { windows in
            sky.overlay {
                if !windows.isEmpty {
                    sky.blur(radius: 14)
                        .overlay(Color.white.opacity(0.05))
                        .mask {
                            GeometryReader { proxy in
                                let viewport = CGRect(origin: .zero, size: proxy.size)
                                let visible = windows.compactMap { window -> (Path, Double)? in
                                    let rect = proxy[window.bounds]
                                    guard rect.intersects(viewport) else { return nil }
                                    return (WeatherCardFoldShape(topInset: window.inset).path(in: rect), window.opacity)
                                }
                                Canvas { context, _ in
                                    for (path, opacity) in visible {
                                        context.fill(path, with: .color(.white.opacity(opacity)))
                                    }
                                }
                            }
                        }
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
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
                .background(.ultraThinMaterial, in: Circle())
        }
        #else
        self.buttonStyle(.plain)
        #endif
    }
}
