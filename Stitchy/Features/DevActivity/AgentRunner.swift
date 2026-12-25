// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Observation

/// Starts tasks and sends replies by running an agent's own command-line tool, the way the user would.
/// The text is passed as one argument, never through a shell, and no agent is ever told to skip its permission checks.
@MainActor @Observable
final class AgentRunner {
    typealias Agent = AgentActivityMonitor.Agent
    typealias Session = AgentActivityMonitor.Session

    /// What an agent started from the island may do.
    enum Access: String { case edit = "Can edit files", read = "Read only", own = "Its own settings" }

    /// The task being written; kept when the island closes.
    struct Draft: Equatable {
        var text = ""
        var agent: Agent = .claude
        var folder: String?
        var readOnly = false
    }

    var draft = Draft()
    /// Reply being written, by session.
    var replies: [String: String] = [:]
    /// Shows the new-task page, also when the island opens again after choosing a folder.
    var composing = false
    /// Tasks and replies on their way, or that couldn't start. Each gives way to its real session once its log appears.
    private(set) var runs: [Session] = []
    /// Agents whose tool is installed.
    private(set) var installed: [Agent] = []
    /// Projects agents worked in lately, latest first.
    private(set) var folders: [String] = []
    /// What to know about a reply that didn't go where it was sent.
    private(set) var notes: [String: String] = [:]
    @ObservationIgnored private var processes: [String: Process] = [:]
    /// What was sent, given back to its field if it couldn't be.
    @ObservationIgnored private var texts: [String: String] = [:]
    @ObservationIgnored private let home: URL
    @ObservationIgnored private let searchPath: [String]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, searchPath: [String]? = nil) {
        self.home = home
        self.searchPath = searchPath ?? Self.searchPath(home: home)
        draft.folder = UserDefaults.standard.string(forKey: "agentTaskFolder")
        if let last = UserDefaults.standard.string(forKey: "agentTaskAgent").flatMap(Agent.init) { draft.agent = last }
    }

    func loadPreview(installed: [Agent], folders: [String], draft: Draft, runs: [Session] = []) {
        (self.installed, self.folders, self.draft, self.runs) = (installed, folders, draft, runs)
    }

    // MARK: Finding tools and projects

    /// Apps don't get the terminal's PATH, so this looks where installers put command-line tools.
    nonisolated static func searchPath(home: URL) -> [String] {
        let own = [".local/bin", ".bun/bin", ".npm-global/bin", ".cargo/bin", ".volta/bin", ".opencode/bin", ".factory/bin", ".grok/bin", ".local/share/mise/shims", ".asdf/shims", "bin"]
            .map { home.appendingPathComponent($0).path }
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let node = (try? FileManager.default.contentsOfDirectory(atPath: nvm.path))?.sorted { $0.compare($1, options: .numeric) == .orderedDescending } ?? []
        return own + ["/opt/homebrew/bin", "/usr/local/bin"] + node.map { nvm.appendingPathComponent("\($0)/bin").path } + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    }

    func tool(for agent: Agent) -> URL? {
        searchPath.lazy.map { URL(fileURLWithPath: $0).appendingPathComponent(agent.command) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
            // The ChatGPT app brings its own copy of Codex.
            ?? (agent == .codex ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex")?.appendingPathComponent("Contents/Resources/codex-cli/bin/codex") : nil)
            .flatMap { FileManager.default.isExecutableFile(atPath: $0.path) ? $0 : nil }
    }

    func refresh(recent: [Session]) {
        guard !SnapshotRenderer.isRendering else { return }
        installed = Agent.allCases.filter { tool(for: $0) != nil }
        if !installed.contains(draft.agent), let first = installed.first { draft.agent = first }
        let known = recent.compactMap(\.folder) + [draft.folder].compactMap { $0 }, home = home
        Task {
            let found = await Task.detached(priority: .utility) { Self.projects(home: home) }.value
            var seen = Set<String>()
            folders = Array((known + found).map { $0.components(separatedBy: "/.claude/worktrees/")[0] }
                .filter { Self.isProject($0) && seen.insert($0).inserted }.prefix(8))
            if draft.folder.map(Self.isProject) != true { draft.folder = folders.first }
        }
    }

    nonisolated private static func isProject(_ folder: String) -> Bool {
        var isFolder: ObjCBool = false
        return !folder.hasPrefix("/private/") && !folder.hasPrefix("/tmp") && FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// Folders of the latest Claude Code sessions, read from the start of their logs.
    nonisolated static func projects(home: URL) -> [String] {
        let fm = FileManager.default, root = home.appendingPathComponent(".claude/projects")
        func newest(_ urls: [URL]) -> [URL] {
            urls.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }.sorted { $0.1 > $1.1 }.map(\.0)
        }
        func contents(_ url: URL) -> [URL] { (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
        return newest(contents(root)).prefix(12).compactMap { dir in
            guard let log = newest(contents(dir).filter { $0.pathExtension == "jsonl" }).first, let handle = try? FileHandle(forReadingFrom: log) else { return nil }
            defer { try? handle.close() }
            for line in ((try? handle.read(upToCount: 131_072)) ?? Data()).split(separator: 0x0A) {
                if let cwd = (try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any])?["cwd"] as? String { return cwd }
            }
            return nil
        }
    }

    func chooseFolder(then: @escaping () -> Void) {
        NSApp.activate()
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories, panel.prompt) = (true, false, true, "Choose")
        panel.message = "Choose the project the agent works in"
        if let folder = draft.folder { panel.directoryURL = URL(fileURLWithPath: folder) }
        panel.begin { response in
            if response == .OK, let url = panel.url { self.draft.folder = url.path }
            then()
        }
    }

    // MARK: Running

    func canReply(to session: Session) -> Bool {
        session.finished != nil && session.folder != nil && session.sessionID != nil && !session.inApp && tool(for: session.agent) != nil && run(for: session)?.failed != false
    }

    /// The reply on its way to a session.
    func run(for session: Session) -> Session? { runs.first { $0.id == "run-" + session.id } }

    func startDraft() {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let folder = draft.folder else { return }
        UserDefaults.standard.set(folder, forKey: "agentTaskFolder")
        UserDefaults.standard.set(draft.agent.rawValue, forKey: "agentTaskAgent")
        send(text, agent: draft.agent, folder: folder, id: "run-\(UUID())", reply: nil, access: draft.agent.access(readOnly: draft.readOnly))
        draft.text = ""
        composing = false
    }

    func reply(to session: Session) {
        let text = (replies[session.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, canReply(to: session), let folder = session.folder else { return }
        replies[session.id] = nil
        // Claude Code would answer in a copy while its background service still holds the finished session.
        let release = session.agent == .claude && session.inBackground ? ["stop", String(session.sessionID!.prefix(8))] : nil
        send(text, agent: session.agent, folder: folder, id: "run-" + session.id, reply: session.sessionID, access: session.agent.access(readOnly: false), first: release)
    }

    private func send(_ text: String, agent: Agent, folder: String, id: String, reply: String?, access: Access, first: [String]? = nil) {
        var run = Session(id: id, agent: agent, project: AgentActivityMonitor.project(folder: folder), status: reply == nil ? "Starting" : "Sending your reply", updated: Date())
        run.folder = folder
        runs.removeAll { $0.id == id }
        notes[id] = nil
        texts[id] = text
        guard let tool = tool(for: agent) else { return fail(run, "\(agent.rawValue) isn't installed") }
        guard FileManager.default.fileExists(atPath: folder) else { return fail(run, "The project folder is gone") }
        if let first {
            let release = Process()
            (release.executableURL, release.arguments, release.environment) = (tool, first, environment(tool))
            (release.standardInput, release.standardOutput, release.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
            release.terminationHandler = { [weak self, run] _ in Task { @MainActor in self?.launch(run, tool: tool, text: text, reply: reply, access: access) } }
            runs.insert(run, at: 0)
            // If it can't be released, the reply still works, in a copy.
            do { try release.run() } catch { launch(run, tool: tool, text: text, reply: reply, access: access) }
        } else {
            launch(run, tool: tool, text: text, reply: reply, access: access)
        }
    }

    /// An app's environment, with a PATH its tool can find its own helpers on.
    private func environment(_ tool: URL) -> [String: String] {
        ProcessInfo.processInfo.environment.merging(["PATH": ([tool.deletingLastPathComponent().path] + searchPath).joined(separator: ":"), "NO_COLOR": "1"]) { $1 }
    }

    private func launch(_ run: Session, tool: URL, text: String, reply: String?, access: Access) {
        let agent = run.agent, id = run.id
        runs.removeAll { $0.id == id }
        // Its words go to a file, not a pipe: the agent keeps working if Stitchy quits. Deleted as soon as it ends.
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("stitchy-agent-\(UUID()).log")
        guard FileManager.default.createFile(atPath: output.path, contents: nil, attributes: [.posixPermissions: 0o600]), let handle = try? FileHandle(forWritingTo: output) else {
            return fail(run, "Couldn't start \(agent.rawValue)")
        }
        let process = Process()
        process.executableURL = tool
        // A leading dash would read as an option.
        process.arguments = agent.arguments(prompt: text.hasPrefix("-") ? " " + text : text, reply: reply, access: access)
        process.currentDirectoryURL = URL(fileURLWithPath: run.folder ?? NSHomeDirectory())
        var environment = environment(tool)
        if agent == .goose, access == .read { environment["GOOSE_MODE"] = "chat" }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus, stopped = process.terminationReason == .uncaughtSignal
            try? handle.close()
            let said = Self.lines((try? Data(contentsOf: output)) ?? Data())
            try? FileManager.default.removeItem(at: output)
            Task { @MainActor in self?.ended(id, status: status, stopped: stopped, said: said) }
        }
        do { try process.run() } catch {
            try? FileManager.default.removeItem(at: output)
            return fail(run, "Couldn't start \(agent.rawValue)")
        }
        processes[id] = process
        runs.insert(run, at: 0)
    }

    private func fail(_ run: Session, _ message: String) {
        var run = run
        (run.status, run.finished, run.failed) = (message, Date(), true)
        runs.removeAll { $0.id == run.id }
        runs.insert(run, at: 0)
        guard let text = texts.removeValue(forKey: run.id) else { return }
        let session = String(run.id.dropFirst(4))
        if session.contains("/") { if replies[session, default: ""].isEmpty { replies[session] = text } } else if draft.text.isEmpty { draft.text = text }
    }

    private func ended(_ id: String, status: Int32, stopped: Bool, said: [String]) {
        processes[id] = nil
        if status == 0 || stopped { texts[id] = nil }
        // "note: …" is how Claude Code says it answered in a copy, because the session is open somewhere else.
        if status == 0, said.contains(where: { $0.hasPrefix("note:") && $0.contains("copy") }) {
            notes[id] = "Open somewhere else, so a copy answers"
            runs.removeAll { $0.id == id }
        }
        guard let run = runs.first(where: { $0.id == id }) else { return }
        if stopped { runs.removeAll { $0.id == id } }
        else if status != 0 { fail(run, Self.reason(said) ?? "\(run.agent.rawValue) stopped with an error (\(status))") }
        else if run.agent != .claude { runs.removeAll { $0.id == id } }   // Claude Code goes on in the background
    }

    /// The line that explains a failure: the first that says so, else the last one.
    nonisolated static func reason(_ said: [String]) -> String? {
        let line = said.first { $0.range(of: "error|not trusted|denied|failed|not logged in|log in|login|invalid|unauthorized|trusted", options: [.regularExpression, .caseInsensitive]) != nil } ?? said.last
        return line.map { String($0.prefix(200)) }
    }

    nonisolated static func lines(_ data: Data) -> [String] {
        String(decoding: data.suffix(16_384), as: UTF8.self).replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Whether a session is one Stitchy started and can still stop.
    func process(for session: Session) -> Process? {
        processes["run-" + session.id] ?? processes.first { id, _ in owners[id] == session.id }?.value ?? processes[session.id]
    }
    @ObservationIgnored private var owners: [String: String] = [:]

    func stop(_ session: Session) { process(for: session)?.terminate() }

    func dismiss(_ id: String) { runs.removeAll { $0.id == id } }

    /// Lets go of placeholders whose real session showed up, and of ones that never did.
    func settle(with sessions: [Session], now: Date = Date()) {
        for run in runs where !run.failed {
            let real = sessions.first {
                "run-" + $0.id == run.id ? $0.finished == nil || $0.finished! > run.started
                    : $0.agent == run.agent && $0.started >= run.started.addingTimeInterval(-1) && $0.project == run.project && !run.id.contains("/")
            }
            if let real { owners[run.id] = real.id } else if now.timeIntervalSince(run.started) < 90 || processes[run.id] != nil { continue }
            runs.removeAll { $0.id == run.id }
        }
    }
}

extension AgentActivityMonitor.Agent {
    /// Its command-line tool.
    var command: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .cursor: "cursor-agent"
        case .antigravity: "agy"
        case .openCode: "opencode"
        case .gemini: "gemini"
        case .copilot: "copilot"
        case .droid: "droid"
        case .goose: "goose"
        case .cline: "cline"
        case .kiro: "kiro-cli"
        case .qwen: "qwen"
        case .devin: "devin"
        case .grok: "grok"
        case .pi: "pi"
        case .hermes: "hermes"
        }
    }

    /// What it can be held to when nobody is there to answer its questions.
    var accesses: [AgentRunner.Access] {
        switch self {
        // Without a terminal these two either propose edits only or allow everything; Stitchy never asks for everything.
        case .cursor, .cline: [.read]
        case .goose, .openCode: [.own, .read]
        case .hermes, .grok: [.own]
        default: [.edit, .read]
        }
    }

    func access(readOnly: Bool) -> AgentRunner.Access { readOnly && accesses.contains(.read) ? .read : accesses[0] }

    /// Arguments for a new task, or for a reply to the session `reply`.
    func arguments(prompt: String, reply: String?, access: AgentRunner.Access) -> [String] {
        let edit = access == .edit
        func resume(_ flags: String...) -> [String] { reply.map { flags + [$0] } ?? [] }
        return switch self {
        // A reply keeps the session's own permission mode.
        case .claude: ["--bg"] + resume("--resume") + (reply == nil ? ["--permission-mode", edit ? "acceptEdits" : "plan"] : []) + ["--", prompt]
        case .codex: ["exec"] + (reply == nil ? [] : ["resume"]) + ["-c", "sandbox_mode=\"\(edit ? "workspace-write" : "read-only")\""] + [reply].compactMap { $0 } + [prompt]
        case .cursor: ["-p"] + resume("--resume") + [prompt]
        case .antigravity: ["--mode", edit ? "auto" : "default"] + resume("--conversation") + ["-p", prompt]
        case .openCode: ["run"] + resume("--session") + (access == .read ? ["--agent", "plan"] : []) + [prompt]
        case .gemini: resume("-r") + ["--approval-mode", edit ? "auto_edit" : "plan", "-p", prompt]
        case .copilot: (edit ? ["--allow-tool=write"] : []) + (reply.map { ["--resume=\($0)"] } ?? []) + ["-p", prompt]
        case .droid: ["exec"] + (edit ? ["--auto", "low"] : []) + resume("-s") + [prompt]
        case .goose: ["run"] + resume("--resume", "--session-id") + ["-t", prompt]
        case .cline: ["--plan"] + resume("--id") + [prompt]
        case .kiro: ["chat", "--no-interactive", "--trust-tools=\(edit ? "read,grep,write" : "read,grep")"] + resume("--resume-id") + [prompt]
        case .qwen: resume("--resume") + ["--approval-mode", edit ? "auto-edit" : "plan", "-p", prompt]
        case .devin: ["--permission-mode", edit ? "accept-edits" : "normal"] + resume("-r") + ["-p", "--", prompt]
        case .grok: resume("-r") + ["-p", prompt]
        case .pi: ["-p", "--tools", edit ? "read,grep,find,ls,edit,write" : "read,grep,find,ls"] + resume("--session") + [prompt]
        case .hermes: ["chat", "-Q"] + resume("--resume") + ["-q", prompt]
        }
    }
}
