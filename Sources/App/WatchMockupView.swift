import Combine
import SwiftUI
import WatchCore

@MainActor
final class WatchFeedback: ObservableObject {
    @Published var hover: TapAction?
    @Published private(set) var activeFlash: TapAction?
    @Published private(set) var flashOk = true
    @Published private(set) var demonstrating = false

    private var flashTask: Task<Void, Never>?
    private var demoTask: Task<Void, Never>?

    func flash(_ action: TapAction, ok: Bool = true, reduced: Bool = false) {
        flashTask?.cancel()
        activeFlash = action
        flashOk = ok
        let duration: UInt64 = reduced ? 280_000_000 : 420_000_000
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: duration)
            guard !Task.isCancelled else { return }
            self?.activeFlash = nil
        }
    }

    func playDemo(
        _ actions: [TapAction],
        reduced: Bool,
        onStep: @escaping (TapAction) -> Void
    ) {
        stop()
        guard !actions.isEmpty else { return }
        demonstrating = true
        demoTask = Task { [weak self] in
            for action in actions {
                guard let self, !Task.isCancelled else { return }
                onStep(action)
                self.flash(action, ok: true, reduced: reduced)
                try? await Task.sleep(nanoseconds: 720_000_000)
            }
            self?.demonstrating = false
        }
    }

    func stop() {
        flashTask?.cancel()
        demoTask?.cancel()
        flashTask = nil
        demoTask = nil
        activeFlash = nil
        demonstrating = false
    }
}

/// Interactive ESP32-C6-Touch-AMOLED-1.8 mockup mirroring live shortcut legends and press flashes.
struct WatchMockupView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var feedback: WatchFeedback
    let onTapButton: (TapAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced

    private var lang: AppLanguage { model.language }
    private var activeFlash: TapAction? { feedback.activeFlash }
    private var isBtn1Highlighted: Bool {
        activeFlash?.buttonNumber == 1 || feedback.hover?.buttonNumber == 1
    }
    private var isBtn2Highlighted: Bool {
        activeFlash?.buttonNumber == 2 || feedback.hover?.buttonNumber == 2
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                // Soft ambient glow behind the AMOLED watch case
                RadialGradient(
                    colors: [
                        glowColor.opacity(activeFlash != nil ? 0.28 : 0.14),
                        glowColor.opacity(0.0),
                    ],
                    center: .center,
                    startRadius: 20,
                    endRadius: 150
                )
                .frame(width: 280, height: 280)
                .animation(reduced ? nil : .easeOut(duration: 0.22), value: activeFlash)

                // Hardware case + side buttons (BOOT & PWR)
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 38, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.26), Color(white: 0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 198, height: 240)
                        .overlay {
                            RoundedRectangle(cornerRadius: 37, style: .continuous)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1)
                        }
                        .overlay {
                            // Inner AMOLED Glass
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .fill(Color.black)
                                .frame(width: 180, height: 222)
                                .overlay {
                                    lcdScreen
                                        .padding(11)
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                                        .stroke(Color.white.opacity(0.06), lineWidth: 0.8)
                                }
                        }
                        .shadow(color: .black.opacity(0.55), radius: 22, y: 12)

                    // Right-side physical buttons matching Waveshare ESP32-C6-Touch-AMOLED-1.8
                    VStack(spacing: 28) {
                        sideButton(
                            buttonNumber: 1,
                            label: "BOOT",
                            active: activeFlash?.buttonNumber == 1,
                            hovered: feedback.hover?.buttonNumber == 1,
                            height: 44
                        ) {
                            onTapButton(.button1Tap)
                        }
                        sideButton(
                            buttonNumber: 2,
                            label: "PWR",
                            active: activeFlash?.buttonNumber == 2,
                            hovered: feedback.hover?.buttonNumber == 2,
                            height: 36
                        ) {
                            onTapButton(.button2Tap)
                        }
                    }
                    .offset(x: -1, y: -4)
                }
                .padding(.leading, 7)
            }
            .frame(height: 256)

            // Quick interactive gesture triggers for offline preview & testing
            HStack(spacing: 6) {
                ForEach(TapAction.allCases, id: \.self) { action in
                    let isFlashing = activeFlash == action
                    let enabled = model.bindings.enabled(action)
                    Button {
                        onTapButton(action)
                    } label: {
                        Text(verbatim: action.shortBadge)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(
                                isFlashing ? Studio.ink : (enabled ? Studio.white.opacity(0.86) : Studio.silver.opacity(0.45))
                            )
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(
                                isFlashing
                                    ? (feedback.flashOk ? Studio.blue : Studio.amber)
                                    : Color.white.opacity(feedback.hover == action ? 0.14 : 0.06),
                                in: .capsule
                            )
                            .overlay {
                                Capsule().stroke(
                                    Color.white.opacity(isFlashing ? 0 : 0.09), lineWidth: 0.8)
                            }
                    }
                    .buttonStyle(.plain)
                    .help(action.title(lang))
                    .accessibilityIdentifier("preview." + action.rawValue)
                    .onHover { inside in
                        if inside {
                            feedback.hover = action
                        } else if feedback.hover == action {
                            feedback.hover = nil
                        }
                    }
                }
            }

            Text(
                model.preview
                    ? lang.text("点击屏幕或侧键预览反馈", "Click screen or side buttons to test", ja: "画面や側面ボタンで反応を確認")
                    : lang.text("屏幕与实体 ESP32-C6 实时同步", "Mirrors live ESP32-C6 AMOLED legends", ja: "実機 ESP32-C6 AMOLED と同期")
            )
            .font(.system(size: 11))
            .foregroundStyle(Studio.silver.opacity(0.75))
            .multilineTextAlignment(.center)
        }
    }

    private var glowColor: Color {
        if activeFlash != nil {
            return feedback.flashOk ? Studio.blue : Studio.amber
        }
        return model.connected ? Studio.green : Studio.blue
    }

    private var lcdScreen: some View {
        VStack(spacing: 7) {
            // Top bar
            HStack(spacing: 5) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 5, height: 5)
                Text(verbatim: "VIBE WATCH")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Studio.white.opacity(0.92))
                Spacer(minLength: 2)
                if let battery = model.batteryPercent {
                    Text(verbatim: "\(battery)%")
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Studio.blue)
                } else {
                    Text(verbatim: model.watchLegendStatus)
                        .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Studio.silver)
                }
            }
            .padding(.horizontal, 2)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 0.7)

            lcdCard(
                buttonNumber: 1,
                hwLabel: "BOOT",
                tapAction: .button1Tap,
                doubleAction: .button1Double,
                highlighted: isBtn1Highlighted
            )

            lcdCard(
                buttonNumber: 2,
                hwLabel: "PWR",
                tapAction: .button2Tap,
                doubleAction: .button2Double,
                highlighted: isBtn2Highlighted
            )

            // Bottom live ticker
            HStack(spacing: 4) {
                Circle()
                    .fill(activeFlash != nil ? (feedback.flashOk ? Studio.green : Studio.amber) : Color(white: 0.35))
                    .frame(width: 4, height: 4)
                Text(verbatim: footerText)
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(activeFlash != nil ? Studio.white : Studio.silver.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 3)
            .padding(.top, 1)
        }
    }

    private func lcdCard(
        buttonNumber: Int,
        hwLabel: String,
        tapAction: TapAction,
        doubleAction: TapAction,
        highlighted: Bool
    ) -> some View {
        let flashThis = activeFlash?.buttonNumber == buttonNumber
        let flashIsDouble = flashThis && (activeFlash?.isDouble == true)
        let accent = flashThis ? (feedback.flashOk ? Studio.green : Studio.amber) : Studio.blue
        let tapEnabled = model.bindings.enabled(tapAction)
        let dblEnabled = model.bindings.enabled(doubleAction)
        let tapShortcut = model.bindings[tapAction]
        let dblShortcut = model.bindings[doubleAction]
        let tapPurpose = ActionPurpose.matching(tapShortcut)
        let tapText = tapEnabled ? tapShortcut.watchLabel : "Off"
        let dblText = dblEnabled ? dblShortcut.watchLabel : "Off"

        return Button {
            onTapButton(tapAction)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 0) {
                    Text(verbatim: "BTN \(buttonNumber) / \(hwLabel)")
                        .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(flashThis ? accent : Studio.silver.opacity(0.8))
                    Spacer()
                    if flashThis {
                        Text(verbatim: flashIsDouble ? "2x" : "TAP")
                            .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(verbatim: tapText)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(tapEnabled ? Studio.white : Studio.silver.opacity(0.45))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if tapEnabled, tapPurpose != nil {
                        Text(verbatim: tapShortcut.lcdLabel)
                            .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Studio.silver.opacity(0.62))
                            .lineLimit(1)
                    }
                }
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 0.6)
                    .padding(.vertical, 1)
                HStack(spacing: 4) {
                    Text(verbatim: "2x:")
                        .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Studio.silver.opacity(0.58))
                    Text(verbatim: dblText)
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(
                            flashIsDouble ? accent : (dblEnabled ? Studio.silver : Studio.silver.opacity(0.4))
                        )
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                flashThis
                    ? accent.opacity(0.20)
                    : (highlighted ? Color.white.opacity(0.11) : Color(red: 0.08, green: 0.09, blue: 0.11)),
                in: .rect(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        flashThis ? accent.opacity(0.95) : Color.white.opacity(highlighted ? 0.24 : 0.09),
                        lineWidth: flashThis ? 1.3 : 0.8
                    )
            }
            .animation(reduced ? nil : .easeOut(duration: 0.14), value: flashThis)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                feedback.hover = tapAction
            } else if feedback.hover == tapAction {
                feedback.hover = nil
            }
        }
    }

    private func sideButton(
        buttonNumber: Int,
        label: String,
        active: Bool,
        hovered: Bool,
        height: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(active ? Studio.blue : Color(white: hovered ? 0.52 : 0.36))
                .frame(width: 6, height: height)
                .overlay {
                    RoundedRectangle(cornerRadius: 2.5)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.6)
                }
                .offset(x: active ? -1.5 : 0)
                .animation(reduced ? nil : .easeOut(duration: 0.10), value: active)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var statusDotColor: Color {
        if model.preview { return Studio.blue }
        switch model.watchState {
        case .connected: return Studio.green
        case .scanning, .connecting: return Studio.blue
        case .bluetoothOff, .bluetoothUnauthorized: return Studio.amber
        default: return Color(white: 0.4)
        }
    }

    private var footerText: String {
        if let activeFlash {
            let prefix = feedback.flashOk ? "Sent" : "Skip"
            return "\(prefix) BTN\(activeFlash.buttonNumber)\(activeFlash.isDouble ? " x2" : "")"
        }
        if model.preview { return "Preview ready" }
        return model.connected ? "Connected" : "Waiting for BLE"
    }
}
