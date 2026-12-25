// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreGraphics
import Observation

/// Reads the built-in display's brightness (0...1). Private DisplayServices call; returns 0 on success.
@_silgen_name("DisplayServicesGetBrightness")
private func DisplayServicesGetBrightness(_ display: CGDirectDisplayID, _ brightness: UnsafeMutablePointer<Float>) -> Int32

@_silgen_name("DisplayServicesSetBrightness")
private func DisplayServicesSetBrightness(_ display: CGDirectDisplayID, _ brightness: Float) -> Int32

/// Screen brightness changes for the System HUD.
///
/// Two sources:
///  - Brightness keys: a listen-only event tap for NX_SYSDEFINED media-key events
///    (NX_KEYTYPE_BRIGHTNESS_UP / _DOWN). The tap needs Accessibility; without it, polling alone still works.
///  - Everything else (Control Center slider, Displays settings): a light poll that ignores the
///    small drifts auto-brightness / the ambient light sensor causes.
@MainActor @Observable
final class BrightnessMonitor {
    private(set) var brightness: Float = 0
    /// Called with the new level when the user changed brightness.
    @ObservationIgnored var onChange: ((Float) -> Void)?
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var tapSource: CFRunLoopSource?
    @ObservationIgnored private var poll: Timer?
    @ObservationIgnored private var keyFollowUp: Task<Void, Never>?

    /// Smaller steps than this between polls are ambient-light drift, not the user.
    nonisolated static let pollThreshold: Float = 0.04
    nonisolated static let keyUp = 2     // NX_KEYTYPE_BRIGHTNESS_UP
    nonisolated static let keyDown = 3   // NX_KEYTYPE_BRIGHTNESS_DOWN

    nonisolated static func read() -> Float? {
        var value: Float = 0
        return DisplayServicesGetBrightness(CGMainDisplayID(), &value) == 0 ? value : nil
    }

    /// Sets brightness from Stitchy's own slider. Not announced (the slider shows the level).
    func set(_ value: Float) {
        let v = min(max(value, 0), 1)
        guard DisplayServicesSetBrightness(CGMainDisplayID(), v) == 0 else { return }
        brightness = v
    }

    /// Re-reads the level (for the slider when the HUD isn't running).
    func refresh() { if let v = Self.read() { brightness = v } }

    func start() {
        guard poll == nil, let initial = Self.read() else { return }   // nil: no adjustable display
        brightness = initial
        installTap()
        poll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(threshold: Self.pollThreshold) }
        }
        poll?.tolerance = 0.2
    }

    func stop() {
        poll?.invalidate()
        poll = nil
        keyFollowUp?.cancel()
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        tap = nil
        tapSource = nil
    }

    /// Reports a change bigger than `threshold`. Key presses use 0: every step counts, even at the ends.
    private func check(threshold: Float, force: Bool = false) {
        guard let value = Self.read() else { return }
        let moved = abs(value - brightness)
        guard force || moved > threshold else {
            if moved > 0 { brightness = value }   // follow the drift silently
            return
        }
        brightness = value
        onChange?(value)
    }

    fileprivate func brightnessKeyPressed() {
        // The display changes a moment after the key event; read again as it settles.
        keyFollowUp?.cancel()
        keyFollowUp = Task { [weak self] in
            for delay in [40, 120] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { return }
                self?.check(threshold: 0, force: delay == 40)
            }
        }
    }

    private func installTap() {
        let mask = CGEventMask(1) << CGEventMask(NSEvent.EventType.systemDefined.rawValue)   // NX_SYSDEFINED = 14
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: brightnessTapCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            islandLog.info("brightness: no event tap (Accessibility off); polling only")
            return
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        tapSource = source
    }

    fileprivate func reenableTap() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }

    /// NX_SYSDEFINED aux-control event → brightness key, if it is one (key-down only). Pure; tested.
    nonisolated static func brightnessKey(subtype: Int16, data1: Int) -> Int? {
        guard subtype == 8 else { return nil }   // NX_SUBTYPE_AUX_CONTROL_BUTTONS
        let key = (data1 & 0xFFFF_0000) >> 16
        let down = ((data1 & 0xFF00) >> 8) == 0xA
        return down && (key == keyUp || key == keyDown) ? key : nil
    }
}

/// Event-tap callback on the main run loop. Listen-only: always passes the event on.
private func brightnessTapCallback(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = UncheckedBox(Unmanaged<BrightnessMonitor>.fromOpaque(refcon).takeUnretainedValue())
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { monitor.value.reenableTap() }
    } else if let ns = NSEvent(cgEvent: event), ns.type == .systemDefined,
              BrightnessMonitor.brightnessKey(subtype: ns.subtype.rawValue, data1: ns.data1) != nil {
        MainActor.assumeIsolated { monitor.value.brightnessKeyPressed() }
    }
    return Unmanaged.passUnretained(event)
}
