// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import Foundation
import SQLite3

// Inline replies for mirrored messages. Three routes, one protocol:
//  - Messages: read straight from ~/Library/Messages/chat.db (Full Disk Access), send with AppleScript
//    to the exact chat GUID. Messages stays in the background.
//  - Other chat apps (WhatsApp, Telegram, …): press the banner's own hidden Reply action via
//    Accessibility, type into the field it opens, and submit.
//  - Apps without a quick reply (Discord, …): press the banner, so macOS opens that exact chat.
// Every Accessibility, SQLite and AppleScript call runs off the main thread.

/// Sends a typed reply to one conversation.
protocol MessageReplier: Sendable {
    func send(_ text: String) async -> Bool
}

/// Opens one conversation in its own app.
protocol MessageOpener: Sendable {
    func open() async -> Bool
}

// MARK: - Messages (chat.db + AppleScript)

/// Replies in a Messages chat by its GUID (e.g. `iMessage;-;+15551234567` or a group's GUID).
struct MessagesChatReplier: MessageReplier {
    let chatGUID: String

    func send(_ text: String) async -> Bool {
        let script = "tell application \"Messages\" to send \"\(Self.escape(text))\" to chat id \"\(Self.escape(chatGUID))\""
        let result = await AppleScriptRunner.run(script, timeout: 8) { _ in true }
        if case .success = result { return true }
        islandLog.error("messages reply failed: \(String(describing: result), privacy: .public)")
        return false
    }

    /// AppleScript string literal body.
    nonisolated static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

/// Opens a Messages chat (the `imessage:`/`sms:` URL for 1:1 chats, otherwise just Messages).
struct MessagesChatOpener: MessageOpener {
    let handle: String?

    func open() async -> Bool {
        let url = handle.flatMap { URL(string: "imessage:\($0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0)") }
            ?? URL(fileURLWithPath: "/System/Applications/Messages.app")
        return await MainActor.run { NSWorkspace.shared.open(url) }
    }
}

/// Watches the Messages database for new incoming messages.
///
/// Wakes on writes to `chat.db-wal` (a DispatchSource on a serial queue), then reads rows newer than
/// the last one seen, read-only. Needs Full Disk Access; `start()` returns false without it.
final class MessagesDatabaseWatcher: @unchecked Sendable {
    struct Row: Sendable, Equatable {
        let rowID: Int64
        let text: String
        let sender: String        // handle (phone / email)
        let chatGUID: String
        let chatName: String?     // group name, when set
        let isGroup: Bool
    }

    static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages")
    static var database: URL { directory.appendingPathComponent("chat.db") }

    /// Called on the watcher's queue with new incoming rows, oldest first.
    var onRows: (@Sendable ([Row]) -> Void)?

    private let queue = DispatchQueue(label: "app.stitchy.messages-db", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var lastRowID: Int64 = 0
    private var pending = false

    /// True when chat.db can be opened (Full Disk Access granted).
    static var hasAccess: Bool {
        let fd = Darwin.open(database.path, O_RDONLY)
        guard fd >= 0 else { return false }
        Darwin.close(fd)
        return true
    }

    @discardableResult
    func start() -> Bool {
        guard Self.hasAccess else { return false }
        queue.sync {
            lastRowID = Self.query("SELECT IFNULL(MAX(ROWID), 0) FROM message") { stmt in sqlite3_column_int64(stmt, 0) }.first ?? 0
            attach()
        }
        return true
    }

    func stop() {
        queue.sync {
            source?.cancel()
            source = nil
        }
    }

    /// Watches the WAL file; macOS replaces it on checkpoints, so re-attach on delete/rename.
    private func attach() {
        source?.cancel()
        let path = Self.directory.appendingPathComponent("chat.db-wal").path
        let fd = Darwin.open(path, O_EVTONLY)
        guard fd >= 0 else {
            // No WAL yet: try again shortly.
            queue.asyncAfter(deadline: .now() + 5) { [weak self] in if self?.source == nil { self?.attach() } }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename], queue: queue)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            if !src.data.intersection([.delete, .rename]).isEmpty {
                self.queue.asyncAfter(deadline: .now() + 0.5) { self.attach() }
            }
            self.scheduleRead()
        }
        src.setCancelHandler { Darwin.close(fd) }
        source = src
        src.resume()
    }

    /// Coalesces the burst of WAL writes one message causes into one read.
    private func scheduleRead() {
        guard !pending else { return }
        pending = true
        queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.pending = false
            let rows = self.readNew()
            if !rows.isEmpty { self.onRows?(rows) }
        }
    }

    private func readNew() -> [Row] {
        let sql = """
        SELECT m.ROWID, m.text, m.attributedBody, IFNULL(h.id, ''), c.guid, c.display_name, c.style
        FROM message m
        JOIN chat_message_join cmj ON cmj.message_id = m.ROWID
        JOIN chat c ON c.ROWID = cmj.chat_id
        LEFT JOIN handle h ON h.ROWID = m.handle_id
        WHERE m.ROWID > \(lastRowID) AND m.is_from_me = 0
        ORDER BY m.ROWID ASC LIMIT 20
        """
        let rows: [Row] = Self.query(sql) { stmt in
            let rowID = sqlite3_column_int64(stmt, 0)
            var text = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            if text.isEmpty, let blob = sqlite3_column_blob(stmt, 2) {
                text = Self.decodeAttributedBody(Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 2)))) ?? ""
            }
            let name = sqlite3_column_text(stmt, 5).map { String(cString: $0) }
            return Row(rowID: rowID, text: text, sender: String(cString: sqlite3_column_text(stmt, 3)),
                       chatGUID: String(cString: sqlite3_column_text(stmt, 4)),
                       chatName: name?.isEmpty == false ? name : nil,
                       isGroup: sqlite3_column_int(stmt, 6) == 43)   // chat.style 43 = group, 45 = 1:1
        }
        if let last = rows.last?.rowID { lastRowID = last }
        // Tapbacks, read receipts and attachment-only rows have no text worth showing.
        return rows.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text != "\u{FFFC}" }
    }

    /// Runs `sql` on a fresh read-only connection (a fresh one sees the latest WAL frames).
    private static func query<T>(_ sql: String, _ map: (OpaquePointer) -> T) -> [T] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(map(stmt)) }
        return out
    }

    /// Newer macOS stores the text only in `attributedBody`: an NSAttributedString in the old
    /// typedstream format. Reads the string out of it. Pure; tested.
    static func decodeAttributedBody(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        let marker = Array("NSString".utf8)
        guard let start = (0...(max(bytes.count - marker.count, 0))).first(where: { Array(bytes[$0..<min($0 + marker.count, bytes.count)]) == marker })
        else { return nil }
        // After the class name: a few typedstream bytes, then '+' (0x2B) and the length.
        var i = start + marker.count
        while i < bytes.count, bytes[i] != 0x2B { i += 1 }
        i += 1
        guard i < bytes.count else { return nil }
        var length = Int(bytes[i]); i += 1
        if length == 0x81 {        // 16-bit little-endian length follows
            guard i + 1 < bytes.count else { return nil }
            length = Int(bytes[i]) | Int(bytes[i + 1]) << 8; i += 2
        } else if length == 0x82 { // 32-bit little-endian length follows
            guard i + 3 < bytes.count else { return nil }
            length = Int(bytes[i]) | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]) << 16 | Int(bytes[i + 3]) << 24; i += 4
        }
        guard length > 0, i + length <= bytes.count else { return nil }
        return String(decoding: bytes[i..<i + length], as: UTF8.self)
    }
}

// MARK: - Notification Center banners (Accessibility)

/// Small helpers for walking Accessibility trees. Callable from any thread.
enum AX {
    static func attribute<T>(_ e: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    static func actions(_ e: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    /// Depth-first walk, bounded by depth and node count. `visit` returns true to stop.
    static func walk(_ root: AXUIElement, maxDepth: Int = 12, maxNodes: Int = 400, _ visit: (AXUIElement, Int) -> Bool) {
        var stack: [(AXUIElement, Int)] = [(root, 0)]
        var seen = 0
        while let (e, depth) = stack.popLast(), seen < maxNodes {
            seen += 1
            if visit(e, depth) { return }
            if depth < maxDepth, let children: [AXUIElement] = attribute(e, kAXChildrenAttribute) {
                for child in children.reversed() { stack.append((child, depth + 1)) }
            }
        }
    }

    /// Human label of a control: title, then description, then help.
    static func label(_ e: AXUIElement) -> String {
        let title: String? = attribute(e, kAXTitleAttribute)
        let desc: String? = attribute(e, kAXDescriptionAttribute)
        let help: String? = attribute(e, kAXHelpAttribute)
        return [title, desc, help].compactMap { $0 }.first { !$0.isEmpty } ?? ""
    }

    /// Posts a key with modifiers to one process (works while that app isn't frontmost).
    static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = [], to pid: pid_t) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: down) else { continue }
            event.flags = flags
            event.postToPid(pid)
        }
    }
}

/// Replies through a banner's hidden quick-reply action.
struct BannerReplier: MessageReplier {
    let element: UncheckedBox<AXUIElement>
    let action: String
    let notificationCenterPID: pid_t

    func send(_ text: String) async -> Bool {
        let element = element, action = action, pid = notificationCenterPID
        return await Task.detached(priority: .userInitiated) {
            guard AXUIElementPerformAction(element.value, action as CFString) == .success else { return false }
            // The reply field appears a moment later inside Notification Center.
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(120))
                if Self.fill(text, pid: pid) { return true }
            }
            return false
        }.value
    }

    /// Finds the reply field, types `text` into it, and submits.
    private static func fill(_ text: String, pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        var field: AXUIElement?
        var sendButton: AXUIElement?
        AX.walk(app, maxDepth: 14, maxNodes: 600) { e, _ in
            let role: String? = AX.attribute(e, kAXRoleAttribute)
            if role == kAXTextFieldRole || role == kAXTextAreaRole { field = field ?? e }
            if role == kAXButtonRole, AX.label(e).localizedCaseInsensitiveCompare("Send") == .orderedSame { sendButton = e }
            return field != nil && sendButton != nil
        }
        guard let field else { return false }
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success else { return false }
        if let sendButton, AXUIElementPerformAction(sendButton, kAXPressAction as CFString) == .success { return true }
        if AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success { return true }
        AX.postKey(36, to: pid)   // Return
        return true
    }
}

/// Clicks a banner, so macOS opens the app at that exact chat or channel.
struct BannerOpener: MessageOpener {
    let element: UncheckedBox<AXUIElement>

    func open() async -> Bool {
        let element = element
        return await Task.detached(priority: .userInitiated) {
            AXUIElementPerformAction(element.value, kAXPressAction as CFString) == .success
        }.value
    }
}
