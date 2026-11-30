import SwiftUI

private struct WeatherCardTintKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    @Entry var usesTranslucentWeatherCards = false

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
        let shape = RoundedRectangle(cornerRadius: WeatherLayoutTokens.cardCornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            if let onSelectHeader {
                Button(action: onSelectHeader) {
                    header.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("상세 정보 열기")
            } else {
                header
            }

            if showsDivider {
                Rectangle()
                    .fill(.white.opacity(contrast == .increased ? 0.36 : 0.16))
                    .frame(height: 0.5)
                    .accessibilityHidden(true)
            }

            content()
        }
        .padding(WeatherLayoutTokens.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if reduceTransparency {
                shape.fill(Color(red: 0.13, green: 0.20, blue: 0.32))
            } else if usesTranslucentWeatherCards {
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
