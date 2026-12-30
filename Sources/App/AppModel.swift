import AppKit
import Combine
import Foundation
import ServiceManagement
import WatchCore

@MainActor
final class AppModel: ObservableObject {
    @Published var language: AppLanguage
    @Published var bindings: Bindings
    static let autoStartKey = "autoStartListening"
    static let pinnedWatchKey = "trustedWatchUUID"

    static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return (short?.isEmpty == false) ? "v\(short!)" : "vdev"
    }

    static var appBuild: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "-"
    }

    @Published private(set) var running = false
    @Published private(set) var trusted = false
    @Published private(set) var postEventAllowed = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginError: String?
    @Published private(set) var pinnedWatchID: String?
    @Published private(set) var recording = false
    @Published private(set) var watchState: WatchStatus = .idle
    @Published private(set) var batteryPercent: Int?
    @Published private(set) var lastTrigger: TapAction?
    @Published private(set) var lastSent = true
    @Published private(set) var detectCount: UInt = 0
    @Published private(set) var triggerCount: UInt = 0
    @Published private(set) var lastPress: LivePress?
    @Published private var event: LastEvent = .none

    let preview: Bool
    private let defaults: UserDefaults?
    private var sleeping = false
    private var shuttingDown = false
    private var inMenu = false
    private var nextSend = 0

    private lazy var ble = BLEManager(
        pinnedWatchID: pinnedWatchID,
        onStatus: { [weak self] status in
            self?.watchState = status
            if status == .connected {
                self?.syncWatchLegends()
            }
        },
        onGesture: { [weak self] action in
            self?.handleWatchGesture(action)
        },
        onBattery: { [weak self] pct in
            self?.batteryPercent = pct
        },
        onPinWatch: { [weak self] identifier in
            guard let self else { return }
            self.pinnedWatchID = identifier
            self.defaults?.set(identifier, forKey: Self.pinnedWatchKey)
        }
    )

    init(preview: Bool = false, defaults: UserDefaults? = nil) {
        self.preview = preview
        let storage = preview ? nil : (defaults ?? UserDefaults.standard)
        self.defaults = storage
        language =
            storage?.string(forKey: AppLanguage.defaultsKey)
            .flatMap(AppLanguage.init(rawValue:)) ?? .preferred()
        bindings = storage.map(Bindings.load(from:)) ?? Bindings()
        pinnedWatchID = storage?.string(forKey: Self.pinnedWatchKey)
        if preview {
            watchState = .preview
            batteryPercent = 86
        } else {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            refresh()
            if defaults != nil && storage?.bool(forKey: Self.autoStartKey) == true && permitted && anyEnabled {
                running = true
                event = .listening
                updateConnection()
            }
        }
    }

    var watchStatusText: String { watchState.text(in: language) }
    var lastEventText: String { event.text(in: language) }
    var connected: Bool { watchState == .connected }
    var anyEnabled: Bool { TapAction.allCases.contains(where: bindings.enabled) }
    var permitted: Bool { postEventAllowed }

    private var active: Bool {
        running && !preview && !shuttingDown && !sleeping && !recording && permitted
    }

    var windowTitle: String {
        preview
            ? language.text("Vibe Watch · 预览", "Vibe Watch · Preview", ja: "Vibe Watch・プレビュー")
            : "Vibe Watch"
    }

    var summary: (text: String, color: ColorToken) {
        if preview { return (WatchStatus.preview.text(in: language), .blue) }
        if recording { return (WatchStatus.recordingShortcut.text(in: language), .blue) }
        if !running {
            return (!anyEnabled ? (WatchStatus.disabled.text(in: language), .gray)
                : (WatchStatus.paused.text(in: language), .gray))
        }
        switch watchState {
        case .connected: return (watchState.text(in: language), .green)
        case .bluetoothOff, .bluetoothUnauthorized: return (watchState.text(in: language), .amber)
        case .scanning, .connecting: return (watchState.text(in: language), .blue)
        default: return (watchState.text(in: language), .gray)
        }
    }

    enum ColorToken {
        case green, blue, amber, gray
    }

    var watchLegendStatus: String {
        if preview { return "PREVIEW" }
        if !running { return "PAUSED" }
        if !anyEnabled { return "OFF" }
        if !permitted { return "ACCESS" }
        return "READY"
    }

    func setLanguage(_ value: AppLanguage) {
        language = value
        defaults?.set(value.rawValue, forKey: AppLanguage.defaultsKey)
    }

    func refresh() {
        guard !preview, !shuttingDown else { return }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        let ax = Focus.axTrusted
        let post = Focus.postEventAllowed
        guard ax != trusted || post != postEventAllowed else { return }
        trusted = ax
        postEventAllowed = post
        if !permitted {
            running = false
            updateConnection()
        }
    }

    func requestAccess() {
        refresh()
        guard !preview, !shuttingDown else { return }
        Focus.request()
        if !Focus.allowed {
            if let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            ) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func toggle() {
        refresh()
        guard !preview, !shuttingDown, !recording else { return }
        if !running {
            guard anyEnabled else {
                event = .needsAction
                return
            }
            guard permitted else {
                requestAccess()
                return
            }
        }
        running.toggle()
        defaults?.set(running, forKey: Self.autoStartKey)
        updateConnection()
        event = running ? .listening : .paused
    }

    func forgetWatch() {
        pinnedWatchID = nil
        defaults?.removeObject(forKey: Self.pinnedWatchKey)
        guard !preview else { return }
        ble.setPinnedWatchID(nil)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !preview else { return }
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            launchAtLoginError = error.localizedDescription
            watchLog.notice("Launch at login update failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func suspend(_ paused: Bool) {
        sleeping = paused
        updateConnection()
    }

    func menuVisible(_ visible: Bool) {
        inMenu = visible
    }

    func setRecording(_ value: Bool) {
        recording = value
    }

    func setEnabled(_ enabled: Bool, for action: TapAction) {
        bindings.setEnabled(enabled, for: action)
        save()
    }

    @discardableResult
    func assign(_ shortcut: Shortcut, to action: TapAction) -> Bool {
        guard bindings.assign(shortcut, to: action) else {
            event = .invalidShortcut
            return false
        }
        save()
        return true
    }

    func assignPurpose(_ purpose: ActionPurpose, to action: TapAction) {
        switch bindings.assignOrSwap(purpose.shortcut, to: action) {
        case .invalid:
            event = .invalidShortcut
        case .assigned:
            save()
        case .swapped(let other):
            save()
            event = .swapped(other)
        }
    }

    func applyPreset(_ preset: ActionPreset) {
        bindings.apply(preset)
        save()
        event = .presetApplied(preset)
    }

    func reset() {
        bindings = Bindings()
        save()
        event = .reset
    }

    private func save() {
        if let defaults {
            bindings.save(to: defaults)
            event = .saved
        } else {
            event = .previewOnly
        }
        syncWatchLegends()
    }

    private func updateConnection() {
        guard !preview, !shuttingDown else { return }
        if running && !sleeping && anyEnabled && permitted {
            ble.start()
            syncWatchLegends()
        } else {
            ble.stop()
            watchState = running ? .disabled : .paused
        }
    }

    func syncWatchLegends() {
        guard !preview else { return }
        let lines = WatchProtocol.encodeLegends(
            bindings, status: watchLegendStatus, labelFor: { $0.watchLabel })
        ble.syncLegends(lines)
    }

    /// Simulates a watch button gesture in offline preview mode (never posts real keystrokes).
    func simulatePreviewPress(_ action: TapAction) {
        lastTrigger = action
        detectCount &+= 1
        if bindings.enabled(action) {
            let key = bindings[action]
            lastSent = true
            lastPress = LivePress(action: action, outcome: .preview(key), timestamp: Date())
            event = .previewOnly
        } else {
            lastSent = false
            lastPress = LivePress(action: action, outcome: .disabled, timestamp: Date())
        }
    }

    func handleWatchGesture(_ action: TapAction) {
        let now = uptimeMS()
        let isActive = active
        let isRunning = running
        let isRecording = recording
        let isPermitted = permitted
        let isTrusted = trusted
        let isPostAllowed = postEventAllowed
        watchLog.notice(
            "Gesture received: \(action.rawValue, privacy: .public) active=\(isActive, privacy: .public) running=\(isRunning, privacy: .public) recording=\(isRecording, privacy: .public) permitted=\(isPermitted, privacy: .public) ax=\(isTrusted, privacy: .public) postEvent=\(isPostAllowed, privacy: .public)"
        )
        guard active else {
            let reason: FocusBlockReason = !permitted ? .accessDenied : .noFocus
            didDetect(action, sent: false, outcome: .skipped(reason))
            ble.sendFlash(action, sent: false)
            return
        }
        guard bindings.enabled(action) else {
            didDetect(action, sent: false, outcome: .disabled)
            ble.sendFlash(action, sent: false)
            return
        }
        let key = bindings[action]
        guard now >= nextSend else {
            didDetect(action, sent: false, outcome: .skipped(.concurrentInput))
            ble.sendFlash(action, sent: false)
            return
        }
        let hit = Focus.locate(since: now, forFn: key.isFn)
        let sendReason: FocusBlockReason = hit.focus?.sendWithReason(key) ?? hit.reason
        guard sendReason == .none else {
            didDetect(action, sent: false, outcome: .skipped(sendReason))
            event = .inputChanged
            ble.sendFlash(action, sent: false)
            watchLog.notice(
                "Gesture \(action.rawValue, privacy: .public) skipped: \(String(describing: sendReason), privacy: .public)"
            )
            return
        }
        if key.isDoubleFn {
            nextSend = uptimeMS() + 165
        } else if key.isFn {
            nextSend = uptimeMS() + 25
        }
        didSend(action, key: key)
        ble.sendFlash(action, sent: true)
    }

    private func didDetect(_ action: TapAction, sent: Bool, outcome: PressOutcome) {
        lastTrigger = action
        lastSent = sent
        lastPress = LivePress(action: action, outcome: outcome, timestamp: Date())
        detectCount &+= 1
    }

    func didSend(_ action: TapAction, key: Shortcut) {
        event = .sent(key)
        didDetect(action, sent: true, outcome: .sent(key))
        triggerCount &+= 1
        watchLog.notice(
            "Gesture \(action.rawValue, privacy: .public) sent keycode=\(key.key, privacy: .public)"
        )
    }

    func stopForQuit() {
        shuttingDown = true
        running = false
        if !preview {
            ble.stop()
        }
    }
}
