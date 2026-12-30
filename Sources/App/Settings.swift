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
                header.frame(height: 30).padding(.top, 32)
                presetBar.padding(.top, 10)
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
                .padding(.top, 8)
                liveFeedbackBar
                    .padding(.top, 10)
                Spacer(minLength: 0)
                footer.frame(height: 40).padding(.bottom, 20)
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
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "Vibe Watch")
                            .font(.system(size: 26, weight: .semibold))
                            .frame(height: 30)
                        Text(verbatim: AppModel.appVersion)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Studio.silver.opacity(0.85))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.08), in: .capsule)
                            .accessibilityIdentifier("app.version")
                    }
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

    private var presetBar: some View {
        let active = model.bindings.matchingPreset()
        return HStack(spacing: 6) {
            Text(lang.text("推荐组合", "Presets", ja: "セット"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Studio.silver.opacity(0.75))
                .padding(.trailing, 2)
            ForEach(ActionPreset.allCases) { preset in
                let selected = active == preset
                Button {
                    model.applyPreset(preset)
                } label: {
                    Text(preset.title(in: lang))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(selected ? Studio.ink : Studio.white.opacity(0.84))
                        .padding(.horizontal, 10)
                        .frame(height: 25)
                        .background(
                            selected ? Studio.blue : Color.white.opacity(0.06),
                            in: .capsule
                        )
                        .overlay {
                            Capsule().stroke(
                                selected ? Color.clear : Color.white.opacity(0.10),
                                lineWidth: 0.7
                            )
                        }
                }
                .buttonStyle(.plain)
                .disabled(model.recording)
                .accessibilityIdentifier("preset." + preset.rawValue)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 28)
    }

    private func shortcutRow(_ action: TapAction) -> some View {
        let on = model.bindings.enabled(action)
        let title = action.title(lang)
        let current = model.bindings[action]
        let matchedPurpose = ActionPurpose.matching(current)
        let effectHint =
            on
            ? (matchedPurpose?.hint(in: lang)
                ?? lang.text("发送自定义按键", "Sends custom shortcut", ja: "設定したキーを送信します"))
            : lang.text("已关闭", "Disabled", ja: "オフになっています")

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(on ? Studio.white : Studio.silver.opacity(0.55))
                        .lineLimit(1)
                    purposeMenu(action, current: current, matched: matchedPurpose, enabled: on && !model.recording)
                }
                Text(effectHint)
                    .font(.system(size: 11))
                    .foregroundStyle(Studio.silver.opacity(on ? 0.72 : 0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            Spacer(minLength: 4)
            VStack(spacing: 2) {
                ShortcutField(
                    label: action.rawValue,
                    value: current,
                    language: lang,
                    enabled: on,
                    recordingAllowed: !model.recording,
                    onRecording: { model.setRecording($0) },
                    onChange: { model.assign($0, to: action) }
                )
                .frame(width: 112, height: 32)
                .help(lang.text("自定义（点击录制按键）", "Custom (click to record keys)", ja: "自分で決める（クリックして録画）"))
                Text(lang.text("自定义", "Custom", ja: "自分で決める"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Studio.silver.opacity(on ? 0.55 : 0.35))
                    .lineLimit(1)
            }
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
        .frame(height: 72)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                feedback.hover = action
            } else if feedback.hover == action {
                feedback.hover = nil
            }
        }
    }

    private func purposeMenu(
        _ action: TapAction,
        current: Shortcut,
        matched: ActionPurpose?,
        enabled: Bool
    ) -> some View {
        Menu {
            ForEach(ActionCategory.allCases, id: \.self) { category in
                Section(category.title(in: lang)) {
                    ForEach(ActionPurpose.purposes(in: category)) { purpose in
                        let owner = model.bindings.owner(of: purpose.shortcut, excluding: action)
                        let keyText = purpose.shortcut.keycaps(in: lang).joined()
                        let itemTitle: String = {
                            let base = "\(purpose.title(in: lang))  (\(keyText))"
                            if let owner {
                                return base + lang.text(
                                    " — 与 \(owner.shortBadge) 互换",
                                    " — swap with \(owner.shortBadge)",
                                    ja: " — \(owner.shortBadge) と入れ替え"
                                )
                            }
                            return base
                        }()
                        Button {
                            model.assignPurpose(purpose, to: action)
                        } label: {
                            if matched == purpose {
                                Label(itemTitle, systemImage: "checkmark")
                            } else {
                                Text(itemTitle)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(matched?.title(in: lang) ?? lang.text("自定义按键", "Custom", ja: "自分で決める"))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Studio.silver.opacity(enabled ? 0.72 : 0.35))
            }
            .foregroundStyle(enabled ? Studio.blue : Studio.silver.opacity(0.45))
            .padding(.horizontal, 8)
            .frame(height: 21)
            .background(Color.white.opacity(enabled ? 0.06 : 0.03), in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.white.opacity(enabled ? 0.12 : 0.06), lineWidth: 0.7)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!enabled)
        .accessibilityIdentifier("purpose." + action.rawValue)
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
                : lang.text(
                    "正在搜索 Vibe Watch…（无需在系统蓝牙设置中配对）",
                    "Scanning for Vibe Watch… (no Bluetooth Settings pairing needed)",
                    ja: "Vibe Watch を検索中…（Mac の Bluetooth 設定の操作は不要）"
                )
        } else {
            dotColor = Color(white: 0.36)
            message = lang.text(
                "无需在蓝牙设置中配对 — 点击「开始」即可自动连接",
                "No Bluetooth Settings needed — press Start to connect",
                ja: "Mac の Bluetooth 設定は不要です。「開始」で自動接続します"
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
