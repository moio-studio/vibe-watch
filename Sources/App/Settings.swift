import SwiftUI
import WatchCore

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @StateObject private var feedback: WatchFeedback
    @State private var showingDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(model: AppModel, feedback: WatchFeedback? = nil) {
        self.model = model
        _feedback = StateObject(wrappedValue: feedback ?? WatchFeedback())
    }

    private var lang: AppLanguage { model.language }
    private var enabled: [TapAction] { TapAction.allCases.filter(model.bindings.enabled) }

    var body: some View {
        HStack(spacing: 0) {
            stage
            VStack(spacing: 0) {
                header.frame(height: 32).padding(.top, 44)
                VStack(spacing: 0) {
                    ForEach(TapAction.allCases, id: \.self) { action in
                        shortcutRow(action)
                            .overlay(alignment: .bottom) {
                                if action != TapAction.allCases.last {
                                    Rectangle().fill(Studio.rule).frame(height: 1)
                                }
                            }
                    }
                }
                .padding(.top, 16)
                liveFeedbackBar
                    .padding(.top, 14)
                Spacer(minLength: 0)
                footer.frame(height: 40).padding(.bottom, 24)
            }
            .padding(.horizontal, 30)
        }
        .frame(width: Studio.size.width, height: Studio.size.height)
        .background(Studio.panel)
        .foregroundStyle(Studio.white)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.detectCount) {
            guard let action = model.lastTrigger else { return }
            feedback.flash(action, ok: model.lastSent, reduced: reduced)
        }
        .onChange(of: model.bindings) { feedback.stop() }
        .onChange(of: model.recording) { feedback.stop() }
        .onDisappear { feedback.stop() }
    }

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            RadialGradient(
                colors: [
                    Color(red: 0.17, green: 0.20, blue: 0.24),
                    Color(red: 0.09, green: 0.10, blue: 0.12),
                    Studio.ink,
                ],
                center: UnitPoint(x: 0.48, y: 0.56),
                startRadius: 0,
                endRadius: 310
            )
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Vibe Watch")
                        .font(.system(size: 26, weight: .semibold))
                        .frame(height: 30)
                    let info = model.summary
                    Button {
                        showingDetails = true
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(statusColor(info.color)).frame(width: 7, height: 7)
                            Text(info.text).lineLimit(1).minimumScaleFactor(0.9)
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(white: 0.78))
                        .frame(height: 20)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("device.status")
                    .help(lang.text("查看设备、BLE 与权限", "Show device, BLE and permissions", ja: "デバイス・BLE・権限を表示"))
                }
                .padding(.leading, 28)
                .padding(.top, 44)

                Spacer(minLength: 10)

                WatchMockupView(model: model, feedback: feedback) { action in
                    handleMockupTap(action)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 26)
            }
        }
        .frame(width: Studio.stageWidth, height: Studio.size.height)
    }

    private func statusColor(_ token: AppModel.ColorToken) -> Color {
        switch token {
        case .green: Studio.green
        case .blue: Studio.blue
        case .amber: Studio.amber
        case .gray: Color(white: 0.46)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(lang.text("快捷键", "Shortcuts", ja: "ショートカット"))
                .font(.system(size: 22, weight: .semibold))
            Button {
                model.reset()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Studio.silver)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.recording)
            .accessibilityIdentifier("shortcuts.reset")
            .accessibilityLabel(lang.text("恢复默认快捷键", "Reset shortcuts", ja: "デフォルトに戻す"))
            .help(lang.text("恢复默认快捷键", "Reset shortcuts", ja: "デフォルトに戻す"))
            Spacer(minLength: 0)
            LanguageSwitch(model: model)
        }
    }

    private func shortcutRow(_ action: TapAction) -> some View {
        let on = model.bindings.enabled(action)
        let title = action.title(lang)
        let current = model.bindings[action]
        let isFnSingle = current == .fnSingle
        let isFnDouble = current == .fnDouble

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(on ? Studio.white : Studio.silver.opacity(0.6))
                    Text(verbatim: action.hardwareBadge)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Studio.silver.opacity(0.85))
                        .padding(.horizontal, 6)
                        .frame(height: 17)
                        .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 4))
                }
                HStack(spacing: 5) {
                    quickFnChip(
                        label: "fn",
                        selected: isFnSingle,
                        enabled: on && !model.recording
                    ) {
                        _ = model.assign(.fnSingle, to: action)
                    }
                    quickFnChip(
                        label: "fn ×2",
                        selected: isFnDouble,
                        enabled: on && !model.recording
                    ) {
                        _ = model.assign(.fnDouble, to: action)
                    }
                    Text(action.hint(lang))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Studio.silver.opacity(0.62))
                        .lineLimit(1)
                        .padding(.leading, 4)
                }
            }
            Spacer(minLength: 6)
            ShortcutField(
                label: action.rawValue,
                value: current,
                language: lang,
                enabled: on,
                recordingAllowed: !model.recording,
                onRecording: { model.setRecording($0) },
                onChange: { model.assign($0, to: action) }
            )
            .frame(width: 126, height: 34)
            Toggle(
                title,
                isOn: Binding(
                    get: { on },
                    set: { model.setEnabled($0, for: action) }
                )
            )
            .toggleStyle(KeySwitch())
            .frame(width: 40, alignment: .trailing)
            .disabled(model.recording)
            .accessibilityIdentifier("enabled." + action.rawValue)
        }
        .frame(height: 76)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                feedback.hover = action
            } else if feedback.hover == action {
                feedback.hover = nil
            }
        }
    }

    private func quickFnChip(
        label: String,
        selected: Bool,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(verbatim: label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(selected ? Studio.ink : Studio.silver.opacity(enabled ? 0.9 : 0.45))
                .padding(.horizontal, 7)
                .frame(height: 18)
                .background(
                    selected ? Studio.blue : Color.white.opacity(0.05),
                    in: .rect(cornerRadius: 4.5)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 4.5)
                        .stroke(selected ? Color.clear : Color.white.opacity(0.10), lineWidth: 0.7)
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var liveFeedbackBar: some View {
        let dotColor: Color
        let message: String
        if let press = model.lastPress {
            dotColor = press.wasSent ? Studio.green : Studio.amber
            message = press.text(in: lang)
        } else if model.preview {
            dotColor = Studio.blue.opacity(0.75)
            message = lang.text(
                "点按左侧手表按键或点击演示预览反馈",
                "Click a watch button or Play demo to test",
                ja: "左のWatchボタンまたはデモ再生で動作確認"
            )
        } else if model.running {
            dotColor = model.connected ? Studio.green : Studio.blue
            message =
                model.connected
                ? lang.text("已连接，等待按键…", "Connected — waiting for a button press…", ja: "接続済み・ボタン入力を待機中…")
                : lang.text("正在搜索附近的 Vibe Watch…", "Scanning for nearby Vibe Watch…", ja: "近くの Vibe Watch を検索中…")
        } else {
            dotColor = Color(white: 0.36)
            message = lang.text(
                "开始监听后，此处显示最近一次按键",
                "Start listening to see live button presses",
                ja: "開始すると直前の入力をここに表示します"
            )
        }
        return HStack(spacing: 8) {
            Circle().fill(dotColor).frame(width: 6, height: 6)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(model.lastPress != nil ? Studio.white.opacity(0.92) : Studio.silver.opacity(0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Color.white.opacity(0.04), in: .rect(cornerRadius: 8))
        .accessibilityIdentifier("live.feedback")
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                showingDetails = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "info.circle").font(.system(size: 15))
                    Text(lang.text("设备与权限", "Device and access", ja: "デバイスと権限"))
                        .font(.system(size: 13))
                        .lineLimit(1)
                }
                .foregroundStyle(Color(white: 0.74))
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("device.details")
            .popover(isPresented: $showingDetails, arrowEdge: .top) {
                DeviceDetails(model: model)
            }
            Spacer(minLength: 0)
            Button(action: mainAction) {
                HStack(spacing: 7) {
                    if model.preview {
                        Image(systemName: feedback.demonstrating ? "stop.fill" : "play.fill")
                            .font(.system(size: 12))
                    }
                    Text(actionTitle)
                }
            }
            .buttonStyle(ActionStyle(secondary: model.running || feedback.demonstrating))
            .disabled(model.recording || enabled.isEmpty)
            .accessibilityIdentifier("controls.primary")
        }
    }

    private var actionTitle: String {
        if model.preview {
            return feedback.demonstrating
                ? lang.text("停止演示", "Stop demo", ja: "デモ停止")
                : lang.text("按键演示", "Play demo", ja: "デモ再生")
        }
        if model.running { return lang.text("暂停监听", "Pause", ja: "一時停止") }
        if !model.permitted { return lang.text("允许访问…", "Allow access…", ja: "アクセスを許可…") }
        return lang.text("开始监听", "Start listening", ja: "開始")
    }

    private func handleMockupTap(_ action: TapAction) {
        if model.preview {
            model.simulatePreviewPress(action)
        } else {
            feedback.flash(action, ok: model.bindings.enabled(action), reduced: reduced)
        }
    }

    private func mainAction() {
        if model.preview {
            if feedback.demonstrating {
                feedback.stop()
            } else {
                feedback.playDemo(enabled, reduced: reduced) { action in
                    model.simulatePreviewPress(action)
                }
            }
        } else if !model.running && !model.permitted {
            model.requestAccess()
        } else {
            model.toggle()
        }
    }
}
