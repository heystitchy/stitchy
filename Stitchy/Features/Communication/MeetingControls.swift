// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import CoreAudio
import CoreMediaIO
import Observation

// Live meeting controls: mute, camera and leave for Zoom, FaceTime, Teams and Google Meet.
//  - A call is live when the microphone or a camera is running (CoreAudio / CoreMediaIO).
//  - Zoom and FaceTime: their own menu items, pressed through Accessibility (works in the background).
//  - Teams and Meet in a browser: the call window's buttons, found by label; keyboard shortcut fallback.
//  - Mute always works: if the app's control can't be found, the default input device is muted in CoreAudio.
// All Accessibility and hardware reads happen on one serial background queue.

enum MeetingAction: Sendable { case toggleMute, toggleVideo, leave }

/// What the island shows about the call. nil fields: unknown for this app.
struct MeetingState: Equatable, Sendable {
    var app: String
    var bundleID: String
    var micMuted: Bool?
    var videoOn: Bool?
    var canLeave: Bool
}

/// Reads and drives one meeting app. Called only on the meeting queue.
protocol MeetingController: Sendable {
    var bundleID: String { get }
    func read() -> MeetingState?
    func perform(_ action: MeetingAction) -> Bool
}

/// Label patterns shared by every controller. Pure; tested.
enum MeetingLabels {
    /// Mute control label → is the mic muted now? (A "Mute" control means it's live.)
    static func micMuted(fromControl label: String) -> Bool? {
        let l = label.lowercased()
        guard !l.contains(" all"), !l.contains("participant"), !l.contains("everyone") else { return nil }
        if l.hasPrefix("unmute") || l.hasPrefix("turn on microphone") || l.hasPrefix("turn on mic") { return true }
        if l.hasPrefix("mute") || l.hasPrefix("turn off microphone") || l.hasPrefix("turn off mic") { return false }
        return nil
    }

    /// Camera control label → is video on now?
    static func videoOn(fromControl label: String) -> Bool? {
        let l = label.lowercased()
        if ["stop video", "turn off camera", "turn camera off", "camera off", "pause video", "turn video off"].contains(where: l.hasPrefix) { return true }
        if ["start video", "turn on camera", "turn camera on", "camera on", "resume video", "turn video on"].contains(where: l.hasPrefix) { return false }
        return nil
    }

    /// Leave / hang-up control? Never "end meeting for all" when a plain leave exists (see ranking).
    static func leaveRank(_ label: String) -> Int? {
        let l = label.lowercased()
        if l.hasPrefix("leave meeting") || l.hasPrefix("leave call") || l == "leave" || l.hasPrefix("leave (") { return 0 }
        if l.hasPrefix("hang up") || l.hasPrefix("end call") { return 1 }
        if l.hasPrefix("end meeting") { return 2 }
        return nil
    }
}

// MARK: - Menu bar apps (Zoom, FaceTime)

struct MenuBarMeetingController: MeetingController {
    let pid: pid_t
    let name: String
    let bundleID: String

    private struct Items { var mute: AXUIElement?; var video: AXUIElement?; var leave: (AXUIElement, Int)? }

    /// Enabled menu items that control the call. Menus don't need to be open to be read.
    private func items() -> (Items, muted: Bool?, video: Bool?) {
        var found = Items()
        var muted: Bool?, video: Bool?
        guard let bar: AXUIElement = AX.attribute(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return (found, nil, nil) }
        AX.walk(bar, maxDepth: 4, maxNodes: 900) { e, _ in
            let role: String? = AX.attribute(e, kAXRoleAttribute)
            guard role == kAXMenuItemRole, let title: String = AX.attribute(e, kAXTitleAttribute), !title.isEmpty,
                  (AX.attribute(e, kAXEnabledAttribute) as Bool?) == true else { return false }
            if found.mute == nil, var m = MeetingLabels.micMuted(fromControl: title) {
                // A checked "Mute" item means muted.
                if let mark: String = AX.attribute(e, kAXMenuItemMarkCharAttribute), !mark.isEmpty, title.lowercased().hasPrefix("mute") { m = true }
                found.mute = e; muted = m
            }
            if found.video == nil, let v = MeetingLabels.videoOn(fromControl: title) { found.video = e; video = v }
            if let rank = MeetingLabels.leaveRank(title), rank < (found.leave?.1 ?? .max) { found.leave = (e, rank) }
            return false
        }
        return (found, muted, video)
    }

    func read() -> MeetingState? {
        let (found, muted, video) = items()
        guard found.mute != nil || found.video != nil || found.leave != nil else { return nil }
        return MeetingState(app: name, bundleID: bundleID, micMuted: muted, videoOn: video, canLeave: found.leave != nil)
    }

    func perform(_ action: MeetingAction) -> Bool {
        let (found, _, _) = items()
        let target: AXUIElement? = switch action {
        case .toggleMute: found.mute
        case .toggleVideo: found.video
        case .leave: found.leave?.0
        }
        guard let target else { return false }
        return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
    }
}

// MARK: - Web and Electron apps (Teams, Google Meet)

struct WindowButtonMeetingController: MeetingController {
    let pid: pid_t
    let name: String
    let bundleID: String
    /// Only windows whose title contains one of these are searched (nil: all windows).
    let windowHints: [String]?
    /// Keyboard fallbacks: (key code, modifiers).
    let shortcuts: [MeetingAction: (CGKeyCode, CGEventFlags)]

    private struct Buttons { var mute: AXUIElement?; var video: AXUIElement?; var leave: (AXUIElement, Int)?; var muted: Bool?; var videoOn: Bool? }

    private func buttons() -> Buttons {
        let app = AXUIElementCreateApplication(pid)
        // Chromium and Electron only build their web accessibility tree when asked.
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        var b = Buttons()
        let windows: [AXUIElement] = AX.attribute(app, kAXWindowsAttribute) ?? []
        for window in windows {
            let title: String = AX.attribute(window, kAXTitleAttribute) ?? ""
            if let hints = windowHints, !hints.contains(where: { title.localizedCaseInsensitiveContains($0) }) { continue }
            AX.walk(window, maxDepth: 45, maxNodes: 5000) { e, _ in
                let role: String? = AX.attribute(e, kAXRoleAttribute)
                guard role == kAXButtonRole || role == kAXCheckBoxRole || role == "AXToggle" else { return false }
                let label = AX.label(e)
                guard !label.isEmpty else { return false }
                if b.mute == nil, let m = MeetingLabels.micMuted(fromControl: label) { b.mute = e; b.muted = m }
                if b.video == nil, let v = MeetingLabels.videoOn(fromControl: label) { b.video = e; b.videoOn = v }
                if let rank = MeetingLabels.leaveRank(label), rank < (b.leave?.1 ?? .max) { b.leave = (e, rank) }
                return b.mute != nil && b.video != nil && b.leave?.1 == 0
            }
            if b.mute != nil || b.leave != nil { break }
        }
        return b
    }

    func read() -> MeetingState? {
        let b = buttons()
        guard b.mute != nil || b.video != nil || b.leave != nil else {
            // No buttons found (tree not exposed yet): still offer the shortcuts this app has.
            guard !shortcuts.isEmpty else { return nil }
            return MeetingState(app: name, bundleID: bundleID, micMuted: nil, videoOn: nil, canLeave: shortcuts[.leave] != nil)
        }
        return MeetingState(app: name, bundleID: bundleID, micMuted: b.muted, videoOn: b.videoOn, canLeave: b.leave != nil)
    }

    func perform(_ action: MeetingAction) -> Bool {
        let b = buttons()
        let target: AXUIElement? = switch action {
        case .toggleMute: b.mute
        case .toggleVideo: b.video
        case .leave: b.leave?.0
        }
        if let target, AXUIElementPerformAction(target, kAXPressAction as CFString) == .success { return true }
        guard let (key, flags) = shortcuts[action] else { return false }
        AX.postKey(key, flags: flags, to: pid)
        return true
    }
}

// MARK: - Detection

enum MeetingDetector {
    static let browsers = ["com.google.Chrome", "company.thebrowser.Browser", "com.apple.Safari", "com.microsoft.edgemac",
                           "com.brave.Browser", "company.thebrowser.dia", "org.mozilla.firefox"]
    static let meetHints = ["Meet -", "Meet –", "Google Meet", "meet.google.com"]

    /// Is any microphone or camera running right now (any app)?
    static func hardwareInUse() -> Bool {
        if let device = AudioHAL.defaultDevice(input: true),
           (AudioHAL.get(device, AudioHAL.address(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0)) ?? 0) != 0 { return true }
        return camerasRunning()
    }

    static func camerasRunning() -> Bool {
        func addr(_ s: Int) -> CMIOObjectPropertyAddress {
            CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(s), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                      mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        }
        var a = addr(kCMIOHardwarePropertyDevices)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &size) == noErr else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, size, &used, &devices) == noErr else { return false }
        return devices.contains { device in
            var r = addr(kCMIODevicePropertyDeviceIsRunningSomewhere)
            var value: UInt32 = 0
            return CMIOObjectGetPropertyData(device, &r, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == noErr && value != 0
        }
    }

    /// Controllers for meeting apps that are running, most likely first.
    static func candidates() -> [any MeetingController] {
        let apps = NSWorkspace.shared.runningApplications
        func app(_ id: String) -> NSRunningApplication? { apps.first { $0.bundleIdentifier == id } }
        var out: [any MeetingController] = []
        if let zoom = app("us.zoom.xos") {
            out.append(MenuBarMeetingController(pid: zoom.processIdentifier, name: "Zoom", bundleID: "us.zoom.xos"))
        }
        for id in ["com.microsoft.teams2", "com.microsoft.teams"] {
            if let teams = app(id) {
                out.append(WindowButtonMeetingController(
                    pid: teams.processIdentifier, name: "Teams", bundleID: id, windowHints: nil,
                    shortcuts: [.toggleMute: (46, [.maskCommand, .maskShift]),    // ⇧⌘M
                                .toggleVideo: (31, [.maskCommand, .maskShift]),   // ⇧⌘O
                                .leave: (4, [.maskCommand, .maskShift])]))        // ⇧⌘H
            }
        }
        if let ft = app("com.apple.FaceTime") {
            out.append(MenuBarMeetingController(pid: ft.processIdentifier, name: "FaceTime", bundleID: "com.apple.FaceTime"))
        }
        for id in browsers {
            guard let browser = app(id) else { continue }
            let titles: [String] = (AX.attribute(AXUIElementCreateApplication(browser.processIdentifier), kAXWindowsAttribute) as [AXUIElement]? ?? [])
                .compactMap { AX.attribute($0, kAXTitleAttribute) }
            guard titles.contains(where: { t in meetHints.contains { t.localizedCaseInsensitiveContains($0) } }) else { continue }
            out.append(WindowButtonMeetingController(
                pid: browser.processIdentifier, name: "Google Meet", bundleID: id, windowHints: meetHints,
                shortcuts: [.toggleMute: (2, .maskCommand),     // ⌘D
                            .toggleVideo: (14, .maskCommand)])) // ⌘E
        }
        return out
    }
}

// MARK: - Manager

/// Polls for a live call every 2 s on a background queue and exposes controls for the island.
@MainActor @Observable
final class MeetingControlManager {
    private(set) var meeting: MeetingState?
    @ObservationIgnored private let engine = Engine()
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private let controls: SystemControls

    init(controls: SystemControls) { self.controls = controls }

    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: engine.queue)
        t.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(500))
        t.setEventHandler { [weak self, engine] in
            let state = engine.poll()
            Task { @MainActor in if self?.meeting != state { self?.meeting = state } }
        }
        timer = t
        t.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        meeting = nil
    }

    func toggleMute() {
        let fallbackMute = !(meeting?.micMuted ?? controls.micMuted)
        run(.toggleMute) { [controls] ok in
            // The app's own control wasn't found: mute the input device for every app instead.
            if !ok { controls.setMicMuted(fallbackMute) }
        }
    }

    func toggleVideo() { run(.toggleVideo) }
    func leave() { run(.leave) }

    private func run(_ action: MeetingAction, then: (@MainActor (Bool) -> Void)? = nil) {
        engine.queue.async { [weak self, engine] in
            let ok = engine.perform(action)
            let state = engine.poll()
            Task { @MainActor in
                then?(ok)
                self?.meeting = state
            }
        }
    }

    /// Lives on `queue`; holds the current app's controller.
    private final class Engine: @unchecked Sendable {
        let queue = DispatchQueue(label: "app.stitchy.meetings", qos: .userInitiated)
        private var controller: (any MeetingController)?

        func poll() -> MeetingState? {
            guard AXIsProcessTrusted(), MeetingDetector.hardwareInUse() else { controller = nil; return nil }
            if let controller, let state = controller.read() { return state }
            for candidate in MeetingDetector.candidates() {
                if let state = candidate.read() { controller = candidate; return state }
            }
            controller = nil
            return nil
        }

        func perform(_ action: MeetingAction) -> Bool {
            if controller == nil { _ = poll() }
            return controller?.perform(action) ?? false
        }
    }
}
