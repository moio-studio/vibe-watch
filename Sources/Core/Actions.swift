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

    public mutating func setEnabled(_ enabled: Bool, for action: TapAction) {
        entries[action.rawValue]?.enabled = enabled
    }

    public mutating func assign(_ shortcut: Shortcut, to action: TapAction) -> Bool {
        guard shortcut.valid,
            !TapAction.allCases.contains(where: { $0 != action && self[$0] == shortcut })
        else { return false }
        entries[action.rawValue]?.shortcut = shortcut
        return true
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
