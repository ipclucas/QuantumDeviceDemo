//
//  ContentView.swift
//  QuantumDeviceDemo
//

import SwiftUI
import CoreBluetooth

struct ContentView: View {

    @StateObject private var manager = DeviceManager.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                statusSection
                    .padding()

                Divider()

                if let info = manager.deviceInfo {
                    deviceInfoSection(info)
                    Divider()
                }

                if !manager.discoveredDevices.isEmpty && manager.connectionState != .connected {
                    deviceListSection
                    Divider()
                }

                logSection

                Divider()

                controlsSection
                    .padding()
            }
            .navigationTitle("Quantum Device Demo")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor)
                .frame(width: 12, height: 12)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(manager.connectionState.label)
                        .font(.subheadline.weight(.semibold))
                    if manager.connectionState == .connected {
                        Text("· \(manager.connectedDurationString)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                if let name = manager.savedDeviceName,
                   manager.connectionState == .disconnected {
                    Text("Last paired: \(name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if manager.isScanning {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Scanning...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusColor: Color {
        switch manager.connectionState {
        case .disconnected: .red
        case .connecting:   .orange
        case .connected:    .green
        }
    }

    // MARK: - Device Info

    private func deviceInfoSection(_ info: ConnectedDeviceInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DEVICE INFO")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.vertical, 8)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    deviceInfoCell(label: "Name", value: info.name)
                    deviceInfoCell(label: "Connection", value: info.connectionType)
                }
                GridRow {
                    deviceInfoCell(label: "Serial", value: info.serial)
                    deviceInfoCell(label: "Firmware", value: info.firmware)
                }
                GridRow {
                    deviceInfoCell(label: "Hardware", value: info.hardware)
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 10)
        }
    }

    private func deviceInfoCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
        }
    }

    // MARK: - Device List

    private var deviceListSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DISCOVERED DEVICES")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.vertical, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(manager.discoveredDevices, id: \.identifier) { device in
                        Button {
                            manager.connect(to: device)
                        } label: {
                            HStack {
                                Image(systemName: "sensor.tag.radiowaves.forward")
                                    .foregroundStyle(.blue)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name ?? "Unknown Device")
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(device.identifier.uuidString)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 10)
                        }
                        Divider()
                            .padding(.leading, 52)
                    }
                }
            }
            .frame(maxHeight: 180)
        }
    }

    // MARK: - Log

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("LOG")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") {
                    manager.clearLogs()
                }
                .font(.caption)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(manager.logs.enumerated()), id: \.offset) { _, entry in
                        Text(entry)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Controls

    private var controlsSection: some View {
        VStack(spacing: 10) {

            // Row 1: scan + reconnect
            HStack(spacing: 10) {
                Button {
                    manager.scan()
                } label: {
                    Label(manager.isScanning ? "Scanning..." : "Scan",
                          systemImage: "antenna.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.blue)
                .disabled(manager.isScanning)

                Button {
                    manager.connectToLast()
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.green)
                .disabled(manager.isScanning || manager.connectionState == .connected)
            }

            // Row 2: power controls — only shown when connected
            if manager.connectionState == .connected {
                HStack(spacing: 10) {
                    Button(role: .destructive) {
                        manager.powerOff()
                    } label: {
                        Label("Power Off", systemImage: "power")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        manager.powerCycle()
                    } label: {
                        Label("Power Cycle", systemImage: "arrow.trianglehead.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Auto-reconnect toggle
            Toggle(isOn: $manager.autoReconnect) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Auto-Reconnect")
                        .font(.subheadline)
                    Text("Reconnects 3s after any disconnect")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 2)
        }
        .animation(.easeInOut(duration: 0.2), value: manager.connectionState)
    }
}

#Preview {
    ContentView()
}
