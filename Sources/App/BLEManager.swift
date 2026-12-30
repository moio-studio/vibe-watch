import CoreBluetooth
import Foundation
import WatchCore

/// CoreBluetooth central that discovers "Vibe Watch", subscribes to button gesture
/// notifications, and writes shortcut legends / press flashes back to the watch LCD.
@MainActor
final class BLEManager: NSObject {
    private let serviceUUID = CBUUID(string: WatchProtocol.serviceUUID)
    private let notifyUUID = CBUUID(string: WatchProtocol.notifyUUID)
    private let writeUUID = CBUUID(string: WatchProtocol.writeUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var pendingLegendLines: [String]?
    private var active = false

    private let onStatus: (WatchStatus) -> Void
    private let onGesture: (TapAction) -> Void
    private let onBattery: (Int) -> Void

    init(
        onStatus: @escaping (WatchStatus) -> Void,
        onGesture: @escaping (TapAction) -> Void,
        onBattery: @escaping (Int) -> Void
    ) {
        self.onStatus = onStatus
        self.onGesture = onGesture
        self.onBattery = onBattery
        super.init()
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
        central?.stopScan()
        if let peripheral {
            central?.cancelPeripheralConnection(peripheral)
        }
        peripheral = nil
        writeCharacteristic = nil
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
        guard let peripheral, peripheral.state == .connected,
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
            onStatus(.bluetoothOff)
        case .unauthorized:
            onStatus(.bluetoothUnauthorized)
        case .unsupported, .resetting, .unknown:
            onStatus(.connecting)
        @unknown default:
            onStatus(.scanning)
        }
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
            let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            watchLog.notice(
                "Discovered Vibe Watch: \(peripheral.identifier.uuidString, privacy: .public) localName=\(localName ?? "-", privacy: .public) peripheralName=\(peripheral.name ?? "-", privacy: .public)"
            )
            self.peripheral = peripheral
            peripheral.delegate = self
            central.stopScan()
            self.onStatus(.connecting)
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didConnect peripheral: CBPeripheral
    ) {
        Task { @MainActor in
            guard self.active else {
                central.cancelPeripheralConnection(peripheral)
                return
            }
            watchLog.notice("Connected to Vibe Watch")
            self.onStatus(.connected)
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
            self.peripheral = nil
            self.writeCharacteristic = nil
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
            self.peripheral = nil
            self.writeCharacteristic = nil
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
            guard error == nil, let services = peripheral.services else { return }
            for service in services where service.uuid == self.serviceUUID {
                peripheral.discoverCharacteristics(
                    [self.notifyUUID, self.writeUUID], for: service)
            }
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        Task { @MainActor in
            guard error == nil, let chars = service.characteristics else { return }
            for char in chars {
                if char.uuid == self.notifyUUID {
                    peripheral.setNotifyValue(true, for: char)
                } else if char.uuid == self.writeUUID {
                    self.writeCharacteristic = char
                    if let lines = self.pendingLegendLines {
                        self.sendLinesIfReady(lines)
                    }
                }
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
