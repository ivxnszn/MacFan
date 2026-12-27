import SwiftUI

/// The four styles, each drawn with the temperature of this Mac right now.
struct StylePicker: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow { card(.horizon); card(.paper) }
            GridRow { card(.pocket); card(.lines) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-style")
    }

    private func card(_ style: AppStyle) -> some View {
        let isSelected = settings.style == style
        return Button { settings.style = style } label: {
            VStack(alignment: .leading, spacing: 8) {
                StylePreview(style: style)
                    .frame(maxWidth: .infinity)
                    .frame(height: 96)
                    .clipShape(PixelRect(8))
                    .overlay {
                        PixelRect(8).strokeBorder(isSelected ? Color.macFanPrimary : .macFanStroke, lineWidth: isSelected ? 4 : 2)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(style.title).macFanHeadline().foregroundStyle(Color.macFanPrimary)
                    Text(style.summary).macFanCaption().foregroundStyle(Color.macFanSecondary)
                }
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MacFanPressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title)
        .accessibilityHint(style.summary)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("settings-style-\(style.rawValue)")
    }
}

private struct StylePreview: View {
    @Environment(ThermalLiveState.self) private var thermal
    let style: AppStyle

    var body: some View {
        let theme = PixelTheme(style: style, mood: thermal.mood)
        Group {
            switch style {
            case .horizon:
                PixelSceneView(HorizonScene.self, state: scene, pixel: 2)
                    .overlay(alignment: .topLeading) {
                        HeroTemperature(face: .jersey25, size: 61.5, identifier: "preview")
                            .padding(.leading, 14)
                            .padding(.top, 14)
                    }
            case .paper:
                VStack(alignment: .leading, spacing: 0) {
                    HeroTemperature(face: .geist, size: 65.8, tracking: -2, identifier: "preview")
                        .padding(.leading, 14)
                        .padding(.top, 14)
                    Spacer(minLength: 0)
                    DotField(cell: 4, gap: 1, rows: 5)
                        // Wider than the card, which cuts it at both ends.
                        .frame(maxWidth: 0, alignment: .center)
                        .frame(maxWidth: .infinity)
                }
            case .pocket:
                DotMatrixTemperature(cell: 8, identifier: "preview")
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.ground)
                    .padding(6)
                    .background(theme.ink)
                    .padding(6)
                    .background(Color(hex: StylePalette.pocketCase.ground))
            case .lines:
                HStack(alignment: .top, spacing: 12) {
                    HeroTemperature(face: .geist, size: 52.6, tracking: -2, tintsFigures: true, identifier: "preview")
                    VStack(spacing: 8) {
                        ForEach(0..<4) { line in
                            VitalStrip(line: line)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.ground)
        .environment(\.pixelTheme, theme)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var scene: HorizonScene.State {
        .init(mood: thermal.mood, celsius: thermal.measuredCPUCelsius, ridge: thermal.temperatureColumns(60), farRidge: thermal.fanColumns(60))
    }
}
