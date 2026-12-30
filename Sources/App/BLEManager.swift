import CoreBluetooth
import Foundation
import WatchCore

/// CoreBluetooth central that discovers "Vibe Watch", subscribes to button gesture
/// notifications, and writes shortcut legends / press flashes back to the watch LCD.
@MainActor
final class BLEManager: NSObject {
    static let setupTimeoutSeconds: UInt64 = 10

    private let serviceUUID = CBUUID(string: WatchProtocol.serviceUUID)
    private let notifyUUID = CBUUID(string: WatchProtocol.notifyUUID)
    private let writeUUID = CBUUID(string: WatchProtocol.writeUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyReady = false
    private var setupTimeoutTask: Task<Void, Never>?
    private var rescanTask: Task<Void, Never>?
    private var pendingLegendLines: [String]?
    private var active = false
    private(set) var pinnedWatchID: String?

    private let onStatus: (WatchStatus) -> Void
    private let onGesture: (TapAction) -> Void
    private let onBattery: (Int) -> Void
    private let onPinWatch: (String) -> Void

    init(
        pinnedWatchID: String?,
        onStatus: @escaping (WatchStatus) -> Void,
        onGesture: @escaping (TapAction) -> Void,
        onBattery: @escaping (Int) -> Void,
        onPinWatch: @escaping (String) -> Void
    ) {
        self.pinnedWatchID = pinnedWatchID
        self.onStatus = onStatus
        self.onGesture = onGesture
        self.onBattery = onBattery
        self.onPinWatch = onPinWatch
        super.init()
    }

    func setPinnedWatchID(_ id: String?) {
        pinnedWatchID = id
        if id == nil, active {
            // Re-scan cleanly so a newly selected watch can be pinned.
            stop()
            start()
        }
    }

    func start() {
        active = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
            return
        }
        evaluateCentralState()
    }

    func stop() {
        active = false
        cancelTimers()
        central?.stopScan()
        if let peripheral {
            central?.cancelPeripheralConnection(peripheral)
        }
        resetConnectionState()
        onStatus(.paused)
    }

    func syncLegends(_ lines: [String]) {
        pendingLegendLines = lines
        sendLinesIfReady(lines)
    }

    func sendFlash(_ action: TapAction, sent: Bool) {
        let line = WatchProtocol.encodeFlash(action, sent: sent)
        sendLinesIfReady([line])
    }

    private func sendLinesIfReady(_ lines: [String]) {
        guard notifyReady,
            let peripheral, peripheral.state == .connected,
            let writeChar = writeCharacteristic
        else { return }
        let maxLen = peripheral.maximumWriteValueLength(for: .withoutResponse)
        let chunks = WatchProtocol.chunkLines(lines, maxBytes: maxLen)
        let writeType: CBCharacteristicWriteType =
            writeChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        for chunk in chunks {
            peripheral.writeValue(chunk, for: writeChar, type: writeType)
        }
    }

    private func evaluateCentralState() {
        guard active, let central else { return }
        switch central.state {
        case .poweredOn:
            if peripheral == nil {
                onStatus(.scanning)
                central.scanForPeripherals(
                    withServices: [serviceUUID],
                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            }
        case .poweredOff:
            cancelTimers()
            onStatus(.bluetoothOff)
        case .unauthorized:
            cancelTimers()
            onStatus(.bluetoothUnauthorized)
        case .unsupported, .resetting, .unknown:
            onStatus(.connecting)
        @unknown default:
            onStatus(.scanning)
        }
    }

    private func startSetupTimeout(for target: CBPeripheral) {
        setupTimeoutTask?.cancel()
        setupTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.setupTimeoutSeconds * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.active, self.peripheral === target, !self.notifyReady else { return }
            self.abortAndRescan(target, reason: "setup timeout after \(Self.setupTimeoutSeconds)s")
        }
    }

    private func abortAndRescan(_ target: CBPeripheral, reason: String) {
        watchLog.notice("Aborting Vibe Watch connection (\(reason, privacy: .public)); rescanning")
        cancelTimers()
        if self.peripheral === target {
            resetConnectionState()
        }
        central?.cancelPeripheralConnection(target)
        guard active else {
            onStatus(.paused)
            return
        }
        onStatus(.scanning)
        rescanTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.evaluateCentralState()
        }
    }

    private func resetConnectionState() {
        peripheral = nil
        writeCharacteristic = nil
        notifyReady = false
    }

    private func cancelTimers() {
        setupTimeoutTask?.cancel()
        setupTimeoutTask = nil
        rescanTask?.cancel()
        rescanTask = nil
    }
}

extension BLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            self.evaluateCentralState()
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        Task { @MainActor in
            guard self.active, self.peripheral == nil else { return }
            // The scan is already filtered by service UUID. Do not filter by name:
            // macOS may keep a stale cached peripheral.name from a previous firmware.
            let identifier = peripheral.identifier.uuidString
            if let pinned = self.pinnedWatchID, pinned != identifier {
                watchLog.notice(
                    "Ignoring unpinned Vibe Watch candidate: \(identifier, privacy: .public) (pinned=\(pinned, privacy: .public))"
                )
                return
            }
            let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            watchLog.notice(
                "Discovered Vibe Watch: \(identifier, privacy: .public) localName=\(localName ?? "-", privacy: .public) peripheralName=\(peripheral.name ?? "-", privacy: .public)"
            )
            self.rescanTask?.cancel()
            self.rescanTask = nil
            self.peripheral = peripheral
            self.writeCharacteristic = nil
            self.notifyReady = false
            peripheral.delegate = self
            central.stopScan()
            self.onStatus(.connecting)
            self.startSetupTimeout(for: peripheral)
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didConnect peripheral: CBPeripheral
    ) {
        Task { @MainActor in
            guard self.active, self.peripheral === peripheral else {
                central.cancelPeripheralConnection(peripheral)
                return
            }
            watchLog.notice("Connected to Vibe Watch; discovering GATT services")
            self.onStatus(.connecting)
            peripheral.discoverServices([self.serviceUUID])
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            watchLog.notice(
                "Failed to connect to Vibe Watch: \(String(describing: error), privacy: .public)")
            guard self.peripheral === peripheral else { return }
            self.cancelTimers()
            self.resetConnectionState()
            self.evaluateCentralState()
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        Task { @MainActor in
            watchLog.notice(
                "Disconnected from Vibe Watch: \(String(describing: error), privacy: .public)")
            guard self.peripheral === peripheral else { return }
            self.cancelTimers()
            self.resetConnectionState()
            if self.active {
                self.evaluateCentralState()
            } else {
                self.onStatus(.paused)
            }
        }
    }
}

extension BLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(
        _ peripheral: CBPeripheral, didDiscoverServices error: Error?
    ) {
        Task { @MainActor in
            guard self.active, self.peripheral === peripheral else { return }
            guard error == nil,
                let service = peripheral.services?.first(where: { $0.uuid == self.serviceUUID })
            else {
                self.abortAndRescan(
                    peripheral,
                    reason: "service discovery failed: \(String(describing: error))")
                return
            }
            peripheral.discoverCharacteristics(
                [self.notifyUUID, self.writeUUID], for: service)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        Task { @MainActor in
            guard self.active, self.peripheral === peripheral else { return }
            guard error == nil, let chars = service.characteristics else {
                self.abortAndRescan(
                    peripheral,
                    reason: "characteristic discovery failed: \(String(describing: error))")
                return
            }
            var foundNotify: CBCharacteristic?
            for char in chars {
                if char.uuid == self.notifyUUID {
                    foundNotify = char
                } else if char.uuid == self.writeUUID {
                    self.writeCharacteristic = char
                }
            }
            guard let notifyChar = foundNotify else {
                self.abortAndRescan(peripheral, reason: "notify characteristic missing")
                return
            }
            peripheral.setNotifyValue(true, for: notifyChar)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        Task { @MainActor in
            guard self.active, self.peripheral === peripheral,
                characteristic.uuid == self.notifyUUID
            else { return }
            guard error == nil, characteristic.isNotifying else {
                self.abortAndRescan(
                    peripheral,
                    reason: "notify enable failed: \(String(describing: error))")
                return
            }
            self.setupTimeoutTask?.cancel()
            self.setupTimeoutTask = nil
            self.notifyReady = true
            let identifier = peripheral.identifier.uuidString
            if self.pinnedWatchID == nil {
                self.pinnedWatchID = identifier
                self.onPinWatch(identifier)
                watchLog.notice("Pinned Vibe Watch identifier: \(identifier, privacy: .public)")
            }
            watchLog.notice("Vibe Watch ready (notifications enabled)")
            self.onStatus(.connected)
            if let lines = self.pendingLegendLines {
                self.sendLinesIfReady(lines)
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        Task { @MainActor in
            guard characteristic.uuid == self.notifyUUID,
                let event = WatchProtocol.decode(data)
            else { return }
            switch event {
            case .gesture(let action):
                self.onGesture(action)
            case .battery(let pct):
                self.onBattery(pct)
            }
        }
    }
}
