// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import SwiftUI

/// Lets the user answer Claude Code's permission prompts from the island.
///
/// Claude Code runs `Stitchy --agent-hook claude` as a PermissionRequest hook.
/// That process forwards the request over a Unix socket that only this user can
/// open and waits. Stitchy shows the request; Allow or Deny is written back and
/// becomes the hook's output. If Stitchy isn't running, or nobody answers in
/// time, the hook prints nothing and Claude Code asks in the terminal as usual.
@MainActor @Observable
final class AgentBridge {
    struct Request: Identifiable, Equatable {
        let id = UUID()
        let agent: AgentActivityMonitor.Agent
        let tool: String
        /// What will run or change: the command, the file, the URL.
        let summary: String
        let detail: String?
        let project: String
        let received = Date()
        /// Claude's own "always allow" rules for this request, passed back as-is.
        let suggestions: Any?
        fileprivate let fd: Int32

        static func == (a: Request, b: Request) -> Bool { a.id == b.id }
    }

    private(set) var pending: [Request] = []
    private(set) var isListening = false
    /// Called on the main actor when a new request arrives (the island opens on it).
    @ObservationIgnored var onRequest: ((Request) -> Void)?
    /// Called when the last waiting request is answered, abandoned or timed out.
    @ObservationIgnored var onAllResolved: (() -> Void)?
    @ObservationIgnored private var listenFD: Int32 = -1
    @ObservationIgnored private var watchers: [UUID: DispatchSourceRead] = [:]
    @ObservationIgnored private var timeouts: [UUID: Task<Void, Never>] = [:]

    /// Answers left unanswered this long fall back to Claude Code's own prompt (the hook times out at 120 s).
    static let answerTimeout: TimeInterval = 110

    nonisolated static var socketURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stitchy/agent.sock")
    }

    /// A sample request for design snapshots; nil clears it.
    func loadPreview(tool: String?, summary: String = "", project: String = "") {
        pending = tool.map { [Request(agent: .claude, tool: $0, summary: summary, detail: nil, project: project, suggestions: true, fd: -1)] } ?? []
    }

    // MARK: Server

    func start() {
        guard !isListening, !SnapshotRenderer.isRendering else { return }
        let url = Self.socketURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Another Stitchy already answering? Leave its socket alone.
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(probe) }
        if Self.withAddress(url.path, { connect(probe, $0, $1) }) == 0 { return }
        unlink(url.path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, Self.withAddress(url.path, { bind(fd, $0, $1) }) == 0 else {
            if fd >= 0 { close(fd) }
            islandLog.error("agent bridge: bind failed")
            return
        }
        chmod(url.path, 0o600)  // only this user can talk to Stitchy
        guard listen(fd, 8) == 0 else { close(fd); return }
        listenFD = fd
        isListening = true
        let thread = Thread { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 { return }  // closed by stop()
                let data = Self.readMessage(client)
                Task { @MainActor in self?.receive(data, fd: client) }
            }
        }
        thread.name = "Stitchy agent bridge"
        thread.start()
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        close(listenFD)
        listenFD = -1
        unlink(Self.socketURL.path)
        for r in pending { finish(r, output: nil) }
    }

    /// Writes the decision for a request and closes its connection.
    func answer(_ request: Request, allow: Bool, always: Bool = false) {
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if allow, always, let suggestions = request.suggestions { decision["updatedPermissions"] = suggestions }
        if !allow { decision["message"] = "Denied from Stitchy." }
        let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        finish(request, output: try? JSONSerialization.data(withJSONObject: output))
    }

    func receive(_ data: Data, fd: Int32) {
        guard let request = Self.parse(data, fd: fd) else { close(fd); return }
        pending.append(request)
        // The hook process goes away if Claude Code is interrupted or answered in the terminal.
        let watcher = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        watcher.setEventHandler { [weak self] in
            var byte: UInt8 = 0
            if recv(fd, &byte, 1, MSG_PEEK) <= 0 {
                MainActor.assumeIsolated { self?.finish(request, output: nil) }
            }
        }
        watcher.resume()
        watchers[request.id] = watcher
        timeouts[request.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.answerTimeout))
            guard !Task.isCancelled else { return }
            self?.finish(request, output: nil)
        }
        onRequest?(request)
    }

    private func finish(_ request: Request, output: Data?) {
        guard let i = pending.firstIndex(of: request) else { return }
        pending.remove(at: i)
        watchers.removeValue(forKey: request.id)?.cancel()
        timeouts.removeValue(forKey: request.id)?.cancel()
        if let output { _ = output.withUnsafeBytes { write(request.fd, $0.baseAddress, $0.count) } }
        close(request.fd)
        if pending.isEmpty { onAllResolved?() }
    }

    nonisolated static func parse(_ data: Data, fd: Int32) -> Request? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["hook_event_name"] as? String == "PermissionRequest",
              let tool = json["tool_name"] as? String else { return nil }
        let input = json["tool_input"] as? [String: Any] ?? [:]
        let summary = (input["command"] ?? input["file_path"] ?? input["url"] ?? input["pattern"] ?? input["prompt"])
            .map { "\($0)" } ?? input.values.compactMap { $0 as? String }.first ?? ""
        let project = (json["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        return Request(agent: .claude, tool: tool, summary: summary, detail: input["description"] as? String,
                       project: project, suggestions: json["permission_suggestions"], fd: fd)
    }

    /// A message is a 4-byte big-endian length, then that many bytes. Framing (not EOF) ends it,
    /// so the connection stays open and its closing tells Stitchy the hook went away.
    nonisolated static func readMessage(_ fd: Int32) -> Data {
        func exact(_ count: Int) -> Data? {
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: min(count, 16_384))
            while data.count < count {
                let n = read(fd, &buffer, min(buffer.count, count - data.count))
                if n <= 0 { return nil }
                data.append(buffer, count: n)
            }
            return data
        }
        guard let head = exact(4) else { return Data() }
        let length = head.reduce(0) { $0 << 8 | Int($1) }
        guard length > 0, length < 4_000_000 else { return Data() }
        return exact(length) ?? Data()
    }

    nonisolated static func frame(_ data: Data) -> Data {
        let n = UInt32(data.count)
        return Data([UInt8(n >> 24), UInt8(n >> 16 & 0xff), UInt8(n >> 8 & 0xff), UInt8(n & 0xff)]) + data
    }

    nonisolated static func readAll(_ fd: Int32, limit: Int = 4_000_000) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while data.count < limit {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    nonisolated static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return -1 }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    // MARK: Hook client (runs inside Claude Code's hook process)

    /// `Stitchy --agent-hook claude`: forwards stdin to the running Stitchy and prints its answer.
    /// Any failure prints nothing, so Claude Code falls back to its normal prompt.
    nonisolated static func runHookIfRequested() -> Bool {
        guard CommandLine.arguments.contains("--agent-hook") else { return false }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, withAddress(socketURL.path, { connect(fd, $0, $1) }) == 0 else { return true }
        defer { close(fd) }
        let message = frame(input)
        var sent = 0
        while sent < message.count {
            let n = message.withUnsafeBytes { write(fd, $0.baseAddress! + sent, message.count - sent) }
            if n <= 0 { return true }
            sent += n
        }
        let answer = readAll(fd)
        if !answer.isEmpty { FileHandle.standardOutput.write(answer) }
        return true
    }

    // MARK: Installing the hook in Claude Code

    nonisolated static var claudeSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    nonisolated static func isInstalled(in settings: URL = claudeSettingsURL) -> Bool {
        guard let data = try? Data(contentsOf: settings), let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("--agent-hook")
    }

    /// Whether Stitchy is Claude Code's status line, which is where plan limits come from.
    nonisolated static func reportsLimits(in settings: URL = claudeSettingsURL) -> Bool {
        isOurStatusLine((try? loadSettings(settings))?["statusLine"])
    }

    /// The user has their own status line; Stitchy leaves it alone, so limits stay estimates.
    nonisolated static func hasOtherStatusLine(in settings: URL = claudeSettingsURL) -> Bool {
        guard let line = (try? loadSettings(settings))?["statusLine"] else { return false }
        return !isOurStatusLine(line)
    }

    private nonisolated static func isOurStatusLine(_ value: Any?) -> Bool {
        ((value as? [String: Any])?["command"] as? String)?.contains("--agent-status") == true
    }

    /// Adds Stitchy's PermissionRequest hook to Claude Code's user settings, and its status
    /// line if the user has none, keeping everything else. The previous file is kept beside it as settings.json.stitchy-backup.
    nonisolated static func install(executable: String, in settings: URL = claudeSettingsURL) throws {
        var root = try loadSettings(settings)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        var entries = (hooks["PermissionRequest"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
        entries.append(["matcher": "", "hooks": [["type": "command", "command": "'\(executable)' --agent-hook claude", "timeout": 120]]])
        hooks["PermissionRequest"] = entries
        root["hooks"] = hooks
        if root["statusLine"] == nil || isOurStatusLine(root["statusLine"]) {
            root["statusLine"] = ["type": "command", "command": "'\(executable)' --agent-status"]
        }
        try save(root, to: settings)
    }

    nonisolated static func uninstall(in settings: URL = claudeSettingsURL) throws {
        var root = try loadSettings(settings)
        if isOurStatusLine(root["statusLine"]) { root["statusLine"] = nil }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let entries = (hooks["PermissionRequest"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
        hooks["PermissionRequest"] = entries.isEmpty ? nil : entries
        root["hooks"] = hooks.isEmpty ? nil : hooks
        try save(root, to: settings)
    }

    private nonisolated static func isOurs(_ entry: [String: Any]) -> Bool {
        (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains("--agent-hook") == true }
    }

    private nonisolated static func loadSettings(_ url: URL) throws -> [String: Any] {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return [:] }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)  // never overwrite a file we can't read
        }
        return root
    }

    private nonisolated static func save(_ root: [String: Any], to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("stitchy-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: url, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }
}
