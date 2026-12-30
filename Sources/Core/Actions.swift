import Foundation

public enum TapAction: String, Codable, CaseIterable, Sendable {
    case button1Tap
    case button1Double
    case button2Tap
    case button2Double

    public var buttonNumber: Int {
        switch self {
        case .button1Tap, .button1Double: 1
        case .button2Tap, .button2Double: 2
        }
    }

    public var isDouble: Bool {
        switch self {
        case .button1Double, .button2Double: true
        case .button1Tap, .button2Tap: false
        }
    }

    public var wireCode: String {
        switch self {
        case .button1Tap: "B1:1"
        case .button1Double: "B1:2"
        case .button2Tap: "B2:1"
        case .button2Double: "B2:2"
        }
    }

    public var legendKey: String {
        switch self {
        case .button1Tap: "B1T"
        case .button1Double: "B1D"
        case .button2Tap: "B2T"
        case .button2Double: "B2D"
        }
    }
}

public enum ActionCategory: String, CaseIterable, Sendable {
    case voice
    case send
    case stop
    case edit
    case move
    case ai
}

/// User-facing action purposes mapped to macOS shortcuts and concise ASCII watch labels.
public enum ActionPurpose: String, CaseIterable, Identifiable, Sendable {
    case dictateStandard
    case voiceSingleFn
    case sendReturn
    case sendCommandReturn
    case newLine
    case stopEscape
    case interruptTerminal
    case undo
    case paste
    case switchApp
    case nextItem
    case previousItem
    case toggleAIMode

    public var id: String { rawValue }

    public var category: ActionCategory {
        switch self {
        case .dictateStandard, .voiceSingleFn: .voice
        case .sendReturn, .sendCommandReturn, .newLine: .send
        case .stopEscape, .interruptTerminal: .stop
        case .undo, .paste: .edit
        case .switchApp, .nextItem, .previousItem: .move
        case .toggleAIMode: .ai
        }
    }

    public var shortcut: Shortcut {
        switch self {
        case .dictateStandard: .fnDouble
        case .voiceSingleFn: .fnSingle
        case .sendReturn: Shortcut(36)                         // Return
        case .sendCommandReturn: Shortcut(36, .maskCommand)    // Cmd+Return
        case .newLine: Shortcut(36, .maskShift)                // Shift+Return
        case .stopEscape: Shortcut(53)                         // Esc
        case .interruptTerminal: Shortcut(8, .maskControl)     // Ctrl+C
        case .undo: Shortcut(6, .maskCommand)                  // Cmd+Z
        case .paste: Shortcut(9, .maskCommand)                 // Cmd+V
        case .switchApp: Shortcut(48, .maskCommand)            // Cmd+Tab
        case .nextItem: Shortcut(124)                          // Right Arrow
        case .previousItem: Shortcut(123)                      // Left Arrow
        case .toggleAIMode: Shortcut(48, .maskShift)           // Shift+Tab
        }
    }

    /// Printable ASCII label (<= 14 chars) displayed prominently on the watch AMOLED.
    public var lcdLabel: String {
        switch self {
        case .dictateStandard: "Dictate"
        case .voiceSingleFn: "Voice"
        case .sendReturn: "Send"
        case .sendCommandReturn: "Cmd+Send"
        case .newLine: "New line"
        case .stopEscape: "Stop"
        case .interruptTerminal: "Interrupt"
        case .undo: "Undo"
        case .paste: "Paste"
        case .switchApp: "Switch app"
        case .nextItem: "Next"
        case .previousItem: "Back"
        case .toggleAIMode: "Mode"
        }
    }

    public static func matching(_ shortcut: Shortcut) -> ActionPurpose? {
        allCases.first { $0.shortcut == shortcut }
    }

    public static func purposes(in category: ActionCategory) -> [ActionPurpose] {
        allCases.filter { $0.category == category }
    }
}

/// Curated 4-gesture presets applied atomically so keys never collide mid-update.
public enum ActionPreset: String, CaseIterable, Identifiable, Sendable {
    case voiceInput
    case aiAgent
    case slides

    public var id: String { rawValue }

    public struct Slot: Equatable, Sendable {
        public let shortcut: Shortcut
        public let enabled: Bool

        public init(_ shortcut: Shortcut, enabled: Bool = true) {
            self.shortcut = shortcut
            self.enabled = enabled
        }
    }

    public func slot(for action: TapAction) -> Slot {
        switch (self, action) {
        // Voice input (default — matches v0.0.1 defaults)
        case (.voiceInput, .button1Tap): Slot(ActionPurpose.dictateStandard.shortcut)
        case (.voiceInput, .button1Double): Slot(ActionPurpose.stopEscape.shortcut)
        case (.voiceInput, .button2Tap): Slot(ActionPurpose.sendReturn.shortcut)
        case (.voiceInput, .button2Double): Slot(ActionPurpose.undo.shortcut)

        // AI Agent
        case (.aiAgent, .button1Tap): Slot(ActionPurpose.dictateStandard.shortcut)
        case (.aiAgent, .button1Double): Slot(ActionPurpose.stopEscape.shortcut)
        case (.aiAgent, .button2Tap): Slot(ActionPurpose.sendReturn.shortcut)
        case (.aiAgent, .button2Double): Slot(ActionPurpose.toggleAIMode.shortcut)

        // Slides (disabled slots keep unique, valid fallback keys for bindings.v1 compatibility)
        case (.slides, .button1Tap): Slot(ActionPurpose.previousItem.shortcut)
        case (.slides, .button1Double): Slot(ActionPurpose.stopEscape.shortcut, enabled: false)
        case (.slides, .button2Tap): Slot(ActionPurpose.nextItem.shortcut)
        case (.slides, .button2Double): Slot(ActionPurpose.undo.shortcut, enabled: false)
        }
    }

    public func matches(_ bindings: Bindings) -> Bool {
        TapAction.allCases.allSatisfy { action in
            let expected = slot(for: action)
            guard bindings.enabled(action) == expected.enabled else { return false }
            return !expected.enabled || bindings[action] == expected.shortcut
        }
    }
}

public enum AssignmentResult: Equatable, Sendable {
    case invalid
    case assigned
    case swapped(TapAction)
}

public struct Bindings: Equatable, Sendable {
    private struct Entry: Codable, Equatable, Sendable {
        var shortcut: Shortcut
        var enabled: Bool
    }

    private static let storageKey = "bindings.v1"
    private var entries = Dictionary(uniqueKeysWithValues: TapAction.allCases.map {
        ($0.rawValue, Entry(shortcut: .standard($0), enabled: true))
    })

    public init() {}

    public subscript(_ action: TapAction) -> Shortcut { entries[action.rawValue]!.shortcut }

    public func enabled(_ action: TapAction) -> Bool { entries[action.rawValue]!.enabled }

    public func owner(of shortcut: Shortcut, excluding action: TapAction) -> TapAction? {
        TapAction.allCases.first { $0 != action && self[$0] == shortcut }
    }

    public func matchingPreset() -> ActionPreset? {
        ActionPreset.allCases.first { $0.matches(self) }
    }

    public mutating func setEnabled(_ enabled: Bool, for action: TapAction) {
        entries[action.rawValue]?.enabled = enabled
    }

    public mutating func assign(_ shortcut: Shortcut, to action: TapAction) -> Bool {
        guard shortcut.valid, owner(of: shortcut, excluding: action) == nil else { return false }
        entries[action.rawValue]?.shortcut = shortcut
        return true
    }

    /// Assigns a shortcut, swapping with whichever other gesture currently owns it if needed.
    public mutating func assignOrSwap(_ shortcut: Shortcut, to action: TapAction) -> AssignmentResult {
        guard shortcut.valid else { return .invalid }
        if self[action] == shortcut { return .assigned }
        if let other = owner(of: shortcut, excluding: action) {
            let previous = self[action]
            entries[action.rawValue]?.shortcut = shortcut
            entries[other.rawValue]?.shortcut = previous
            return .swapped(other)
        }
        entries[action.rawValue]?.shortcut = shortcut
        return .assigned
    }

    /// Replaces all four gestures atomically while keeping all stored keys valid and unique.
    public mutating func apply(_ preset: ActionPreset) {
        let proposed = Dictionary(uniqueKeysWithValues: TapAction.allCases.map { action -> (String, Entry) in
            let slot = preset.slot(for: action)
            return (action.rawValue, Entry(shortcut: slot.shortcut, enabled: slot.enabled))
        })
        guard proposed.values.allSatisfy({ $0.shortcut.valid }),
            Set(proposed.values.map(\.shortcut)).count == proposed.count
        else { return }
        entries = proposed
    }

    public static func load(from defaults: UserDefaults) -> Bindings {
        var bindings = Bindings()
        guard defaults.object(forKey: storageKey) != nil else { return bindings }
        guard let data = defaults.data(forKey: storageKey),
            let saved = try? JSONDecoder().decode([String: Entry].self, from: data),
            Set(saved.keys) == Set(TapAction.allCases.map(\.rawValue)),
            saved.values.allSatisfy({ $0.shortcut.valid }),
            Set(saved.values.map(\.shortcut)).count == saved.count
        else {
            // Corrupt preferences fail closed so stray actions like Return cannot fire unexpectedly.
            for action in TapAction.allCases { bindings.setEnabled(false, for: action) }
            return bindings
        }
        bindings.entries = saved
        return bindings
    }

    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
