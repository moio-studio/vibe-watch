import CoreGraphics
import Foundation
import WatchCore

@main
struct BindingChecks {
    static func main() throws {
        let domain = "vibewatch.bindings.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }

        var bindings = Bindings.load(from: defaults)
        precondition(bindings == Bindings())
        precondition(TapAction.allCases.allSatisfy(bindings.enabled))
        precondition(bindings[.button1Tap] == .fnDouble)
        precondition(bindings[.button1Double] == Shortcut(53))
        precondition(bindings[.button2Tap] == Shortcut(36))
        precondition(bindings[.button2Double] == Shortcut(6, .maskCommand))
        precondition(Shortcut.fnDouble.valid && Shortcut.fnDouble.isDoubleFn && Shortcut.fnDouble.isFn)
        precondition(Shortcut.fnDouble.strokes.map(\.key) == [63, 63, 63, 63])
        precondition(Shortcut.fnDouble.strokes.map(\.pressed) == [true, false, true, false])
        precondition(!Shortcut(6, .maskCommand, doubleTap: true).valid)
        precondition(!Shortcut(36, doubleTap: true).valid)
        precondition(!Shortcut(55, doubleTap: true).valid)
        bindings.save(to: defaults)
        precondition(Bindings.load(from: defaults) == bindings)

        for (key, modifier) in Shortcut.modifierKeys {
            let strokes = Shortcut(key).strokes
            precondition(strokes.map(\.pressed) == [true, false])
            precondition(strokes.map(\.flags) == [modifier, []])
            precondition(strokes.allSatisfy(\.modifier))
        }

        bindings.setEnabled(false, for: .button2Tap)
        precondition(!bindings.assign(Shortcut(36), to: .button1Tap))
        precondition(!bindings.assign(Shortcut(0), to: .button1Tap))
        precondition(!bindings.assign(Shortcut(63, .maskCommand), to: .button2Tap))
        precondition(bindings[.button1Tap] == .fnDouble)
        precondition(bindings.assign(Shortcut(2, [.maskControl, .maskAlternate]), to: .button1Tap))
        precondition(bindings[.button1Tap].strokes.map(\.key) == [59, 58, 2, 2, 58, 59])
        precondition(bindings.assign(.fnSingle, to: .button2Tap))
        precondition(!bindings.enabled(.button2Tap))
        bindings.save(to: defaults)
        precondition(Bindings.load(from: defaults) == bindings)

        let key = "bindings.v1"
        let data = defaults.data(forKey: key)!
        let saved = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var duplicate = saved
        duplicate["button1Tap"] = saved["button2Tap"]
        var missing = saved
        missing.removeValue(forKey: "button2Double")
        var invalid = saved
        invalid["button2Double"] = ["enabled": true, "shortcut": ["key": 2, "modifiers": 1]]
        for bad in [duplicate, missing, invalid] {
            defaults.set(try JSONSerialization.data(withJSONObject: bad), forKey: key)
            checkSafeFallback(defaults)
        }
        defaults.set(Data([0xff]), forKey: key)
        checkSafeFallback(defaults)
        defaults.set("wrong type", forKey: key)
        checkSafeFallback(defaults)
        print("Bindings passed: 4 gestures, defaults, Fn/Fn x2, chords, toggles, conflicts, persistence, corrupt fallback")
    }

    static func checkSafeFallback(_ defaults: UserDefaults) {
        let safe = Bindings.load(from: defaults)
        for action in TapAction.allCases {
            precondition(!safe.enabled(action) && safe[action] == .standard(action))
        }
    }
}
