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
            language.text("GPIO 9 · 可用 Fn ×2 启动听写", "GPIO 9 · Great for Fn ×2 dictation", ja: "GPIO 9・Fn×2 音声入力におすすめ")
        case .button1Double:
            language.text("GPIO 9 连按两次", "Double-press GPIO 9", ja: "GPIO 9 を2回押し")
        case .button2Tap:
            language.text("AXP2101 PWR 短按", "AXP2101 PWR short press", ja: "AXP2101 PWR 短押し")
        case .button2Double:
            language.text("AXP2101 PWR 连按两次", "Double-press AXP2101 PWR", ja: "AXP2101 PWR を2回押し")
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
