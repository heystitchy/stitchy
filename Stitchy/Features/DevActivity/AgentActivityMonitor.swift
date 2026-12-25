// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Observation

/// Live coding-agent activity from the session logs 16 agents write while they
/// work (see CodingAgents.swift for where and how). Read-only and local. Stitchy
/// shows only the tool in use and a file name: never commands, prompts or replies.
@MainActor @Observable
final class AgentActivityMonitor {
    enum Agent: String, CaseIterable, Codable {
        case claude = "Claude Code", codex = "Codex", cursor = "Cursor", antigravity = "Antigravity", openCode = "OpenCode", gemini = "Gemini CLI"
        case copilot = "Copilot CLI", droid = "Factory Droid", goose = "Goose", cline = "Cline", kiro = "Kiro", qwen = "Qwen Code"
        case devin = "Devin", grok = "Grok", pi = "Pi", hermes = "Hermes"
    }

    struct Session: Identifiable, Equatable {
        let id: String          // log file path
        let agent: Agent
        var project: String
        var status: String
        var updated: Date
        var started = Date()
        var finished: Date?
        /// The latest steps, oldest first; the same step repeated is one entry with a count.
        var steps: [Step] = []
        var stepCount = 0
        var added = 0
        var removed = 0
        var model: String?
        /// Tokens the last reply read as context.
        var contextTokens: Int?
        var folder: String?
        /// Runs in an agent's own app rather than a terminal.
        var inApp = false
        /// What the agent itself calls the session, for replying to it.
        var sessionID: String?
        /// Ended by an error rather than an answer.
        var failed = false
        /// Kept by Claude Code's background service, which has to let go before a reply can continue it.
        var inBackground = false
    }

    struct Step: Identifiable, Equatable {
        let id: Int
        let text: String
        var date: Date
        var count = 1
    }

    enum Event: Equatable, Sendable {
        case tool(String), thinking, finished, edited(added: Int, removed: Int)
        /// Stopped by an error.
        case failed
        /// Interrupted or quit: over, with nothing to announce.
        case closed
    }

    private(set) var sessions: [String: Session] = [:]
    /// Sessions that finished since launch, newest first.
    private(set) var recent: [Session] = []
    @ObservationIgnored var onFinished: ((Session) -> Void)?
    @ObservationIgnored private var offsets: [String: UInt64] = [:]
    @ObservationIgnored private var watcher: FileWatcher?
    @ObservationIgnored private var watched: [String] = []
    @ObservationIgnored private var running = false
    /// Database agents: messages already read, how far, and which databases are being read right now.
    @ObservationIgnored private var seen: Set<String> = []
    @ObservationIgnored private var cursors: [String: Double] = [:]
    @ObservationIgnored private var querying: Set<String> = []
    @ObservationIgnored private var queued: Set<String> = []
    @ObservationIgnored private var pruneTask: Task<Void, Never>?
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private let home: URL
    /// A session with no new log lines for this long is no longer "live".
    static let idleTimeout: TimeInterval = 120

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    /// The most recently active session.
    var live: Session? { sessions.values.max { $0.updated < $1.updated } }

    func start() {
        guard !running else { return }
        running = true
        startedAt = Date()
        watch()
    }

    /// Picks up agents installed since the last look.
    func refreshAgents() { if running { watch() } }

    private func watch() {
        let roots = Agent.allCases.flatMap(\.roots).map { home.appendingPathComponent($0).path }.filter { FileManager.default.fileExists(atPath: $0) }
        guard roots != watched else { return }
        watched = roots
        watcher = FileWatcher(paths: roots, latency: 0.4) { [weak self] paths in
            var databases: Set<String> = []
            for path in Set(paths) {
                guard let (agent, kind) = Agent.log(at: path) else { continue }
                switch kind {
                case .lines: self?.ingest(path, agent: agent)
                case .document: self?.ingestDocument(path, agent: agent)
                case .database(let db): if databases.insert(db).inserted { self?.ingestDatabase(db, agent: agent) }
                }
            }
        }
    }

    func stop() {
        running = false
        watcher = nil
        watched = []
        pruneTask?.cancel()
        pruneTask = nil
        sessions = [:]
        offsets = [:]
        seen = []
        cursors = [:]
    }

    /// Sample sessions for design snapshots.
    func loadPreview(_ live: [Session], recent: [Session] = []) {
        sessions = Dictionary(uniqueKeysWithValues: live.map { ($0.id, $0) })
        self.recent = recent
    }

    // MARK: Reading

    private func ingest(_ path: String, agent: Agent) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        // First sight: only the tail, and only lines written after Stitchy started watching.
        let firstSight = offsets[path] == nil
        var start = offsets[path] ?? (size > 32_768 ? size - 32_768 : 0)
        if start > size { start = 0 }   // file was truncated or replaced
        try? handle.seek(toOffset: start)
        let data = handle.readDataToEndOfFile()
        // Keep a partial last line for next time.
        guard let lastNewline = data.lastIndex(of: 0x0A) else { offsets[path] = start; return }
        offsets[path] = start + UInt64(data.distance(from: data.startIndex, to: lastNewline) + 1)
        // Some logs carry no dates; in a file made since Stitchy started, every line is new.
        let created = (try? FileManager.default.attributesOfItem(atPath: path))?[.creationDate] as? Date
        let isNew = (created ?? .distantPast) > startedAt
        for line in data[data.startIndex...lastNewline].split(separator: 0x0A) {
            guard let parsed = Self.parse(Data(line), agent: agent) else { continue }
            // Undated lines can't be placed in time, so first sight skips them too (no stale "finished").
            if firstSight, (parsed.timestamp ?? (isNew ? Date() : .distantPast)) < startedAt.addingTimeInterval(-5) { continue }
            apply(parsed, path: path, agent: agent)
        }
    }

    /// A conversation that is rewritten whole: takes the messages dated after the last one read.
    private func ingestDocument(_ path: String, agent: Agent) {
        guard let data = FileManager.default.contents(atPath: path) else { return }
        let since = cursors[path] ?? startedAt.timeIntervalSince1970
        for parsed in Self.parseDocument(data) {
            guard let time = parsed.timestamp?.timeIntervalSince1970, time > since else { continue }
            cursors[path] = time
            apply(parsed, path: path, agent: agent)
        }
    }

    private func ingestDatabase(_ db: String, agent: Agent) {
        guard querying.insert(db).inserted else { queued.insert(db); return }
        let since = cursors[db] ?? startedAt.timeIntervalSince1970
        Task { [weak self] in
            let rows = await Task.detached(priority: .utility) { Self.rows(database: db, agent: agent, since: since) }.value
            guard let self else { return }
            self.querying.remove(db)
            let again = self.queued.remove(db) != nil
            guard self.running else { return }
            for row in rows where self.seen.insert("\(db) \(row.key)").inserted {
                self.cursors[db] = row.parsed.timestamp?.timeIntervalSince1970 ?? since
                // Devin also writes some sessions as a log, which is read on its own.
                let log = (db as NSString).deletingLastPathComponent + "/sessions/\(row.session)/log.jsonl"
                if agent == .devin, FileManager.default.fileExists(atPath: log) { continue }
                self.apply(row.parsed, path: "\(db)#\(row.session)", agent: agent, id: row.session)
            }
            if again { self.ingestDatabase(db, agent: agent) }
        }
    }

    private func apply(_ parsed: Parsed, path: String, agent: Agent, id: String? = nil) {
        switch parsed.event {
        case .edited, .closed: if sessions[path] == nil { return }
        default: break
        }
        var session = sessions[path] ?? {
            // A new turn in a session seen before keeps what is known about it.
            if var known = recent.first(where: { $0.id == path }) {
                (known.finished, known.failed, known.started, known.steps, known.stepCount, known.added, known.removed) = (nil, false, Date(), [], 0, 0, 0)
                return known
            }
            var new = Session(id: path, agent: agent, project: "", status: "Working", updated: Date())
            let header = id == nil ? Self.header(log: path, agent: agent) : Header()
            new.sessionID = id ?? header.id ?? agent.sessionID(log: path)
            new.model = header.model
            if let folder = header.folder { (new.folder, new.project) = (folder, Self.project(folder: folder)) }
            return new
        }()
        if let cwd = parsed.cwd { session.project = Self.project(folder: cwd); session.folder = cwd }
        if let model = parsed.model { session.model = model }
        if let context = parsed.contextTokens { session.contextTokens = context }
        if parsed.inApp { session.inApp = true }
        if parsed.inBackground { session.inBackground = true }
        session.updated = Date()
        switch parsed.event {
        case .tool(let status):
            session.status = status
            session.record(status, at: parsed.timestamp ?? Date())
        case .thinking: session.status = "Thinking"
        case .edited(let added, let removed):
            session.added += added
            session.removed += removed
        case .finished, .failed, .closed:
            sessions[path] = nil
            session.finished = Date()
            session.failed = parsed.event == .failed
            if session.failed { session.status = parsed.reason ?? "Stopped with an error" }
            recent = Array(([session] + recent.filter { $0.id != path }).prefix(4))
            if parsed.event != .closed { onFinished?(session) }
            return
        }
        sessions[path] = session
        schedulePrune()
    }

    private func schedulePrune() {
        guard pruneTask == nil else { return }
        pruneTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self else { return }
                let cutoff = Date().addingTimeInterval(-Self.idleTimeout)
                self.sessions = self.sessions.filter { $0.value.updated > cutoff }
                if self.sessions.isEmpty { self.pruneTask = nil; return }
            }
        }
    }

    // MARK: Parsing (pure, tested)

    struct Parsed: Equatable, Sendable {
        var event: Event
        var cwd: String?
        var timestamp: Date?
        var model: String?
        var contextTokens: Int?
        var inApp = false
        var inBackground = false
        /// Why it failed, in our words.
        var reason: String?
    }

    /// Lines added and removed, from the patch Claude Code logs after an edit.
    nonisolated static func lineChanges(_ result: Any?) -> (added: Int, removed: Int)? {
        guard let hunks = (result as? [String: Any])?["structuredPatch"] as? [[String: Any]] else { return nil }
        let lines = hunks.flatMap { $0["lines"] as? [String] ?? [] }
        return (lines.count { $0.hasPrefix("+") }, lines.count { $0.hasPrefix("-") })
    }

    nonisolated static func parse(_ line: Data, agent: Agent) -> Parsed? {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        let timestamp = date(obj["timestamp"])
        switch agent {
        case .claude:
            if obj["type"] as? String == "user", let change = lineChanges(obj["toolUseResult"]) {
                return Parsed(event: .edited(added: change.added, removed: change.removed), cwd: nil, timestamp: timestamp)
            }
            guard obj["type"] as? String == "assistant", let message = obj["message"] as? [String: Any] else { return nil }
            let sidechain = obj["isSidechain"] as? Bool ?? false
            var parsed = Parsed(event: .thinking, cwd: obj["cwd"] as? String, timestamp: timestamp,
                                inApp: obj["entrypoint"] as? String == "claude-desktop", inBackground: obj["sessionKind"] as? String == "bg")
            // A subagent's model and context aren't the session's.
            if !sidechain, let model = message["model"] as? String, model != "<synthetic>" {
                parsed.model = model
                if let usage = message["usage"] as? [String: Any] {
                    parsed.contextTokens = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"]
                        .reduce(0) { $0 + ((usage[$1] as? NSNumber)?.intValue ?? 0) }
                }
            }
            if obj["isApiErrorMessage"] as? Bool == true, !sidechain {
                parsed.event = .failed
                parsed.reason = switch obj["error"] as? String {
                case "authentication_failed"?, "oauth_org_not_allowed"?: "Not logged in. Run /login in Claude Code"
                case "rate_limit"?: "Usage limit reached"
                case "billing_error"?: "Billing problem"
                case "overloaded"?, "server_error"?: "Claude is having trouble. Try again later"
                default: nil
                }
                return parsed
            }
            if message["stop_reason"] as? String == "end_turn", !sidechain { parsed.event = .finished; return parsed }
            let content = message["content"] as? [[String: Any]] ?? []
            if let tool = content.last(where: { $0["type"] as? String == "tool_use" }), let name = tool["name"] as? String {
                parsed.event = .tool(describe(name, tool["input"] as? [String: Any] ?? [:]))
            }
            return parsed
        case .codex:
            let payload = obj["payload"] as? [String: Any] ?? [:]
            let kind = payload["type"] as? String
            switch (obj["type"] as? String, kind) {
            case ("event_msg", "task_complete"?): return Parsed(event: .finished, cwd: nil, timestamp: timestamp)
            case ("event_msg", "turn_aborted"?): return Parsed(event: .closed, cwd: nil, timestamp: timestamp)
            case ("event_msg", "agent_reasoning"?): return Parsed(event: .thinking, cwd: nil, timestamp: timestamp)
            case ("response_item", "function_call"?), ("response_item", "custom_tool_call"?):
                return Parsed(event: .tool(describe(payload["name"] as? String ?? "", [:])), cwd: nil, timestamp: timestamp)
            case ("session_meta", _), ("turn_context", _):
                guard let cwd = payload["cwd"] as? String else { return nil }
                return Parsed(event: .thinking, cwd: cwd, timestamp: timestamp)
            default: return nil
            }
        default: return parseOther(obj, agent: agent)
        }
    }

    nonisolated static func iso(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

extension AgentActivityMonitor.Session {
    mutating func record(_ text: String, at date: Date) {
        stepCount += 1
        if let last = steps.indices.last, steps[last].text == text {
            steps[last].count += 1
            steps[last].date = date
        } else {
            steps.append(.init(id: stepCount, text: text, date: date))
            if steps.count > 12 { steps.removeFirst() }
        }
    }
}
