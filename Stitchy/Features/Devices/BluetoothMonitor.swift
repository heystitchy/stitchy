// SPDX-License-Identifier: GPL-3.0-or-later
import IOBluetooth
import Observation
import SwiftUI

/// Bluetooth connections via IOBluetooth's public connect/disconnect
/// notifications (event-driven). macOS asks once for Bluetooth access.
/// Battery levels of AirPods and similar aren't exposed by public API, so
/// they aren't shown.
@MainActor @Observable
final class BluetoothMonitor: NSObject {
    struct Device: Identifiable, Equatable {
        let id: String
        let name: String
        let symbol: String
    }

    private(set) var connected: [Device] = []
    @ObservationIgnored var onEvent: ((ActivityEvent) -> Void)?
    @ObservationIgnored private var connectNote: IOBluetoothUserNotification?
    @ObservationIgnored private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    @ObservationIgnored private var announcing = false
    @ObservationIgnored private var batteryWatches: [String: Task<Void, Never>] = [:]

    func start() {
        guard connectNote == nil else { return }
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(didConnect(_:device:)))
        // The registration replays already-connected devices; don't announce those.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.announcing = true
        }
    }

    func stop() {
        connectNote?.unregister()
        connectNote = nil
        disconnectNotes.values.forEach { $0.unregister() }
        disconnectNotes.removeAll()
        batteryWatches.values.forEach { $0.cancel() }
        batteryWatches.removeAll()
        connected.removeAll()
        announcing = false
    }

    @objc nonisolated private func didConnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let info = Self.describe(device)
        // Usually the main thread, but macOS can deliver from a CoreBluetooth queue
        // (assuming main there crashed the app). The box carries the device across.
        let box = UncheckedBox(device)
        Self.onMain { [self] in
            let device = box.value
            guard !connected.contains(where: { $0.id == info.id }) else { return }
            connected.append(info)
            disconnectNotes[info.id] = device.register(forDisconnectNotification: self, selector: #selector(didDisconnect(_:device:)))
            if Self.isAudio(info) {
                // Headphones: one card with the battery ring (no plain "Connected" first), then a watch for low battery.
                watchBattery(of: info, announce: announcing)
            } else if announcing {
                onEvent?(ActivityEvent(symbol: info.symbol, tint: .accent, title: info.name, detail: "Connected", tab: .home, pill: true))
            }
        }
    }

    /// Runs `body` on the main actor: right away on the main thread, otherwise queued there.
    nonisolated private static func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated(body) } else { DispatchQueue.main.async(execute: body) }
    }

    // MARK: Headphone battery

    nonisolated static func isAudio(_ d: Device) -> Bool {
        d.symbol == "earbuds" || d.symbol == "headphones"
    }

    /// AirPods/Beats report battery a moment after connecting; macOS exposes it
    /// through `system_profiler SPBluetoothDataType` (public tool, read-only).
    /// On connect: a card with the battery as a ring (or plain "Connected" if macOS has no level yet).
    /// While connected: checks every 5 minutes and warns once each time the level drops past 20 % and 10 %.
    private func watchBattery(of device: Device, announce: Bool) {
        batteryWatches[device.id]?.cancel()
        batteryWatches[device.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            var last = await Self.batteryLevels(named: device.name)
            guard let self, !Task.isCancelled else { return }
            if announce {
                if let levels = last {
                    self.onEvent?(ActivityEvent(symbol: device.symbol, tint: Self.tint(levels.lowest), title: device.name,
                                                detail: levels.text, trailing: "\(levels.lowest)%", tab: .home, alertDuration: 4, pill: true))
                } else {
                    self.onEvent?(ActivityEvent(symbol: device.symbol, tint: .accent, title: device.name, detail: "Connected", tab: .home, pill: true))
                }
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled, let now = await Self.batteryLevels(named: device.name) else { continue }
                if let before = last, Self.crossedLow(from: before.lowest, to: now.lowest) {
                    self.onEvent?(ActivityEvent(symbol: device.symbol, tint: .red, title: device.name,
                                                detail: "Low Battery · \(now.text)", trailing: "\(now.lowest)%", tab: .home, alertDuration: 5, pill: true))
                }
                last = now
            }
        }
    }

    nonisolated static func tint(_ level: Int) -> Color { level <= 20 ? .red : .green }

    /// True when a level falls to or below 20 % or 10 % since the last reading.
    nonisolated static func crossedLow(from old: Int, to new: Int) -> Bool {
        [20, 10].contains { new <= $0 && old > $0 }
    }

    struct BatteryLevels: Equatable {
        var left: Int?, right: Int?, caseLevel: Int?, main: Int?
        var lowest: Int { [left, right, main].compactMap { $0 }.min() ?? caseLevel ?? 0 }
        var text: String {
            var parts: [String] = []
            if let left { parts.append("L \(left)%") }
            if let right { parts.append("R \(right)%") }
            if let main { parts.append("\(main)%") }
            if let caseLevel { parts.append("Case \(caseLevel)%") }
            return parts.joined(separator: " · ")
        }
    }

    nonisolated static func batteryLevels(named name: String) async -> BatteryLevels? {
        let json: Data? = await withCheckedContinuation { c in
            DispatchQueue.global(qos: .utility).async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
                p.arguments = ["SPBluetoothDataType", "-json"]
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { c.resume(returning: nil); return }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                c.resume(returning: data)
            }
        }
        return json.flatMap { parseBattery($0, name: name) }
    }

    /// Reads "device_batteryLevel*" for the named connected device.
    nonisolated static func parseBattery(_ data: Data, name: String) -> BatteryLevels? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        for controller in controllers {
            for entry in controller["device_connected"] as? [[String: Any]] ?? [] {
                guard let props = entry[name] as? [String: Any] else { continue }
                func level(_ key: String) -> Int? { (props[key] as? String).flatMap { Int($0.filter(\.isNumber)) } }
                let levels = BatteryLevels(left: level("device_batteryLevelLeft"), right: level("device_batteryLevelRight"),
                                           caseLevel: level("device_batteryLevelCase"), main: level("device_batteryLevelMain"))
                return levels.text.isEmpty ? nil : levels
            }
        }
        return nil
    }

    @objc nonisolated private func didDisconnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let id = device.addressString ?? ""
        Self.onMain { [self] in
            guard let device = connected.first(where: { $0.id == id }) else { return }
            connected.removeAll { $0.id == id }
            disconnectNotes.removeValue(forKey: id)?.unregister()
            batteryWatches.removeValue(forKey: id)?.cancel()
            onEvent?(ActivityEvent(symbol: device.symbol, tint: .gray, title: device.name, detail: "Disconnected", tab: .home, pill: true))
        }
    }

    nonisolated static func describe(_ device: IOBluetoothDevice) -> Device {
        let name = device.name ?? "Bluetooth Device"
        return Device(id: device.addressString ?? name, name: name,
                      symbol: symbol(name: name, major: device.deviceClassMajor, minor: device.deviceClassMinor))
    }

    /// SF Symbol from the device name and Bluetooth class of device.
    nonisolated static func symbol(name: String, major: BluetoothDeviceClassMajor, minor: BluetoothDeviceClassMinor) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "headphones" }
        if n.contains("airpods pro") { return "earbuds" }
        if n.contains("airpods") { return "earbuds" }
        if n.contains("beats") { return "headphones" }
        if n.contains("keyboard") { return "keyboard" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("mouse") { return "computermouse" }
        if n.contains("watch") { return "watch.analog" }
        switch major {
        case 0x04: return "headphones"                      // audio/video
        case 0x05: return minor & 0x10 != 0 ? "keyboard" : "computermouse"   // peripheral
        case 0x02: return "smartphone"
        case 0x01: return "laptopcomputer"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

/// Carries a non-Sendable reference across an isolation boundary when the
/// caller guarantees it stays on one thread.
struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
