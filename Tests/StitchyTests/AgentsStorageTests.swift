// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import Testing
@testable import Stitchy

@Suite struct AgentBridgeTests {
    @Test func parsesPermissionRequest() throws {
        let json = #"{"hook_event_name":"PermissionRequest","tool_name":"Bash","cwd":"/Users/x/proj","tool_input":{"command":"rm -rf node_modules","description":"Remove deps"},"permission_suggestions":[{"type":"addRules"}]}"#
        let r = try #require(AgentBridge.parse(Data(json.utf8), fd: -1))
        #expect(r.tool == "Bash")
        #expect(r.summary == "rm -rf node_modules")
        #expect(r.detail == "Remove deps")
        #expect(r.project == "proj")
        #expect(r.suggestions != nil)
        #expect(AgentBridge.parse(Data(#"{"hook_event_name":"Stop"}"#.utf8), fd: -1) == nil)
    }

    @Test func framesRoundTripOverASocket() throws {
        var fds: [Int32] = [0, 0]
        #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        defer { close(fds[0]); close(fds[1]) }
        let payload = Data(String(repeating: "x", count: 70_000).utf8)
        let framed = AgentBridge.frame(payload)
        let out = fds[0]
        let writer = Thread { _ = framed.withUnsafeBytes { write(out, $0.baseAddress, $0.count) } }
        writer.start()
        #expect(AgentBridge.readMessage(fds[1]) == payload)
    }

    @MainActor @Test func allowWritesTheDecisionAndClosesTheConnection() throws {
        var fds: [Int32] = [0, 0]
        #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0)
        defer { close(fds[0]) }
        let bridge = AgentBridge()
        var resolved = false
        bridge.onAllResolved = { resolved = true }
        let json = #"{"hook_event_name":"PermissionRequest","tool_name":"Edit","tool_input":{"file_path":"/a.swift"},"permission_suggestions":[{"type":"setMode","mode":"acceptEdits"}]}"#
        bridge.receive(Data(json.utf8), fd: fds[1])
        let request = try #require(bridge.pending.first)
        bridge.answer(request, allow: true, always: true)
        #expect(bridge.pending.isEmpty)
        #expect(resolved)
        let reply = try #require(JSONSerialization.jsonObject(with: AgentBridge.readAll(fds[0])) as? [String: Any])
        let out = try #require(reply["hookSpecificOutput"] as? [String: Any])
        let decision = try #require(out["decision"] as? [String: Any])
        #expect(out["hookEventName"] as? String == "PermissionRequest")
        #expect(decision["behavior"] as? String == "allow")
        #expect((decision["updatedPermissions"] as? [Any])?.count == 1)
    }

    @Test func installAndUninstallKeepOtherSettings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("claude-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("settings.json")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#.utf8).write(to: file)

        try AgentBridge.install(executable: "/Apps/Stitchy", in: file)
        try AgentBridge.install(executable: "/Apps/Stitchy", in: file)   // twice: still one entry
        #expect(AgentBridge.isInstalled(in: file))
        var root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var hooks = try #require(root["hooks"] as? [String: Any])
        #expect((hooks["PermissionRequest"] as? [Any])?.count == 1)
        #expect(hooks["Stop"] != nil)
        #expect(root["model"] as? String == "opus")
        #expect(FileManager.default.fileExists(atPath: file.path + ".stitchy-backup"))
        #expect(AgentBridge.reportsLimits(in: file))

        try AgentBridge.uninstall(in: file)
        #expect(!AgentBridge.isInstalled(in: file))
        root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        hooks = try #require(root["hooks"] as? [String: Any])
        #expect(hooks["PermissionRequest"] == nil)
        #expect(root["statusLine"] == nil)
        #expect(hooks["Stop"] != nil)
    }

    @Test func leavesTheUsersOwnStatusLineAlone() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sl-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"statusLine":{"type":"command","command":"~/mine.sh"}}"#.utf8).write(to: file)
        try AgentBridge.install(executable: "/x", in: file)
        #expect(AgentBridge.hasOtherStatusLine(in: file) && !AgentBridge.reportsLimits(in: file))
        try AgentBridge.uninstall(in: file)
        #expect(AgentBridge.hasOtherStatusLine(in: file))
    }

    @Test func savesLimitsFromTheStatusLineAndDropsPastWindows() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lim-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let input = #"{"cwd":"/secret","model":{"display_name":"Opus"},"context_window":{"used_percentage":41.6},"rate_limits":{"five_hour":{"used_percentage":38,"resets_at":1008100},"seven_day":{"used_percentage":71,"resets_at":999000}}}"#
        #expect(ClaudeLimits.handle(Data(input.utf8), saveTo: file) == "Opus · context 42% · 5h 38% · week 71%")
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("secret"))
        let limits = ClaudeLimits.load(from: file, now: now)
        #expect(limits.fiveHour?.left == 62)
        #expect(limits.weekly == nil)
        // An update without limits keeps the last known ones.
        _ = ClaudeLimits.handle(Data("{}".utf8), saveTo: file)
        #expect(ClaudeLimits.load(from: file, now: now).fiveHour != nil)
    }

    @Test func paceSaysWhenALimitRunsOut() {
        let now = Date()
        // Half the window gone: 38% used lasts, 80% used doesn't.
        func limit(_ used: Double) -> AIUsageMonitor.Limit { .init(usedPercent: used, windowMinutes: 300, resetsAt: now.addingTimeInterval(9000)) }
        #expect(limit(38).runsOut(at: now) == nil)
        #expect(abs((limit(80).runsOut(at: now)?.timeIntervalSince(now) ?? 0) - 2250) < 1)
        #expect(limit(100).runsOut(at: now) == nil)
    }

    @Test func countsStepsAndEditedLines() {
        var s = AgentActivityMonitor.Session(id: "x", agent: .claude, project: "", status: "", updated: Date())
        for step in ["Searching", "Searching", "Planning"] { s.record(step, at: Date()) }
        #expect(s.stepCount == 3 && s.steps.map(\.count) == [2, 1])
        let line = #"{"type":"user","toolUseResult":{"structuredPatch":[{"lines":[" a","+b","+c","-d"]}]}}"#
        #expect(AgentActivityMonitor.parse(Data(line.utf8), agent: .claude)?.event == .edited(added: 2, removed: 1))
    }

    @Test func refusesToOverwriteUnreadableSettings() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("bad-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("{ not json".utf8).write(to: file)
        #expect(throws: (any Error).self) { try AgentBridge.install(executable: "/x", in: file) }
        #expect(try String(contentsOf: file, encoding: .utf8) == "{ not json")
    }
}

@Suite struct StorageTests {
    @Test func measuresAndFindsBigFilesOutsidePackages() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("st-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Big.app/Contents")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data(count: 300_000).write(to: root.appendingPathComponent("movie.mov"))
        try Data(count: 300_000).write(to: app.appendingPathComponent("binary"))
        let (bytes, big) = StorageService.measure([root], collectFilesOver: 200_000)
        #expect(bytes >= 600_000)
        #expect(big.map(\.name) == ["movie.mov"])
    }

    @Test func leftoversMatchTheIdentifierExactly() {
        func match(_ f: String) -> Bool? { StorageService.isLeftover(f, bundleID: "com.acme.Note", name: "Note") }
        #expect(match("com.acme.Note.plist") == true)
        #expect(match("com.acme.Note.savedState") == true)
        #expect(match("Note") == false)          // same name only: offered, not ticked
        #expect(match("com.acme.Notebook") == nil)
        #expect(match("com.acme") == nil)
        #expect(StorageService.isLeftover("", bundleID: "", name: "") == nil)
    }

    @MainActor @Test func trashesAndPutsBack() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pb-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("stitchy-test-\(UUID()).bin")
        try Data(count: 5000).write(to: file)
        let storage = StorageService(home: dir)
        await storage.trash([file])
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(storage.lastMoved?.items.count == 1)
        await storage.putBack()
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(storage.lastMoved == nil && storage.lastError == nil)
    }

    @Test func suggestsInstallersAndShowsTrash() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let fm = FileManager.default
        try fm.createDirectory(at: home.appendingPathComponent("Downloads"), withIntermediateDirectories: true)
        try fm.createDirectory(at: home.appendingPathComponent(".Trash"), withIntermediateDirectories: true)
        try Data(count: 25_000_000).write(to: home.appendingPathComponent("Downloads/Setup.dmg"))
        try Data(count: 60_000_000).write(to: home.appendingPathComponent(".Trash/old.zip"))
        let s = StorageService.findSuggestions(home: home)
        #expect(s.first { $0.id == "installers" }?.urls.map(\.lastPathComponent) == ["Setup.dmg"])
        #expect(s.first { $0.id == "trash" }?.action == .reveal)
    }
}
