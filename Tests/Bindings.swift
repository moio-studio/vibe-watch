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
        // Purpose catalog validation
        precondition(ActionPurpose.allCases.count == 13)
        precondition(ActionPurpose.allCases.allSatisfy { $0.shortcut.valid })
        precondition(Set(ActionPurpose.allCases.map(\.shortcut)).count == ActionPurpose.allCases.count)
        precondition(ActionPurpose.allCases.allSatisfy {
            $0.lcdLabel.count <= 14 &&
                $0.lcdLabel.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7E }
        })

        // Preset switching (atomic replacement + unique fallback keys on disabled slots)
        var presetBindings = Bindings()
        precondition(presetBindings.matchingPreset() == .voiceInput)
        presetBindings.apply(.aiAgent)
        precondition(presetBindings.matchingPreset() == .aiAgent)
        precondition(presetBindings[.button2Double] == ActionPurpose.toggleAIMode.shortcut)
        presetBindings.apply(.slides)
        precondition(presetBindings.matchingPreset() == .slides)
        precondition(presetBindings.enabled(.button1Tap) && presetBindings[.button1Tap] == Shortcut(123))
        precondition(!presetBindings.enabled(.button1Double))
        precondition(presetBindings.enabled(.button2Tap) && presetBindings[.button2Tap] == Shortcut(124))
        precondition(!presetBindings.enabled(.button2Double))
        let slidesKeys = TapAction.allCases.map { presetBindings[$0] }
        precondition(Set(slidesKeys).count == 4 && slidesKeys.allSatisfy(\.valid))
        presetBindings.save(to: defaults)
        precondition(Bindings.load(from: defaults) == presetBindings)
        presetBindings.apply(.voiceInput)
        precondition(presetBindings == Bindings())

        // Swap-on-conflict assignment
        var swapBindings = Bindings()
        precondition(swapBindings.assignOrSwap(Shortcut(0), to: .button1Tap) == .invalid)
        precondition(swapBindings.assignOrSwap(.fnDouble, to: .button1Tap) == .assigned)
        let swapResult = swapBindings.assignOrSwap(Shortcut(53), to: .button1Tap)
        precondition(swapResult == .swapped(.button1Double))
        precondition(swapBindings[.button1Tap] == Shortcut(53))
        precondition(swapBindings[.button1Double] == .fnDouble)
        precondition(swapBindings.assignOrSwap(ActionPurpose.interruptTerminal.shortcut, to: .button2Double) == .assigned)
        precondition(swapBindings[.button2Double] == Shortcut(8, .maskControl))
        // Recover Esc back onto button1Double by swapping again
        precondition(swapBindings.assignOrSwap(ActionPurpose.stopEscape.shortcut, to: .button1Double) == .swapped(.button1Tap))
        precondition(swapBindings[.button1Double] == Shortcut(53))

        // Legacy bindings.v1 payload loads unchanged
        let legacyJSON = #"""
        {
          "button1Tap":    {"enabled": true,  "shortcut": {"key": 63, "modifiers": 0, "doubleTap": true}},
          "button1Double": {"enabled": true,  "shortcut": {"key": 53, "modifiers": 0}},
          "button2Tap":    {"enabled": false, "shortcut": {"key": 36, "modifiers": 0}},
          "button2Double": {"enabled": true,  "shortcut": {"key": 6,  "modifiers": 1048576}}
        }
        """#
        defaults.set(Data(legacyJSON.utf8), forKey: key)
        let legacyLoaded = Bindings.load(from: defaults)
        precondition(legacyLoaded[.button1Tap] == .fnDouble && legacyLoaded.enabled(.button1Tap))
        precondition(legacyLoaded[.button1Double] == Shortcut(53) && legacyLoaded.enabled(.button1Double))
        precondition(legacyLoaded[.button2Tap] == Shortcut(36) && !legacyLoaded.enabled(.button2Tap))
        precondition(legacyLoaded[.button2Double] == Shortcut(6, .maskCommand) && legacyLoaded.enabled(.button2Double))

        print("Bindings passed: 4 gestures, defaults, purposes, presets, swap, Fn/Fn x2, chords, toggles, conflicts, legacy v1 load, persistence, corrupt fallback")
    }

    static func checkSafeFallback(_ defaults: UserDefaults) {
        let safe = Bindings.load(from: defaults)
        for action in TapAction.allCases {
            precondition(!safe.enabled(action) && safe[action] == .standard(action))
        }
    }
}
