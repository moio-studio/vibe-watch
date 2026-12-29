import SwiftUI

enum Studio {
    static let size = CGSize(width: 860, height: 520)
    static let stageWidth: CGFloat = 320
    static let panel = Color(red: 0.078, green: 0.082, blue: 0.090)
    static let ink = Color(red: 0.043, green: 0.047, blue: 0.055)
    static let rule = Color(red: 0.188, green: 0.196, blue: 0.216)
    static let white = Color(red: 0.961, green: 0.965, blue: 0.973)
    static let silver = Color(red: 0.639, green: 0.655, blue: 0.682)
    static let blue = Color(red: 0.486, green: 0.788, blue: 1)
    static let green = Color(red: 0.451, green: 0.851, blue: 0.60)
    static let amber = Color(red: 1, green: 0.706, blue: 0.455)
}

struct LanguageSwitch: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppLanguage.allCases) { language in
                let selected = language == model.language
                Button {
                    model.setLanguage(language)
                } label: {
                    Text(verbatim: language.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selected ? Studio.white : Studio.silver)
                        .frame(width: language == .english ? 56 : (language == .japanese ? 52 : 44), height: 24)
                        .background(selected ? Color(white: 0.21) : .clear, in: .rect(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("language." + language.id)
            }
        }
        .padding(3)
        .background(Color(white: 0.04), in: .rect(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.language.text("界面语言", "Language", ja: "表示言語"))
    }
}

struct KeySwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? Studio.blue : Color(white: 0.35))
                .frame(width: 34, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? Studio.ink : Studio.white)
                        .frame(width: 16, height: 16)
                        .padding(2)
                }
                .frame(height: 36)
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.55)
                .animation(reduced ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

struct ActionStyle: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(secondary ? Studio.white : Studio.ink)
            .frame(width: 142, height: 40)
            .background(secondary ? Studio.rule : Studio.white, in: .rect(cornerRadius: 11))
            .contentShape(.rect(cornerRadius: 11))
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.74 : 1)
    }
}
