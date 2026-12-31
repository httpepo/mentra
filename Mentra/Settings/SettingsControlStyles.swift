import SwiftUI

struct SettingsButtonStyle: ButtonStyle {
    var isProminent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        configuration.label
            .foregroundStyle(isProminent ? SettingsPalette.onChosen : SettingsPalette.text)
            .padding(.horizontal, 12)
            .frame(minHeight: 24)
            .background(isProminent ? Color.accentColor : SettingsPalette.button, in: shape)
            .overlay(SettingsPalette.text.opacity(configuration.isPressed ? 0.15 : 0), in: shape)
            .contentShape([.interaction, .focusEffect], shape)
            .opacity(isEnabled ? 1 : 0.5)
    }
}

struct SettingsGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.content
            .padding(5)
            .settingsGroupBackground()
    }
}

struct SettingsLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.foregroundStyle(SettingsPalette.text)
        }
    }
}

extension View {
    func settingsLinkStyle() -> some View {
        font(.body)
            .foregroundStyle(SettingsPalette.symbol)
            .underline()
            .buttonStyle(.plain)
    }

    func settingsGroupBackground() -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return background(SettingsPalette.group, in: shape)
            .overlay { shape.strokeBorder(SettingsPalette.groupEdge) }
    }
}
