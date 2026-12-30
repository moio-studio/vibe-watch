import AppKit
import Combine
import SwiftUI
import WatchCore

@main
final class MenuApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let delegate = MenuApp()
    private let instance = Instance()
    private let preview = CommandLine.arguments.contains("--preview")
    private lazy var model = AppModel(preview: preview)
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var window: NSWindow?
    private var languageObserver: AnyCancellable?
    private var sessionInactive = false
    private var asleep = false
    private var closing = false

    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            Self.check()
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard preview || instance.acquire() else {
            instance.activateOwner()
            NSApp.terminate(nil)
            return
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        languageObserver = model.$language.removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.window?.title = self.model.windowTitle
                self.updateIcon()
            }
        }
        updateIcon()
        show()
        guard !preview else { return }
        let center = NSWorkspace.shared.notificationCenter
        for event in [
            NSWorkspace.willSleepNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            center.addObserver(self, selector: #selector(workspaceChanged), name: event, object: nil)
        }
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                MenuApp.delegate.model.refresh()
                MenuApp.delegate.updateIcon()
            }
        }
    }

    @objc private func workspaceChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: asleep = true
        case NSWorkspace.didWakeNotification: asleep = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionInactive = false
        default: return
        }
        model.suspend(asleep || sessionInactive)
    }

    private func updateIcon() {
        let symbol =
            preview
            ? "applewatch"
            : (model.connected ? "applewatch.radiowaves.left.and.right" : "applewatch")
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Vibe Watch")
        item.button?.toolTip = "Vibe Watch \(AppModel.appVersion)\n" + model.watchStatusText
    }

    func menuWillOpen(_ menu: NSMenu) {
        model.menuVisible(true)
        menu.removeAllItems()
        func row(_ title: String, _ action: Selector? = nil, key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        let lang = model.language
        row("Vibe Watch \(AppModel.appVersion)")
        row(lang.text("手表状态", "Watch", ja: "Watch") + "    " + model.watchStatusText)
        menu.addItem(.separator())
        for action in TapAction.allCases {
            let key =
                model.bindings.enabled(action)
                ? model.bindings[action].keycaps(in: lang).joined()
                : lang.text("已关闭", "Off", ja: "オフ")
            row(action.title(lang) + "    " + key)
        }
        menu.addItem(.separator())
        row(lang.text("按键设置…", "Shortcuts…", ja: "ショートカット設定…"), #selector(show), key: ",")
        let picker = NSMenu()
        for language in AppLanguage.allCases {
            let choice = picker.addItem(
                withTitle: language.displayName,
                action: #selector(changeLanguage(_:)),
                keyEquivalent: ""
            )
            choice.target = self
            choice.representedObject = language.rawValue
            choice.state = language == lang ? .on : .off
        }
        let languageItem = menu.addItem(
            withTitle: lang.text("语言", "Language", ja: "言語"), action: nil, keyEquivalent: "")
        languageItem.submenu = picker
        if !preview {
            row(
                model.running
                    ? lang.text("暂停监听", "Pause", ja: "一時停止")
                    : lang.text("开始监听", "Start listening", ja: "開始"),
                #selector(toggle)
            )
        }
        row(
            lang.text("退出 Vibe Watch", "Quit Vibe Watch", ja: "Vibe Watch を終了"),
            #selector(quit), key: "q"
        )
    }

    func menuDidClose(_ menu: NSMenu) {
        model.menuVisible(false)
    }

    @objc private func changeLanguage(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String,
            let language = AppLanguage(rawValue: raw)
        else { return }
        model.setLanguage(language)
    }

    @objc private func toggle() {
        model.toggle()
        updateIcon()
    }

    @objc private func quit() {
        closing = true
        model.stopForQuit()
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stopForQuit()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    @objc func show() {
        if window == nil {
            window = Self.makeWindow(model: model)
        }
        window?.title = model.windowTitle
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func makeWindow(model: AppModel) -> NSWindow {
        let rect = NSRect(origin: .zero, size: Studio.size)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = model.windowTitle
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.078, green: 0.082, blue: 0.090, alpha: 1)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        let host = NSHostingView(rootView: SettingsView(model: model))
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.frame = rect
        window.contentView = host
        window.setContentSize(Studio.size)
        window.center()
        return window
    }
}
