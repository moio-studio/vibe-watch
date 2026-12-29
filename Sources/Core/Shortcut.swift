import CoreGraphics

public struct Shortcut: Codable, Hashable, Sendable {
    public let key: CGKeyCode
    public let modifiers: UInt64
    public let doubleTap: Bool

    public static let mask: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    public static let modifierKeys: [(CGKeyCode, CGEventFlags)] = [
        (59, .maskControl), (58, .maskAlternate), (56, .maskShift), (55, .maskCommand),
        (62, .maskControl), (61, .maskAlternate), (60, .maskShift), (54, .maskCommand),
        (63, .maskSecondaryFn),
    ]
    public static let fnSingle = Shortcut(63)
    public static let fnDouble = Shortcut(63, doubleTap: true)

    private enum CodingKeys: String, CodingKey {
        case key, modifiers, doubleTap
    }

    public init(_ key: CGKeyCode, _ flags: CGEventFlags = [], doubleTap: Bool = false) {
        self.key = key
        modifiers = flags.intersection(Self.mask).rawValue
        self.doubleTap = doubleTap
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(CGKeyCode.self, forKey: .key)
        modifiers = try container.decode(UInt64.self, forKey: .modifiers)
        doubleTap = try container.decodeIfPresent(Bool.self, forKey: .doubleTap) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encode(modifiers, forKey: .modifiers)
        if doubleTap { try container.encode(true, forKey: .doubleTap) }
    }

    public var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }
    public var standalone: CGEventFlags? { Self.modifierKeys.first { $0.0 == key }?.1 }
    public var isFn: Bool { key == 63 && flags.isEmpty }
    public var isDoubleFn: Bool { isFn && doubleTap }

    public static func standard(_ action: TapAction) -> Shortcut {
        switch action {
        case .button1Tap: .fnDouble                       // Fn x2 (macOS Dictation)
        case .button1Double: Shortcut(53)                 // Esc
        case .button2Tap: Shortcut(36)                    // Return
        case .button2Double: Shortcut(6, .maskCommand)    // Cmd+Z
        }
    }

    public var valid: Bool {
        guard key < 128, key != 57, flags.isSubset(of: Self.mask) else { return false }
        if doubleTap { return key == 63 && flags.isEmpty }
        if standalone != nil { return flags.isEmpty }
        // Prevent unmodified printable characters from leaking into editors on a stray tap.
        let special: Set<UInt16> = [
            36, 48, 49, 51, 53, 64, 71, 76, 79, 80, 90, 96, 97, 98, 99, 100, 101,
            103, 105, 106, 107, 109, 111, 113, 114, 115, 116, 117, 118, 119,
            120, 121, 122, 123, 124, 125, 126,
        ]
        return !flags.isEmpty || special.contains(key)
    }

    public struct Stroke: Equatable, Sendable {
        public let key: CGKeyCode
        public let pressed: Bool
        public let flags: CGEventFlags
        public let modifier: Bool
    }

    /// A balanced key sequence with no retained down state between gestures.
    public var strokes: [Stroke] {
        guard valid else { return [] }
        if let standalone {
            let single = [
                Stroke(key: key, pressed: true, flags: standalone, modifier: true),
                Stroke(key: key, pressed: false, flags: [], modifier: true),
            ]
            return doubleTap ? single + single : single
        }
        let chord = Self.modifierKeys.prefix(4).filter { flags.contains($0.1) }
        var pressed: CGEventFlags = []
        var result: [Stroke] = []
        for (code, flag) in chord {
            pressed.insert(flag)
            result.append(Stroke(key: code, pressed: true, flags: pressed, modifier: true))
        }
        result.append(Stroke(key: key, pressed: true, flags: flags, modifier: false))
        result.append(Stroke(key: key, pressed: false, flags: flags, modifier: false))
        for (code, flag) in chord.reversed() {
            pressed.remove(flag)
            result.append(Stroke(key: code, pressed: false, flags: pressed, modifier: true))
        }
        return result
    }
}
