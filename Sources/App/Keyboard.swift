import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox
import OSLog
import WatchCore

let watchLog = Logger(subsystem: "studio.moio.vibewatch", category: "WatchButton")

extension Shortcut {
    func keycaps(in language: AppLanguage) -> [String] {
        if standalone != nil {
            if key == 63 { return [doubleTap ? "fn ×2" : "fn"] }
            let side =
                [54, 60, 61, 62].contains(key)
                ? language.text("右", "Right", ja: "右") : language.text("左", "Left", ja: "左")
            let symbol =
                switch key {
                case 54, 55: "⌘"
                case 56, 60: "⇧"
                case 58, 61: "⌥"
                default: "⌃"
                }
            return [side + " " + symbol]
        }
        var caps: [String] = []
        if flags.contains(.maskControl) { caps.append("⌃") }
        if flags.contains(.maskAlternate) { caps.append("⌥") }
        if flags.contains(.maskShift) { caps.append("⇧") }
        if flags.contains(.maskCommand) { caps.append("⌘") }
        let symbols: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: language.text("空格", "Space", ja: "スペース"), 51: "⌫", 53: "Esc",
            64: "F17", 71: language.text("清除", "Clear", ja: "クリア"), 76: "⌤",
            79: "F18", 80: "F19", 90: "F20",
            96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11", 105: "F13",
            106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
            114: language.text("帮助", "Help", ja: "ヘルプ"),
            115: "↖", 116: "⇞", 117: "⌦", 118: "F4", 119: "↘", 120: "F2", 121: "⇟", 122: "F1",
            123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        return caps + [symbols[key] ?? translatedKey(in: language)]
    }

    /// ASCII-safe compact label for the ESP32-C6 AMOLED bitmap font.
    var lcdLabel: String {
        if standalone != nil {
            if key == 63 { return doubleTap ? "fn x2" : "fn" }
            let side = [54, 60, 61, 62].contains(key) ? "R " : "L "
            let name =
                switch key {
                case 54, 55: "Cmd"
                case 56, 60: "Shift"
                case 58, 61: "Opt"
                default: "Ctrl"
                }
            return side + name
        }
        var parts: [String] = []
        if flags.contains(.maskControl) { parts.append("Ctrl") }
        if flags.contains(.maskAlternate) { parts.append("Opt") }
        if flags.contains(.maskShift) { parts.append("Shift") }
        if flags.contains(.maskCommand) { parts.append("Cmd") }
        let names: [UInt16: String] = [
            36: "Return", 48: "Tab", 49: "Space", 51: "Del", 53: "Esc",
            64: "F17", 71: "Clear", 76: "Enter", 79: "F18", 80: "F19", 90: "F20",
            96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
            105: "F13", 106: "F16", 107: "F14", 109: "F10", 111: "F12", 113: "F15",
            114: "Help", 115: "Home", 116: "PgUp", 117: "FDel", 118: "F4", 119: "End",
            120: "F2", 121: "PgDn", 122: "F1", 123: "Left", 124: "Right", 125: "Down", 126: "Up",
        ]
        parts.append(names[key] ?? translatedKey(in: .english))
        return WatchProtocol.sanitizeLegend(parts.joined(separator: "+"))
    }

    func spoken(in language: AppLanguage) -> String {
        if isDoubleFn {
            return language.text("连按两次 Fn", "Double-tap Fn", ja: "Fn 2回押し")
        }
        let names: [Character: String] = [
            "⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command",
            "↩": language.text("回车", "Return", ja: "リターン"),
            "⌤": language.text("数字键盘回车", "Enter", ja: "エンター"),
            "⇥": language.text("制表", "Tab", ja: "タブ"),
            "⌫": language.text("删除", "Delete", ja: "デリート"),
            "⌦": language.text("向前删除", "Forward Delete", ja: "フォワードデリート"),
            "↖": "Home", "↘": "End",
            "⇞": language.text("上一页", "Page Up", ja: "ページアップ"),
            "⇟": language.text("下一页", "Page Down", ja: "ページダウン"),
            "←": language.text("向左", "Left Arrow", ja: "左矢印"),
            "→": language.text("向右", "Right Arrow", ja: "右矢印"),
            "↓": language.text("向下", "Down Arrow", ja: "下矢印"),
            "↑": language.text("向上", "Up Arrow", ja: "上矢印"),
        ]
        return keycaps(in: language).map { cap in
            cap.map { names[$0] ?? String($0) }.joined()
        }.joined(separator: language.text("，", ", ", ja: "、"))
    }

    private func translatedKey(in language: AppLanguage) -> String {
        let fallback = language.text("键 \(key)", "Key \(key)", ja: "キー \(key)")
        guard let input = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let raw = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData)
        else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return fallback }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var state: UInt32 = 0
        var length = 0
        var result = [UniChar](repeating: 0, count: 8)
        let status = UCKeyTranslate(
            layout, key, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, result.count, &length, &result)
        guard status == noErr, length > 0 else { return fallback }
        let label = String(utf16CodeUnits: result, count: length).uppercased()
        guard label.rangeOfCharacter(from: .controlCharacters) == nil else { return fallback }
        return label
    }
}

enum FocusBlockReason: Equatable {
    case none
    case selfFocused
    case secureInput
    case modifierHeld
    case accessDenied
    case concurrentInput
    case noFocus
}

struct Focus {
    let pid: pid_t
    private let inputStamp: [UInt32]
    private static let interactions: [CGEventType] = [
        .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .keyUp, .flagsChanged,
        .scrollWheel,
    ]

    private static func activity() -> [UInt32] {
        interactions.map {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: $0)
        }
    }

    static func quiet(since arrival: Int, now: Int, age: (CGEventType) -> TimeInterval) -> Bool {
        guard arrival >= 0, arrival <= now + 1, now - arrival < 170 else { return false }
        let elapsed = Double(max(0, now - arrival) + 1) / 1000
        return interactions.allSatisfy { age($0) > elapsed }
    }

    static func permissionSatisfied(axTrusted: Bool, postEventAllowed: Bool) -> Bool {
        axTrusted && postEventAllowed
    }

    static var axTrusted: Bool {
        #if VW_SDK_27_3 || (SWIFT_PACKAGE && compiler(>=6.4.4))
            if #available(macOS 27.3, *) {
                let scope = kAXTrustedCheckOptionTargetBundleIdentifier as String
                return AXIsProcessTrustedWithOptions(
                    [scope: kAXTrustedCheckTargetAllApplications] as CFDictionary)
            }
        #endif
        return AXIsProcessTrusted()
    }

    static var postEventAllowed: Bool {
        CGPreflightPostEventAccess()
    }

    /// Require BOTH Accessibility trust and CGEvent posting access so the app never
    /// reports "Mac OK" while macOS silently drops synthetic keystrokes.
    static var allowed: Bool {
        permissionSatisfied(axTrusted: axTrusted, postEventAllowed: postEventAllowed)
    }

    static func request() {
        if !axTrusted {
            let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            var options: [String: Any] = [prompt: true]
            #if VW_SDK_27_3 || (SWIFT_PACKAGE && compiler(>=6.4.4))
                if #available(macOS 27.3, *) {
                    options[kAXTrustedCheckOptionTargetBundleIdentifier as String] =
                        kAXTrustedCheckTargetAllApplications
                }
            #endif
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        if !postEventAllowed {
            _ = CGRequestPostEventAccess()
        }
    }

    static func modifiersPermit(
        _ flags: CGEventFlags, standaloneFn: Bool,
        hardware: CGEventFlags = [],
        age: (CGEventType) -> TimeInterval
    ) -> Bool {
        if !standaloneFn {
            return flags.intersection(Shortcut.mask.union(.maskSecondaryFn)).isEmpty
        }
        let all = flags.union(hardware)
        guard !all.contains(.maskSecondaryFn), all.rawValue & 0x207f == 0 else { return false }
        if all.intersection(Shortcut.mask).isEmpty { return true }
        guard !flags.intersection(Shortcut.mask).isEmpty else { return false }
        return [CGEventType.keyDown, .keyUp, .flagsChanged].allSatisfy { age($0) > 0.25 }
    }

    static func current(since arrival: Int? = nil, forFn: Bool = false) -> Focus? {
        locate(since: arrival, forFn: forFn).focus
    }

    /// Unified safety rule for all configured shortcuts (no per-key AX element blocking):
    /// require Accessibility, non-secure input, non-self frontmost app, no held physical
    /// modifiers, and no concurrent user input.
    static func locate(since arrival: Int? = nil, forFn: Bool = false)
        -> (focus: Focus?, reason: FocusBlockReason)
    {
        guard allowed else {
            watchLog.notice(
                "Shortcut blocked: access denied (ax=\(axTrusted, privacy: .public), postEvent=\(postEventAllowed, privacy: .public))"
            )
            return (nil, .accessDenied)
        }
        guard !IsSecureEventInputEnabled() else {
            watchLog.notice("Shortcut blocked: secure input enabled")
            return (nil, .secureInput)
        }
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated else {
            watchLog.notice("Shortcut blocked: no frontmost app")
            return (nil, .noFocus)
        }
        guard app.processIdentifier != getpid() else {
            watchLog.notice("Shortcut blocked: Vibe Watch is focused")
            return (nil, .selfFocused)
        }
        let combined = CGEventSource.flagsState(.combinedSessionState)
        let hardware = CGEventSource.flagsState(.hidSystemState)
        let permitted = modifiersPermit(
            combined, standaloneFn: forFn && CGPreflightPostEventAccess(),
            hardware: hardware,
            age: { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) })
        guard permitted else {
            watchLog.notice(
                "Shortcut blocked: modifier held (combined=0x\(String(combined.rawValue, radix: 16), privacy: .public), hid=0x\(String(hardware.rawValue, radix: 16), privacy: .public), forFn=\(forFn, privacy: .public), postEvent=\(postEventAllowed, privacy: .public))"
            )
            return (nil, .modifierHeld)
        }
        let stamp = activity()
        if let arrival,
            !quiet(
                since: arrival, now: uptimeMS(),
                age: {
                    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
                })
        {
            watchLog.notice("Shortcut blocked: concurrent input")
            return (nil, .concurrentInput)
        }
        return (Focus(pid: app.processIdentifier, inputStamp: stamp), .none)
    }

    static func events(for shortcut: Shortcut, isolate: Bool = false) -> [CGEvent] {
        let state: CGEventSourceStateID =
            shortcut.isFn && !isolate ? .combinedSessionState : .privateState
        guard let source = CGEventSource(stateID: state) else { return [] }
        var sequence: [CGEvent] = []
        for step in shortcut.strokes {
            guard
                let event = CGEvent(
                    keyboardEventSource: source, virtualKey: step.key,
                    keyDown: step.pressed)
            else { return [] }
            if step.modifier { event.type = .flagsChanged }
            event.flags = step.flags
            sequence.append(event)
        }
        return sequence
    }

    /// Posts balanced key events.
    /// Single Fn: down at 0 ms, up at 24 ms.
    /// Double Fn (macOS built-in Dictation): 0 ms down, 28 ms up, 120 ms down, 148 ms up.
    static func post(
        _ sequence: [CGEvent], for shortcut: Shortcut,
        emit: @escaping (CGEvent) -> Void,
        later: (Int, @escaping @MainActor () -> Void) -> Void
    ) {
        if shortcut.isDoubleFn, sequence.count == 4 {
            let up1 = sequence[1]
            let down2 = sequence[2]
            let up2 = sequence[3]
            emit(sequence[0])
            later(28) { emit(up1) }
            later(120) { emit(down2) }
            later(148) { emit(up2) }
            return
        }
        guard shortcut == .fnSingle, sequence.count == 2 else {
            sequence.forEach(emit)
            return
        }
        let release = sequence[1]
        emit(sequence[0])
        later(24) { emit(release) }
    }

    func send(_ shortcut: Shortcut) -> Bool {
        sendWithReason(shortcut) == .none
    }

    func sendWithReason(_ shortcut: Shortcut) -> FocusBlockReason {
        let isFn = shortcut.isFn
        let recheck = Self.locate(forFn: isFn)
        guard let end = recheck.focus else {
            watchLog.notice(
                "Send aborted during recheck: \(String(describing: recheck.reason), privacy: .public)"
            )
            return recheck.reason
        }
        guard pid == end.pid, inputStamp == end.inputStamp else {
            watchLog.notice("Send aborted: focus or input changed before emit")
            return .concurrentInput
        }
        guard Self.postEventAllowed else {
            watchLog.notice("Send aborted: CGPreflightPostEventAccess is false")
            return .accessDenied
        }
        let isolate =
            isFn
            && !CGEventSource.flagsState(.combinedSessionState).intersection(Shortcut.mask).isEmpty
        let sequence = Self.events(for: shortcut, isolate: isolate)
        if isolate { watchLog.notice("Isolated standalone Fn") }
        guard !sequence.isEmpty else {
            watchLog.notice("Send aborted: failed to build CGEvent sequence")
            return .noFocus
        }
        guard Self.activity() == inputStamp else {
            watchLog.notice("Send aborted: concurrent input after event build")
            return .concurrentInput
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            watchLog.notice("Send aborted: frontmost app changed")
            return .noFocus
        }
        guard !IsSecureEventInputEnabled() else {
            watchLog.notice("Send aborted: secure input enabled")
            return .secureInput
        }
        Self.post(sequence, for: shortcut, emit: { $0.post(tap: .cghidEventTap) }) { delay, step in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) {
                step()
                if shortcut.isDoubleFn && delay == 148 {
                    watchLog.notice("Double Fn sequence completed")
                } else if shortcut == .fnSingle && delay == 24 {
                    watchLog.notice("Fn up posted")
                }
            }
            if delay == 24 || delay == 28 {
                if shortcut.isDoubleFn {
                    watchLog.notice("Double Fn sequence started")
                } else {
                    watchLog.notice("Fn down posted")
                }
            }
        }
        if !isFn {
            watchLog.notice(
                "Chord posted: key=\(shortcut.key, privacy: .public) mods=\(shortcut.modifiers, privacy: .public) strokes=\(sequence.count, privacy: .public)"
            )
        }
        return .none
    }
}

func uptimeMS() -> Int {
    Int(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1_000_000)
}
