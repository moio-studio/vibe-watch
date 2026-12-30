import Foundation
import WatchCore

nonisolated enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case japanese = "ja"
    case chinese = "zh-Hans"

    var id: String { rawValue }
    static let defaultsKey = "appLanguage"

    var displayName: String {
        switch self {
        case .english: "English"
        case .japanese: "日本語"
        case .chinese: "中文"
        }
    }

    static func preferred(_ identifiers: [String] = Locale.preferredLanguages) -> Self {
        for identifier in identifiers {
            switch Locale.Language(identifier: identifier).languageCode?.identifier {
            case "ja": return .japanese
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    func text(_ zh: String, _ en: String, ja: String) -> String {
        switch self {
        case .chinese: zh
        case .english: en
        case .japanese: ja
        }
    }
}

enum WatchStatus: CaseIterable {
    case idle
    case preview
    case recordingShortcut
    case paused
    case disabled
    case bluetoothOff
    case bluetoothUnauthorized
    case scanning
    case connecting
    case connected

    func text(in language: AppLanguage) -> String {
        switch self {
        case .idle:
            language.text("未启动", "Not started", ja: "未開始")
        case .preview:
            language.text("离线预览", "Offline preview", ja: "オフラインプレビュー")
        case .recordingShortcut:
            language.text("录制快捷键中", "Recording shortcut", ja: "ショートカット記録中")
        case .paused:
            language.text("已暂停", "Paused", ja: "一時停止中")
        case .disabled:
            language.text("已关闭", "Off", ja: "オフ")
        case .bluetoothOff:
            language.text("蓝牙已关闭", "Bluetooth is off", ja: "Bluetooth がオフ")
        case .bluetoothUnauthorized:
            language.text("需要蓝牙权限", "Bluetooth permission required", ja: "Bluetooth の権限が必要")
        case .scanning:
            language.text("搜索 Vibe Watch 中", "Scanning for Vibe Watch", ja: "Vibe Watch を検索中")
        case .connecting:
            language.text("连接中", "Connecting", ja: "接続中")
        case .connected:
            language.text("已连接", "Connected", ja: "接続済み")
        }
    }
}

enum LastEvent {
    case none
    case needsAction
    case listening
    case paused
    case invalidShortcut
    case reset
    case previewOnly
    case saved
    case swapped(TapAction)
    case presetApplied(ActionPreset)
    case inputChanged
    case sent(Shortcut)

    func text(in language: AppLanguage) -> String {
        switch self {
        case .none: ""
        case .needsAction: language.text("请先启用按键", "Enable a button first", ja: "先にボタンを有効にしてください")
        case .listening: language.text("等待按键", "Waiting for a press", ja: "ボタン入力を待機中")
        case .paused: language.text("已暂停", "Paused", ja: "一時停止中")
        case .invalidShortcut: language.text("快捷键无效或已占用", "Invalid or duplicate shortcut", ja: "無効または重複したショートカット")
        case .reset: language.text("已恢复默认快捷键", "Shortcuts reset", ja: "デフォルトに戻しました")
        case .previewOnly: language.text("仅本次预览生效", "Preview only", ja: "プレビューのみ反映")
        case .saved: language.text("已保存并同步到手表", "Saved & synced to watch", ja: "保存して Watch に同期しました")
        case .swapped(let other):
            language.text("已与 ", "Swapped with ", ja: "") + other.title(language) + language.text(" 互换", "", ja: " と入れ替えました")
        case .presetApplied(let preset):
            language.text("已切换为：", "Applied preset: ", ja: "セットを適用: ") + preset.title(in: language)
        case .inputChanged: language.text("已忽略：焦点变化或有其他操作", "Skipped: focus changed or busy", ja: "スキップ: フォーカス変更または入力中")
        case .sent(let key):
            language.text("已发送 ", "Sent ", ja: "送信: ") + key.keycaps(in: language).joined()
        }
    }
}

extension TapAction {
    func title(_ language: AppLanguage) -> String {
        switch self {
        case .button1Tap:
            language.text("按键 1 · 单击", "Button 1 · Tap", ja: "ボタン 1・シングル")
        case .button1Double:
            language.text("按键 1 · 双击", "Button 1 · Double", ja: "ボタン 1・ダブル")
        case .button2Tap:
            language.text("按键 2 · 单击", "Button 2 · Tap", ja: "ボタン 2・シングル")
        case .button2Double:
            language.text("按键 2 · 双击", "Button 2 · Double", ja: "ボタン 2・ダブル")
        }
    }

    var hardwareBadge: String {
        switch self {
        case .button1Tap: "BOOT"
        case .button1Double: "BOOT ×2"
        case .button2Tap: "PWR"
        case .button2Double: "PWR ×2"
        }
    }

    var shortBadge: String {
        switch self {
        case .button1Tap: "B1"
        case .button1Double: "B1×2"
        case .button2Tap: "B2"
        case .button2Double: "B2×2"
        }
    }

    func hint(_ language: AppLanguage) -> String {
        switch self {
        case .button1Tap:
            language.text("轻按一次按键 1", "Single-press button 1", ja: "ボタン 1 を 1 回押し")
        case .button1Double:
            language.text("连按两次按键 1", "Double-press button 1", ja: "ボタン 1 を 2 回押し")
        case .button2Tap:
            language.text("轻按一次按键 2", "Single-press button 2", ja: "ボタン 2 を 1 回押し")
        case .button2Double:
            language.text("连按两次按键 2", "Double-press button 2", ja: "ボタン 2 を 2 回押し")
        }
    }
}

enum PressOutcome: Equatable {
    case sent(Shortcut)
    case preview(Shortcut)
    case disabled
    case skipped(FocusBlockReason)

    var wasSent: Bool {
        switch self {
        case .sent, .preview: true
        case .disabled, .skipped: false
        }
    }
}

struct LivePress: Equatable {
    let action: TapAction
    let outcome: PressOutcome
    let timestamp: Date

    var wasSent: Bool { outcome.wasSent }

    func text(in language: AppLanguage) -> String {
        let name = action.title(language)
        switch outcome {
        case .sent(let key):
            return "\(name) → \(key.keycaps(in: language).joined())"
        case .preview(let key):
            return "\(name) → \(key.keycaps(in: language).joined()) · " + language.text("预览", "preview", ja: "プレビュー")
        case .disabled:
            return "\(name) · " + language.text("已停用", "Off", ja: "オフ")
        case .skipped(let reason):
            let detail = switch reason {
            case .selfFocused: language.text("当前窗口为 Vibe Watch", "Vibe Watch is focused", ja: "Vibe Watch が前面")
            case .secureInput: language.text("密码/安全输入中", "Secure input active", ja: "セキュリティ入力中")
            case .modifierHeld: language.text("按住了修饰键", "Modifier key held", ja: "修飾キーを押下中")
            case .accessDenied: language.text("缺少辅助功能权限", "Accessibility needed", ja: "アクセシビリティ未許可")
            case .concurrentInput: language.text("正在键入或点击", "Typing or clicking", ja: "他の入力中")
            case .noFocus, .none: language.text("未检测到聚焦应用", "No focused app", ja: "対象アプリなし")
            }
            return "\(name) · " + language.text("已跳过：", "Skipped: ", ja: "スキップ: ") + detail
        }
    }
}

extension Shortcut {
    /// Displays the purpose label on the watch LCD when matched; otherwise falls back to the key name.
    var watchLabel: String {
        ActionPurpose.matching(self)?.lcdLabel ?? lcdLabel
    }
}

extension ActionCategory {
    func title(in language: AppLanguage) -> String {
        switch self {
        case .voice: language.text("语音", "Voice", ja: "声")
        case .send: language.text("发送", "Send", ja: "送る")
        case .stop: language.text("停止", "Stop", ja: "止める")
        case .edit: language.text("编辑", "Edit", ja: "直す")
        case .move: language.text("移动", "Navigate", ja: "移動")
        case .ai: language.text("AI", "AI", ja: "AI")
        }
    }
}

extension ActionPurpose {
    func title(in language: AppLanguage) -> String {
        switch self {
        case .dictateStandard:
            language.text("语音输入（Mac 标准）", "Dictation (Mac built-in)", ja: "音声入力（Mac 標準）")
        case .voiceSingleFn:
            language.text("语音输入（单按 fn）", "Dictation (single fn)", ja: "音声入力（fn 1回）")
        case .sendReturn:
            language.text("发送 / 确认", "Send / Confirm", ja: "送信・決定")
        case .sendCommandReturn:
            language.text("发送（⌘Return 应用）", "Send (⌘Return apps)", ja: "送信（⌘Return）")
        case .newLine:
            language.text("仅换行", "New line only", ja: "改行だけ")
        case .stopEscape:
            language.text("停止 / 关闭", "Stop / Dismiss", ja: "停止・閉じる")
        case .interruptTerminal:
            language.text("中断运行（终端）", "Interrupt (Terminal)", ja: "実行を中断")
        case .undo:
            language.text("撤销", "Undo", ja: "取り消す")
        case .paste:
            language.text("粘贴", "Paste", ja: "貼り付け")
        case .switchApp:
            language.text("切换回上一应用", "Switch previous app", ja: "前のアプリに戻る")
        case .nextItem:
            language.text("下一个", "Next", ja: "次へ")
        case .previousItem:
            language.text("上一个", "Previous", ja: "前へ")
        case .toggleAIMode:
            language.text("切换模式（Claude Code）", "Switch mode (Claude Code)", ja: "モード切替（Claude）")
        }
    }

    func hint(in language: AppLanguage) -> String {
        switch self {
        case .dictateStandard:
            language.text("开始或停止 macOS 听写", "Starts or stops macOS Dictation", ja: "Mac 標準の音声入力を開始・停止")
        case .voiceSingleFn:
            language.text("触发单按 fn 启动的语音应用", "Triggers single-fn voice apps", ja: "fn 1回で始まる音声入力アプリ用")
        case .sendReturn:
            language.text("提交消息或确认操作", "Sends a message or confirms", ja: "入力を送信・決定します")
        case .sendCommandReturn:
            language.text("在需要 ⌘Return 的应用中发送", "Sends in ⌘Return apps", ja: "⌘Return で送信するアプリ用")
        case .newLine:
            language.text("不发送，仅插入换行", "Inserts a newline without sending", ja: "送信せずに改行します")
        case .stopEscape:
            language.text("停止生成或关闭当前浮层", "Cancels output or closes overlays", ja: "処理の停止やダイアログを閉じます")
        case .interruptTerminal:
            language.text("中断终端中正在运行的命令", "Stops a running terminal command", ja: "ターミナルの実行を中断します")
        case .undo:
            language.text("撤销上一步编辑操作", "Undoes the last edit", ja: "直前の操作を取り消します")
        case .paste:
            language.text("粘贴剪贴板内容", "Pastes clipboard contents", ja: "コピーした内容を貼り付けます")
        case .switchApp:
            language.text("切换到上一个使用的应用", "Switches to the previous app", ja: "直前のアプリへ切り替えます")
        case .nextItem:
            language.text("翻到下一页或下一项", "Moves to the next slide or item", ja: "次のページ・項目へ進みます")
        case .previousItem:
            language.text("返回上一页或上一项", "Moves to the previous slide or item", ja: "前のページ・項目へ戻ります")
        case .toggleAIMode:
            language.text("切换 Claude Code 的工作模式", "Cycles Claude Code mode", ja: "Claude Code のモードを切替")
        }
    }
}

extension ActionPreset {
    func title(in language: AppLanguage) -> String {
        switch self {
        case .voiceInput:
            language.text("语音输入", "Voice", ja: "声で入力")
        case .aiAgent:
            language.text("AI 助手", "AI Agent", ja: "AI エージェント")
        case .slides:
            language.text("演示翻页", "Slides", ja: "スライド")
        }
    }
}
