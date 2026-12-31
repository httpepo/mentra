import SwiftUI

struct SettingsGlow: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            for light in colorScheme == .dark ? Light.brasa : Light.mare {
                var context = context
                context.translateBy(x: light.center.x * size.width, y: light.center.y * size.height)
                context.scaleBy(x: light.radii.width * size.width, y: light.radii.height * size.height)
                context.fill(Path(CGRect(x: -1, y: -1, width: 2, height: 2)),
                             with: .radialGradient(light.gradient, center: .zero, startRadius: 0, endRadius: 1))
            }
        }
        .accessibilityHidden(true)
    }
}

struct SettingsCoverGlow: View {
    let alignment: Alignment

    var body: some View {
        SettingsGlow()
            .frame(width: SettingsView.size.width, height: 190)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: alignment)
            .clipped()
    }
}

private struct Light {
    let color: Color
    let opacity: Double
    let center: UnitPoint
    let radii: CGSize
    var core = 0.0

    static let mare = [
        Light(color: SettingsPalette.rosy, opacity: 0.9, center: UnitPoint(x: 0.52, y: 1.04), radii: CGSize(width: 1.2, height: 1.04)),
        Light(color: SettingsPalette.berry, opacity: 0.92, center: UnitPoint(x: 0.96, y: 1.11), radii: CGSize(width: 0.84, height: 0.8)),
        Light(color: SettingsPalette.berry, opacity: 0.95, center: UnitPoint(x: 0.08, y: 1.1), radii: CGSize(width: 0.9, height: 0.86)),
        Light(color: SettingsPalette.burgundy, opacity: 0.9, center: UnitPoint(x: 0.54, y: 1.12), radii: CGSize(width: 0.6, height: 0.34)),
        Light(color: SettingsPalette.burgundy, opacity: 1, center: UnitPoint(x: 1, y: 1.13), radii: CGSize(width: 0.58, height: 0.56), core: 0.18),
        Light(color: SettingsPalette.burgundy, opacity: 1, center: UnitPoint(x: 0.04, y: 1.12), radii: CGSize(width: 0.62, height: 0.62), core: 0.18),
    ]

    static let brasa = [
        Light(color: SettingsPalette.burgundy, opacity: 1, center: UnitPoint(x: 0.76, y: 1.1), radii: CGSize(width: 1.36, height: 1.06)),
        Light(color: SettingsPalette.berry, opacity: 0.92, center: UnitPoint(x: 0.2, y: 1.12), radii: CGSize(width: 1, height: 0.8)),
        Light(color: SettingsPalette.rosy, opacity: 0.95, center: UnitPoint(x: 0.24, y: 1.12), radii: CGSize(width: 0.62, height: 0.46)),
    ]

    var gradient: Gradient {
        Gradient(stops: stride(from: 0, through: 1, by: 0.125).map { distance in
            let falloff = 1 - distance * distance * (3 - 2 * distance)
            return Gradient.Stop(color: color.opacity(opacity * falloff), location: core + (1 - core) * distance)
        })
    }
}
