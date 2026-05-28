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

                if !manager.discoveredDevices.isEmpty {
                    deviceListSection
                    Divider()
                }

                logSection

                Divider()

                actionButtons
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
                Text(manager.connectionState.label)
                    .font(.subheadline.weight(.semibold))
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

    // MARK: - Buttons

    private var actionButtons: some View {
        HStack(spacing: 10) {

            Button {
                manager.scan()
            } label: {
                Label(manager.isScanning ? "Scanning..." : "Scan", systemImage: "antenna.radiowaves.left.and.right")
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

            Button(role: .destructive) {
                manager.powerOff()
            } label: {
                Label("Power Off", systemImage: "power")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(manager.connectionState != .connected)
        }
    }
}

#Preview {
    ContentView()
}
