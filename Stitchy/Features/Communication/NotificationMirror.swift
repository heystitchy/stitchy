// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import Observation
import SwiftUI

/// Calls and messages, mirrored from macOS's own notification banners.
///
/// macOS has no public API for observing other apps' calls or messages.
/// The supported mechanism is the Accessibility API: with the user's
/// explicit consent, Stitchy watches only the Notification Center process
/// for new banner windows and reads the text in them. Scope is limited to:
///  - banners only (no other app windows are read),
///  - Messages, FaceTime and Phone, unless other apps are allowed,
///  - nothing stored: the last few items live in memory only.
/// Accept/Decline appear only when the banner itself shows those buttons,
/// and they press the banner's real buttons. Replies go through the banner's
/// own quick-reply action, or for Messages through chat.db + AppleScript
/// (see MessageReplies.swift). The tree is read off the main thread.
@MainActor @Observable
final class NotificationMirror {
    struct Incoming: Identifiable, Equatable {
        enum Kind: Equatable { case message, call, other }
        let id = UUID()
        let date = Date()
        let kind: Kind
        let app: String
        let title: String
        let body: String?
        let canAccept: Bool
        let canDecline: Bool
        /// Sends a typed reply (nil: the app has no quick reply).
        var replier: (any MessageReplier)? = nil
        /// Opens the conversation in its app.
        var opener: (any MessageOpener)? = nil
        static func == (a: Incoming, b: Incoming) -> Bool { a.id == b.id }
    }

    private(set) var recent: [Incoming] = []
    private(set) var activeCall: Incoming?
    private(set) var callStarted: Date?
    private(set) var trusted = AXIsProcessTrusted()
    private(set) var isRunning = false
    /// Messages come from chat.db instead of banners (Full Disk Access granted and allowed).
    private(set) var readsMessagesDatabase = false
    /// Reply sending state per item, for the UI.
    enum ReplyState: Equatable { case sending, sent, failed }
    private(set) var replyStates: [UUID: ReplyState] = [:]
    @ObservationIgnored private let messagesDB = MessagesDatabaseWatcher()
    @ObservationIgnored private var seenBanners: [String] = []
    @ObservationIgnored var onIncoming: ((Incoming) -> Void)?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var observer: AXObserver?
    @ObservationIgnored private var buttons: [UUID: (accept: AXUIElement?, decline: AXUIElement?)] = [:]

    nonisolated static let messageApps = ["Messages", "WhatsApp", "Telegram", "Signal"]
    nonisolated static let callApps = ["FaceTime", "Phone"]

    init(settings: AppSettings) { self.settings = settings }

    /// Shows macOS's Accessibility consent prompt. Only called from an
    /// explicit user action in Settings.
    func requestAccess() {
        let key = "AXTrustedCheckOptionPrompt"  // value of kAXTrustedCheckOptionPrompt
        trusted = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func refreshTrust() { trusted = AXIsProcessTrusted() }

    func start() {
        refreshTrust()
        guard trusted, observer == nil,
              let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return }
        var obs: AXObserver?
        guard AXObserverCreate(nc.processIdentifier, mirrorCallback, &obs) == .success, let obs else { return }
        let app = AXUIElementCreateApplication(nc.processIdentifier)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(obs, app, kAXWindowCreatedNotification as CFString, refcon)
        // Newer macOS reuses one window and swaps banners inside it.
        AXObserverAddNotification(obs, app, kAXLayoutChangedNotification as CFString, refcon)
        ncPID = nc.processIdentifier
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
        isRunning = true
    }

    @ObservationIgnored private var ncPID: pid_t = 0

    /// Reads Messages straight from its database (needs Full Disk Access). Off: banners only.
    func setMessagesDatabase(_ on: Bool) {
        messagesDB.stop()
        readsMessagesDatabase = false
        guard on else { return }
        messagesDB.onRows = { [weak self] rows in
            Task { @MainActor in for row in rows { self?.ingest(row) } }
        }
        readsMessagesDatabase = messagesDB.start()
    }

    private func ingest(_ row: MessagesDatabaseWatcher.Row) {
        let title = row.chatName ?? row.sender
        let body = row.isGroup ? "\(row.sender): \(row.text)" : row.text
        let item = Incoming(kind: .message, app: "Messages", title: title,
                            body: settings.mirrorHidePreviews ? nil : body, canAccept: false, canDecline: false,
                            replier: MessagesChatReplier(chatGUID: row.chatGUID),
                            opener: MessagesChatOpener(handle: row.isGroup ? nil : row.sender))
        insert(item)
    }

    /// Sends `text` as a reply to `item`.
    func reply(_ item: Incoming, text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let replier = item.replier, !text.isEmpty else { return }
        replyStates[item.id] = .sending
        Task {
            let ok = await replier.send(text)
            replyStates[item.id] = ok ? .sent : .failed
        }
    }

    func open(_ item: Incoming) {
        guard let opener = item.opener else { return }
        Task { _ = await opener.open() }
    }

    func stop() {
        setMessagesDatabase(false)
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil
        isRunning = false
        recent.removeAll()
        buttons.removeAll()
        activeCall = nil
    }

    func clear() { recent.removeAll() }

    /// Presses the banner's own Accept / Decline button.
    func respond(_ item: Incoming, accept: Bool) {
        guard let pair = buttons[item.id], let button = accept ? pair.accept : pair.decline else { return }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
        if accept { activeCall = item; callStarted = Date() } else { endCall() }
    }

    func endCall() {
        activeCall = nil
        callStarted = nil
    }

    fileprivate func bannerAppeared(_ window: AXUIElement) {
        // Banner text is filled in just after the window appears. The tree is read off the main thread.
        let box = UncheckedBox(window)
        Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            let banner = UncheckedBox(Self.extract(box.value))
            await self?.read(banner.value, root: box)
        }
    }

    private func read(_ banner: Banner, root: UncheckedBox<AXUIElement>) {
        guard let parsed = Self.classify(texts: banner.texts, buttonTitles: banner.buttons.map(\.0)) else { return }
        let allowed = parsed.kind != .other || settings.mirrorOtherApps
        guard allowed else { return }
        // chat.db already delivers Messages, with the exact chat to reply to.
        if readsMessagesDatabase, parsed.app == "Messages", parsed.kind == .message { return }
        // Layout changes re-announce the same banner; show each once.
        let key = "\(parsed.app)|\(parsed.title)|\(parsed.body ?? "")"
        guard !seenBanners.contains(key) else { return }
        seenBanners.append(key)
        if seenBanners.count > 50 { seenBanners.removeFirst(seenBanners.count - 50) }
        var item = Incoming(kind: parsed.kind, app: parsed.app, title: parsed.title,
                            body: settings.mirrorHidePreviews ? nil : parsed.body,
                            canAccept: parsed.kind == .call && banner.buttons.contains { Self.isAccept($0.0) },
                            canDecline: parsed.kind == .call && banner.buttons.contains { Self.isDecline($0.0) })
        if parsed.kind != .call {
            if let reply = banner.reply { item.replier = BannerReplier(element: UncheckedBox(reply.0), action: reply.1, notificationCenterPID: ncPID) }
            item.opener = BannerOpener(element: banner.press.map(UncheckedBox.init) ?? root)
        }
        buttons[item.id] = (banner.buttons.first { Self.isAccept($0.0) }?.1, banner.buttons.first { Self.isDecline($0.0) }?.1)
        insert(item)
    }

    private func insert(_ item: Incoming) {
        recent.insert(item, at: 0)
        if recent.count > 10 {
            for old in recent.dropFirst(10) { buttons[old.id] = nil; replyStates[old.id] = nil }
            recent.removeLast(recent.count - 10)
        }
        islandLog.info("mirror banner kind=\(String(describing: item.kind), privacy: .public) app=\(item.app, privacy: .public)")
        onIncoming?(item)
    }

    // MARK: Accessibility tree reading (bounded)

    /// What a banner holds: its text, its buttons, its hidden quick-reply action, and the element to press to open it.
    struct Banner {
        var texts: [String] = []
        var buttons: [(String, AXUIElement)] = []
        var reply: (AXUIElement, String)?
        var press: AXUIElement?
    }

    /// Reads a banner, depth- and size-limited. Any thread.
    nonisolated static func extract(_ root: AXUIElement) -> Banner {
        var banner = Banner()
        AX.walk(root, maxDepth: 10, maxNodes: 80) { e, depth in
            let role: String? = AX.attribute(e, kAXRoleAttribute)
            if role == kAXStaticTextRole, let v: String = AX.attribute(e, kAXValueAttribute), !v.isEmpty { banner.texts.append(v) }
            if role == kAXButtonRole {
                let title: String = AX.attribute(e, kAXTitleAttribute) ?? AX.attribute(e, kAXDescriptionAttribute) ?? ""
                if !title.isEmpty { banner.buttons.append((title, e)) }
            }
            let actions = AX.actions(e)
            // Quick reply is a named custom action, e.g. "Name:Reply\nTarget:…" or AXNotificationCenterReplyAction.
            if banner.reply == nil, let reply = actions.first(where: { $0.localizedCaseInsensitiveContains("reply") }) {
                banner.reply = (e, reply)
            }
            if banner.press == nil, depth > 0, role != kAXButtonRole, actions.contains(kAXPressAction) { banner.press = e }
            return false
        }
        return banner
    }

    nonisolated static func isAccept(_ t: String) -> Bool { ["accept", "answer"].contains { t.lowercased().contains($0) } }
    nonisolated static func isDecline(_ t: String) -> Bool { ["decline", "reject", "ignore"].contains { t.lowercased().contains($0) } }

    /// Banner text -> app, title, body. Pure; tested.
    nonisolated static func classify(texts raw: [String], buttonTitles: [String]) -> (kind: Incoming.Kind, app: String, title: String, body: String?)? {
        let texts = raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !texts.isEmpty else { return nil }
        let all = texts.joined(separator: " ").lowercased()
        let app = (messageApps + callApps).first { name in texts.contains { $0.caseInsensitiveCompare(name) == .orderedSame } } ?? texts[0]
        let rest = texts.filter { $0.caseInsensitiveCompare(app) != .orderedSame && !$0.lowercased().hasSuffix(" ago") && $0.lowercased() != "now" }
        let looksLikeCall = callApps.contains(app) || all.contains("incoming call") || all.contains("is calling")
            || buttonTitles.contains(where: isAccept)
        let kind: Incoming.Kind = looksLikeCall ? .call : (messageApps.contains(app) ? .message : .other)
        guard let title = rest.first else { return nil }
        let body = rest.dropFirst().joined(separator: " ")
        return (kind, app, title, body.isEmpty ? nil : body)
    }
}

/// AX callback on the main run loop.
private func mirrorCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let mirror = Unmanaged<NotificationMirror>.fromOpaque(refcon).takeUnretainedValue()
    let box = UncheckedBox(element)
    let m = UncheckedBox(mirror)
    MainActor.assumeIsolated { m.value.bannerAppeared(box.value) }
}
