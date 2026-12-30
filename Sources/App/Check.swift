import AppKit
import CoreGraphics
import Foundation
import WatchCore

extension MenuApp {
    static func check() {
        // 1. Unrestricted send gate: only PostEvent permission blocks sending
        precondition(Focus.sendBlockReason(postEventAllowed: true) == .none)
        precondition(Focus.sendBlockReason(postEventAllowed: false) == .accessDenied)

        // 2. Event source isolation: isolate chords always, isolate Fn when modifiers are latched
        precondition(Focus.shouldIsolate(shortcut: Shortcut(36), combinedFlags: []))
        precondition(Focus.shouldIsolate(shortcut: Shortcut(6, .maskCommand), combinedFlags: []))
        precondition(!Focus.shouldIsolate(shortcut: .fnDouble, combinedFlags: []))
        precondition(Focus.shouldIsolate(shortcut: .fnDouble, combinedFlags: .maskCommand))
        precondition(Focus.shouldIsolate(shortcut: .fnSingle, combinedFlags: .maskShift))

        // 2b. Dynamic version badge string
        precondition(AppModel.appVersion.hasPrefix("v") && AppModel.appVersion.count >= 2)

        // 3. Preview isolation & 4-gesture mapping
        let model = AppModel(preview: true)
        precondition(model.bindings == Bindings())
        precondition(model.bindings[.button1Tap] == .fnDouble)
        precondition(model.bindings[.button1Double] == Shortcut(53))
        precondition(model.bindings[.button2Tap] == Shortcut(36))
        precondition(model.bindings[.button2Double] == Shortcut(6, .maskCommand))
        model.simulatePreviewPress(.button1Tap)
        precondition(model.detectCount == 1 && model.lastTrigger == .button1Tap && model.lastSent)
        model.setEnabled(false, for: .button2Double)
        model.simulatePreviewPress(.button2Double)
        precondition(!model.lastSent)
        model.reset()
        precondition(model.bindings == Bindings())
        precondition(!model.permitted)

        // 3b. Both Accessibility and PostEvent must be granted to prevent silent CGEvent drops
        precondition(Focus.permissionSatisfied(axTrusted: true, postEventAllowed: true))
        precondition(!Focus.permissionSatisfied(axTrusted: true, postEventAllowed: false))
        precondition(!Focus.permissionSatisfied(axTrusted: false, postEventAllowed: true))
        precondition(!Focus.permissionSatisfied(axTrusted: false, postEventAllowed: false))

        // 3c. Verify CGEvent payloads built for Fn and Return chords
        let fnEvents = Focus.events(for: .fnDouble)
        precondition(fnEvents.count == 4)
        precondition(fnEvents[0].type == .flagsChanged && fnEvents[0].getIntegerValueField(.keyboardEventKeycode) == 63)
        precondition(fnEvents[0].flags.contains(.maskSecondaryFn))
        precondition(!fnEvents[1].flags.contains(.maskSecondaryFn))
        let retEvents = Focus.events(for: Shortcut(36))
        precondition(retEvents.count == 2)
        precondition(retEvents[0].type == .keyDown && retEvents[0].getIntegerValueField(.keyboardEventKeycode) == 36)
        precondition(retEvents[1].type == .keyUp && retEvents[1].getIntegerValueField(.keyboardEventKeycode) == 36)

        // 4. ASCII-safe LCD label check
        precondition(Shortcut.fnSingle.lcdLabel == "fn")
        precondition(Shortcut.fnDouble.lcdLabel == "fn x2")
        precondition(Shortcut(53).lcdLabel == "Esc")
        precondition(Shortcut(36).lcdLabel == "Return")
        precondition(Shortcut(6, .maskCommand).lcdLabel == "Cmd+Z")
        precondition(Shortcut.fnDouble.watchLabel == "Dictate")
        precondition(Shortcut.fnSingle.watchLabel == "Voice")
        precondition(Shortcut(36).watchLabel == "Send")
        precondition(Shortcut(53).watchLabel == "Stop")
        precondition(Shortcut(6, .maskCommand).watchLabel == "Undo")
        precondition(Shortcut(48, .maskShift).watchLabel == "Mode")
        precondition(Shortcut(123).watchLabel == "Back")
        precondition(Shortcut(124).watchLabel == "Next")
        precondition(Shortcut(2, [.maskControl, .maskAlternate]).watchLabel == "Ctrl+Opt+D")
        for purpose in ActionPurpose.allCases {
            precondition(!purpose.lcdLabel.isEmpty && purpose.lcdLabel.count <= 14)
            precondition(purpose.lcdLabel.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7E })
        }

        // 5. Balanced Fn & Double-Fn event timing
        var singleEvents: [CGEventType] = []
        var scheduled: (() -> Void)?
        Focus.post(
            Focus.events(for: .fnSingle), for: .fnSingle,
            emit: { singleEvents.append($0.type) }
        ) { delay, release in
            precondition(delay == 24)
            scheduled = release
        }
        precondition(singleEvents == [.flagsChanged])
        scheduled?()
        precondition(singleEvents == [.flagsChanged, .flagsChanged])

        var doubleEvents: [(CGEventType, Int)] = []
        var doubleTasks: [(Int, () -> Void)] = []
        let doubleSeq = Focus.events(for: .fnDouble)
        precondition(doubleSeq.count == 4 && doubleSeq.allSatisfy { $0.type == .flagsChanged })
        Focus.post(
            doubleSeq, for: .fnDouble,
            emit: { doubleEvents.append(($0.type, $0.flags.contains(.maskSecondaryFn) ? 1 : 0)) }
        ) { delay, step in
            doubleTasks.append((delay, step))
        }
        precondition(doubleEvents.count == 1 && doubleEvents[0].1 == 1)
        precondition(doubleTasks.map(\.0) == [28, 120, 148])
        for task in doubleTasks { task.1() }
        precondition(doubleEvents.map(\.1) == [1, 0, 1, 0])

        print("PASS focus rules, modifiers, preview isolation, LCD labels, Fn/Double-Fn timing")
        checkLanguage()
        if CommandLine.arguments.contains("--render") {
            render()
        }
    }

    private static func render() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let model = AppModel(preview: true)
        model.simulatePreviewPress(.button1Tap)
        let window = makeWindow(model: model)
        let view = window.contentView!
        let rect = NSRect(origin: .zero, size: Studio.size)
        for language in AppLanguage.allCases {
            model.setLanguage(language)
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            view.layoutSubtreeIfNeeded()
            precondition(view.bounds.size == Studio.size, "Expected \(Studio.size), got \(view.bounds.size)")
            let rep = view.bitmapImageRepForCachingDisplay(in: rect)!
            view.cacheDisplay(in: rect, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            let name =
                switch language {
                case .english: "preview-en.png"
                case .japanese: "preview-ja.png"
                case .chinese: "preview-zh.png"
                }
            try! data.write(to: URL(fileURLWithPath: name), options: .atomic)
        }
        print("PASS native window size and all three preview renders")
    }
}
