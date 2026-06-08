//
//  DeviceManager.swift
//  QuantumDeviceDemo
//

import Foundation
import QuantumSDK
import CoreBluetooth
import Combine

private let kDeveloperKey = "LZ2DfYZw/+Uo3fRXZt3xdpAXpseodA4Qd0dZlZ/jcfhXae7i8efeBSaEg9ndjwDbg0Yw71ib653nvV8LNaCc6A=="

struct ConnectedDeviceInfo {
    let name: String
    let serial: String
    let firmware: String
    let hardware: String
    let connectionType: String
}

final class DeviceManager: NSObject, ObservableObject {

    static let shared = DeviceManager()

    nonisolated(unsafe) private let sdk = IPCDTDevices.sharedDevice()!

    @Published var connectionState: ConnectionState = .disconnected
    @Published var discoveredDevices: [CBPeripheral] = []
    @Published var isScanning = false
    @Published var logs: [String] = []
    @Published var autoReconnect = false
    @Published var connectedSeconds = 0
    @Published var deviceInfo: ConnectedDeviceInfo? = nil

    private let savedUUIDKey = "qdemo_device_uuid"
    private let savedNameKey = "qdemo_device_name"

    private var lastConnectedDeviceType: SUPPORTED_DEVICE_TYPES = .DEVICE_TYPE_PINPAD
    private var connectionTimerTask: Task<Void, Never>? = nil
    private var powerCycleStartTime: Date? = nil

    var savedDeviceName: String? {
        UserDefaults.standard.string(forKey: savedNameKey)
    }

    var connectedDurationString: String {
        let h = connectedSeconds / 3600
        let m = (connectedSeconds % 3600) / 60
        let s = connectedSeconds % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    enum ConnectionState: Equatable {
        case disconnected, connecting, connected

        var label: String {
            switch self {
            case .disconnected: "Disconnected"
            case .connecting:   "Connecting..."
            case .connected:    "Connected"
            }
        }
    }

    override init() {
        super.init()
        if let ipciq = IPCIQ.register() {
            try? ipciq.setDeveloperKey(kDeveloperKey)
        }
        sdk.addDelegate(self)
        sdk.connect()
        appendLog("SDK initialized")
    }

    // MARK: - Logging

    nonisolated func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let entry = "[\(formatter.string(from: Date()))] \(message)"
        print("[QuantumDeviceDemo] \(entry)")
        Task { @MainActor [weak self] in
            self?.logs.insert(entry, at: 0)
            if let count = self?.logs.count, count > 200 {
                self?.logs = Array(self?.logs.prefix(200) ?? [])
            }
        }
    }

    func clearLogs() {
        logs = []
    }

    // MARK: - Scan

    func scan() {
        discoveredDevices = []
        isScanning = true
        appendLog("Starting BLE scan...")

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let found = try self.sdk.btleDiscoverSupportedDevices(
                    BLUETOOTH_FILTER.ALL.rawValue,
                    stopOnFound: false
                )
                await MainActor.run { [weak self] in
                    self?.discoveredDevices = found
                    self?.isScanning = false
                }
                self.appendLog("Scan complete — \(found.count) device(s) found")
            } catch {
                await MainActor.run { [weak self] in self?.isScanning = false }
                self.appendLog("Scan error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Connect

    func connect(to peripheral: CBPeripheral) {
        let name = peripheral.name ?? peripheral.identifier.uuidString
        appendLog("Connecting to \(name)...")

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                try self.sdk.btleConnect(toDevice: peripheral)
                // Save for future reconnects
                await MainActor.run { [weak self] in
                    UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: self?.savedUUIDKey ?? "")
                    UserDefaults.standard.set(name, forKey: self?.savedNameKey ?? "")
                }
            } catch {
                self.appendLog("Connect failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Reconnect to last known device
    // Uses btleGetKnownDevice so the device doesn't need to be rediscovered —
    // as long as it's been seen by iOS BT before it will be found immediately.

    func connectToLast() {
        guard let uuidStr = UserDefaults.standard.string(forKey: savedUUIDKey),
              let uuid = UUID(uuidString: uuidStr) else {
            appendLog("No previously paired device on record — scan first")
            return
        }
        let name = UserDefaults.standard.string(forKey: savedNameKey) ?? uuidStr
        appendLog("Reconnecting to \(name)...")

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let peripheral = try self.sdk.btleGetKnownDevice(with: uuid)
                try self.sdk.btleConnect(toDevice: peripheral)
            } catch {
                self.appendLog("Reconnect failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Power Off
    // Sends the firmware power-off command.

    func powerOff() {
        appendLog("Sending power off command...")
        do {
            try sdk.sysPowerOff()
            appendLog("Power off command sent — device shutting down")
        } catch {
            appendLog("Power off failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Power Cycle
    // Powers the device off and automatically reconnects once it comes back up.
    // Records the full round-trip time from power off to reconnected.

    func powerCycle() {
        powerCycleStartTime = Date()
        autoReconnect = true
        appendLog("Power cycle started — waiting for device to come back up...")
        powerOff()
    }

    // MARK: - Auto-reconnect

    private func scheduleAutoReconnect() {
        appendLog("Auto-reconnect scheduled in 3s...")
        Task.detached(priority: .userInitiated) { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            await MainActor.run { [weak self] in
                self?.connectToLast()
            }
        }
    }

    // MARK: - Connection Timer

    private func startConnectionTimer() {
        connectionTimerTask?.cancel()
        connectedSeconds = 0
        connectionTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                await MainActor.run { [weak self] in
                    self?.connectedSeconds += 1
                }
            }
        }
    }

    private func stopConnectionTimer() {
        connectionTimerTask?.cancel()
        connectionTimerTask = nil
        connectedSeconds = 0
    }

    // MARK: - Device Info

    private func fetchDeviceInfo(deviceType: SUPPORTED_DEVICE_TYPES) {
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            guard let info = try? self.sdk.getConnectedDeviceInfo(deviceType) else { return }

            let connectionTypeName: String
            switch info.connectionType {
            case .CONNECTION_ACCESSORY: connectionTypeName = "Accessory"
            case .CONNECTION_BLUETOOTHLE: connectionTypeName = "BLE"
            case .CONNECTION_BLUETOOTH: connectionTypeName = "Bluetooth"
            case .CONNECTION_TCPIP: connectionTypeName = "TCP/IP"
            default: connectionTypeName = "Unknown"
            }

            let deviceInfo = ConnectedDeviceInfo(
                name: info.name ?? "—",
                serial: info.serialNumber ?? "—",
                firmware: info.firmwareRevision ?? "—",
                hardware: info.hardwareRevision ?? "—",
                connectionType: connectionTypeName
            )

            await MainActor.run { [weak self] in
                self?.deviceInfo = deviceInfo
                self?.appendLog("Device info — \(deviceInfo.name)  SN: \(deviceInfo.serial)  FW: \(deviceInfo.firmware)  via \(deviceInfo.connectionType)")
            }
        }
    }
}

// MARK: - IPCDTDeviceDelegate

extension DeviceManager: IPCDTDeviceDelegate {

    nonisolated func connectionState(_ state: Int32) {
        switch state {
        case CONN_STATES.CONNECTED.rawValue:
            appendLog("Device connected")
            Task { @MainActor [weak self] in
                self?.connectionState = .connected
                self?.startConnectionTimer()
            }

        case CONN_STATES.CONNECTING.rawValue:
            appendLog("Connecting...")
            Task { @MainActor [weak self] in
                self?.connectionState = .connecting
            }

        case CONN_STATES.DISCONNECTED.rawValue:
            appendLog("Device disconnected")
            Task { @MainActor [weak self] in
                self?.connectionState = .disconnected
            }

        default:
            appendLog("Unknown connection state: \(state)")
        }
    }

    // Typed variant — captures device type and fetches device info on connect
    nonisolated func connectionState(_ state: Int32, type deviceType: SUPPORTED_DEVICE_TYPES) {
        guard state == CONN_STATES.CONNECTED.rawValue else { return }
        Task { @MainActor [weak self] in
            self?.lastConnectedDeviceType = deviceType

            if let start = self?.powerCycleStartTime {
                let elapsed = Date().timeIntervalSince(start)
                self?.appendLog(String(format: "Power cycle complete — reconnected in %.1fs", elapsed))
                self?.powerCycleStartTime = nil
            }
        }
        fetchDeviceInfo(deviceType: deviceType)
    }

    // MARK: Raw BLE-level callbacks

    nonisolated func bluetoothLEDeviceConnected(_ device: CBPeripheral) {
        appendLog("BLE connected: \(device.name ?? device.identifier.uuidString)")
    }

    nonisolated func bluetoothLEDeviceDisconnected(_ device: CBPeripheral) {
        appendLog("BLE disconnected: \(device.name ?? device.identifier.uuidString)")
        Task { @MainActor [weak self] in
            guard let self else { return }

            if let start = self.powerCycleStartTime {
                let elapsed = Date().timeIntervalSince(start)
                self.appendLog(String(format: "Power cycle — device offline (%.1fs so far)", elapsed))
            }

            self.connectionState = .connecting
            self.stopConnectionTimer()
            self.deviceInfo = nil

            // If a power cycle is in progress the SDK's internal reconnect won't succeed
            // after a full power-off, so schedule our own attempt.
            if self.powerCycleStartTime != nil || self.autoReconnect {
                self.scheduleAutoReconnect()
            }
        }
    }
}
