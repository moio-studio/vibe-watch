import AppKit
import SwiftUI
import WatchCore

/// Native key recorder supporting chords, special keys, single Fn, and double-tap Fn.
struct ShortcutField: NSViewRepresentable {
    let label: String
    let value: Shortcut
    let language: AppLanguage
    let enabled: Bool
    let recordingAllowed: Bool
    let onRecording: (Bool) -> Void
    let onChange: (Shortcut) -> Bool

    func makeNSView(context: Context) -> Capture { Capture() }

    func updateNSView(_ view: Capture, context: Context) {
        view.config = self
        view.isEnabled = enabled
        view.updateLabel()
    }

    static func dismantleNSView(_ view: Capture, coordinator: ()) {
        view.stop(clearFocus: false)
    }

    final class Capture: NSButton {
        var config: ShortcutField?
        private var monitor: Any?
        private var candidate: CGKeyCode?
        private var fnHeld = false
        private var pendingFn: DispatchWorkItem?
        private var issue: Issue?

        private enum Issue {
            case missingModifier, fnOnly, conflict, tapFnAgain

            func text(in language: AppLanguage) -> String {
                switch self {
                case .missingModifier:
                    language.text("需配合修饰键", "Add a modifier", ja: "修飾キーを追加")
                case .fnOnly:
                    language.text("请单独按 Fn", "Press Fn alone", ja: "Fn は単独で押下")
                case .conflict:
                    language.text("已被其他动作占用", "Already in use", ja: "使用中のキー")
                case .tapFnAgain:
                    language.text("再按一次设 Fn×2", "Tap Fn again for ×2", ja: "再押下で Fn×2")
                }
            }
        }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            bezelStyle = .rounded
            isBordered = false
            wantsLayer = true
            layer?.cornerRadius = 9
            layer?.borderWidth = 1
            font = .systemFont(ofSize: 13, weight: .semibold)
            target = self
            action = #selector(toggle)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var acceptsFirstResponder: Bool { true }
        override var focusRingType: NSFocusRingType {
            get { .none }
            set {}
        }

        func updateLabel() {
            guard let config else { return }
            let lang = config.language
            let recording = monitor != nil
            let bg: NSColor
            let border: NSColor
            let textColor: NSColor
            let text: String
            if recording {
                bg = NSColor(red: 0.14, green: 0.24, blue: 0.36, alpha: 1)
                border = NSColor(red: 0.486, green: 0.788, blue: 1, alpha: 0.9)
                textColor = .white
                text = issue?.text(in: lang) ?? lang.text("按下快捷键…", "Press keys…", ja: "キーを押下…")
            } else {
                bg = NSColor(white: config.enabled ? 0.14 : 0.09, alpha: 1)
                border = NSColor(white: config.enabled ? 0.26 : 0.16, alpha: 1)
                textColor = config.enabled ? .white : NSColor(white: 0.45, alpha: 1)
                text = config.value.keycaps(in: lang).joined(separator: " ")
            }
            layer?.backgroundColor = bg.cgColor
            layer?.borderColor = border.cgColor
            let attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: textColor,
                .font: NSFont.systemFont(ofSize: recording ? 11.5 : 13, weight: .semibold),
            ]
            attributedTitle = NSAttributedString(string: text, attributes: attrs)
            setAccessibilityLabel(config.label)
            setAccessibilityValue(
                recording
                    ? lang.text("正在录制", "Recording", ja: "記録中")
                    : config.value.spoken(in: lang))
            setAccessibilityIdentifier("shortcut." + (config.label))
        }

        @objc private func toggle() {
            if monitor != nil {
                stop()
            } else if config?.recordingAllowed == true {
                start()
            }
        }

        private func start() {
            guard monitor == nil, let window, window.isKeyWindow else { return }
            window.makeFirstResponder(self)
            issue = nil
            candidate = nil
            fnHeld = false
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) {
                [weak self] event in
                guard let self, self.monitor != nil else { return event }
                guard let window = self.window, window.isKeyWindow,
                    window.firstResponder === self, event.window === window
                else {
                    self.stop()
                    return event
                }
                if event.type == .keyDown || event.type == .flagsChanged {
                    self.record(event)
                    return nil
                }
                if event.type != .leftMouseDown
                    || !self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                {
                    self.stop()
                }
                return event
            }
            guard monitor != nil else { return }
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowResigned(_:)), name: NSWindow.didResignKeyNotification,
                object: window)
            updateLabel()
            config?.onRecording(true)
        }

        override func resignFirstResponder() -> Bool {
            guard super.resignFirstResponder() else { return false }
            stop(clearFocus: false)
            return true
        }

        @objc private func windowResigned(_ notification: Notification) { stop() }

        func stop(clearFocus: Bool = true) {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            NotificationCenter.default.removeObserver(
                self, name: NSWindow.didResignKeyNotification, object: nil)
            pendingFn?.cancel()
            pendingFn = nil
            self.monitor = nil
            candidate = nil
            fnHeld = false
            issue = nil
            updateLabel()
            if clearFocus, let window, window.firstResponder === self {
                window.makeFirstResponder(nil)
            }
            config?.onRecording(false)
        }

        private func record(_ event: NSEvent) {
            let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            let key = event.keyCode
            if event.type == .keyDown {
                pendingFn?.cancel()
                pendingFn = nil
                candidate = nil
                guard !event.isARepeat else { return }
                if key == 53 && flags.intersection(Shortcut.mask).isEmpty {
                    stop()
                    return
                }
                if fnHeld {
                    issue = .fnOnly
                    updateLabel()
                    return
                }
                commit(Shortcut(key, flags))
            } else if let modifier = Shortcut(key).standalone {
                let active = flags.intersection(Shortcut.mask.union(.maskSecondaryFn))
                if modifier == .maskSecondaryFn { fnHeld = active.contains(modifier) }
                if active.contains(modifier) {
                    candidate = active == modifier ? key : nil
                } else if candidate == key && active.isEmpty {
                    candidate = nil
                    if modifier == .maskSecondaryFn {
                        if let work = pendingFn {
                            work.cancel()
                            pendingFn = nil
                            commit(.fnDouble)
                        } else {
                            issue = .tapFnAgain
                            updateLabel()
                            let work = DispatchWorkItem { [weak self] in
                                guard let self, self.monitor != nil else { return }
                                self.pendingFn = nil
                                self.commit(.fnSingle)
                            }
                            pendingFn = work
                            DispatchQueue.main.asyncAfter(
                                deadline: .now() + .milliseconds(340), execute: work)
                        }
                    } else {
                        pendingFn?.cancel()
                        pendingFn = nil
                        commit(Shortcut(key))
                    }
                } else {
                    pendingFn?.cancel()
                    pendingFn = nil
                    candidate = nil
                }
            } else {
                pendingFn?.cancel()
                pendingFn = nil
                candidate = nil
            }
        }

        private func commit(_ shortcut: Shortcut) {
            if !shortcut.valid {
                issue = .missingModifier
            } else if config?.onChange(shortcut) == true {
                stop()
                return
            } else {
                issue = .conflict
            }
            updateLabel()
        }
    }
}
