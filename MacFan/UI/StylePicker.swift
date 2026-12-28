import SwiftUI

/// The four styles, each drawn with the temperature of this Mac right now.
struct StylePicker: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.pixelTheme) private var theme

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
                        PixelRect(8).strokeBorder(isSelected ? theme.ink : theme.track, lineWidth: isSelected ? 4 : 2)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(style.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.ink)
                    Text(style.summary).font(.system(size: 12)).foregroundStyle(theme.label)
                }
                .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        let layout = PanoramaLayout(style: style, size: .strip, height: 96)
        PanoramaPicture(live: nil, trail: thermal.trail, layout: layout)
            .overlay(alignment: .topLeading) {
                TemperatureFigure(celsius: thermal.measuredCPUCelsius, layout: layout, identifier: "preview")
                    .padding(.leading, 16)
                    .padding(.top, layout.figureTop)
            }
            .environment(\.pixelTheme, PixelTheme(style: style, mood: thermal.mood))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
