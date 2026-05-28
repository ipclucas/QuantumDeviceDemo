//
//  DeviceManager.swift
//  QuantumDeviceDemo
//

import Foundation
import QuantumSDK
import CoreBluetooth
import Combine

private let kDeveloperKey = "LZ2DfYZw/+Uo3fRXZt3xdpAXpseodA4Qd0dZlZ/jcfhXae7i8efeBSaEg9ndjwDbg0Yw71ib653nvV8LNaCc6A=="

final class DeviceManager: NSObject, ObservableObject {

    static let shared = DeviceManager()

    nonisolated(unsafe) private let sdk = IPCDTDevices.sharedDevice()!

    @Published var connectionState: ConnectionState = .disconnected
    @Published var discoveredDevices: [CBPeripheral] = []
    @Published var isScanning = false
    @Published var logs: [String] = []

    private let savedUUIDKey = "qdemo_device_uuid"
    private let savedNameKey = "qdemo_device_name"

    var savedDeviceName: String? {
        UserDefaults.standard.string(forKey: savedNameKey)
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
}

// MARK: - IPCDTDeviceDelegate

extension DeviceManager: IPCDTDeviceDelegate {

    nonisolated func connectionState(_ state: Int32) {
        switch state {
        case CONN_STATES.CONNECTED.rawValue:
            appendLog("Device connected")
            Task { @MainActor [weak self] in self?.connectionState = .connected }
        case CONN_STATES.DISCONNECTED.rawValue:
            appendLog("Device disconnected")
            Task { @MainActor [weak self] in self?.connectionState = .disconnected }
        case CONN_STATES.CONNECTING.rawValue:
            appendLog("Connecting...")
            Task { @MainActor [weak self] in self?.connectionState = .connecting }
        default:
            appendLog("Unknown connection state: \(state)")
        }
    }
}
