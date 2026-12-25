// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SQLite3
import SwiftUI

/// Where each coding agent keeps its session logs, and how to read a step from them.
/// Everything is read-only, and only a tool's kind and a file's name are kept.
extension AgentActivityMonitor.Agent {
    /// Its name where space is short.
    var appName: String { self == .claude ? "Claude" : rawValue }

    /// The colour of its bot, for agents without a mascot.
    var color: Color {
        switch self {
        case .claude: SimpleClawdView.terracotta
        case .codex: Color(white: 0.75)
        case .cursor: Color(white: 0.86)
        case .antigravity: Color(red: 0.25, green: 0.55, blue: 1)
        case .openCode: Color(red: 0.55, green: 0.6, blue: 0.68)
        case .gemini: Color(red: 0.42, green: 0.55, blue: 0.96)
        case .copilot: Color(red: 0.5, green: 0.42, blue: 0.95)
        case .droid: Color(red: 0.35, green: 0.78, blue: 0.4)
        case .goose: Color(red: 0.2, green: 0.72, blue: 0.68)
        case .cline: Color(red: 0.3, green: 0.75, blue: 0.95)
        case .kiro: Color(red: 0.46, green: 0.33, blue: 0.95)
        case .qwen: Color(red: 0.36, green: 0.38, blue: 0.9)
        case .devin: Color(red: 0.12, green: 0.62, blue: 0.85)
        case .grok: Color(white: 0.58)
        case .pi: Color(red: 0.62, green: 0.85, blue: 0.3)
        case .hermes: Color(red: 0.93, green: 0.8, blue: 0.3)
        }
    }

    /// Folders its sessions are in, from the home folder.
    var roots: [String] {
        switch self {
        case .claude: [".claude/projects", ".config/claude/projects"]
        case .codex: [".codex/sessions"]
        case .cursor: [".cursor/projects"]
        case .antigravity: [".gemini/antigravity", ".gemini/antigravity-cli", ".gemini/antigravity-ide"]
        case .openCode: [".local/share/opencode"]
        case .gemini: [".gemini/tmp"]
        case .copilot: [".copilot/session-state"]
        case .droid: [".factory/sessions"]
        case .goose: [".local/share/goose/sessions", "Library/Application Support/goose/sessions"]
        case .cline: [".cline/data/sessions"]
        case .kiro: [".kiro/sessions/cli"]
        case .qwen: [".qwen/projects"]
        case .devin: [".local/share/devin/cli"]
        case .grok: [".grok/sessions"]
        case .pi: [".pi/agent/sessions"]
        case .hermes: [".hermes"]
        }
    }

    enum Log: Equatable { case lines, document, database(String) }

    /// The agent a changed file belongs to and how to read it; nil for files that aren't logs.
    static func log(at path: String) -> (agent: Self, kind: Log)? {
        guard let agent = allCases.first(where: { $0.roots.contains { path.contains("/\($0)/") } }) else { return nil }
        let name = (path as NSString).lastPathComponent
        let database: String? = switch agent {
        case .openCode: "opencode.db"
        case .goose, .devin: "sessions.db"
        case .hermes: "state.db"
        default: nil
        }
        if let database, name == database || name == database + "-wal" {
            return (agent, .database((path as NSString).deletingLastPathComponent + "/" + database))
        }
        let isLines: Bool = switch agent {
        case .claude, .codex, .droid, .kiro, .pi: name.hasSuffix(".jsonl")
        case .cursor: name.hasSuffix(".jsonl") && path.contains("/agent-transcripts/")
        case .gemini, .qwen: name.hasSuffix(".jsonl") && path.contains("/chats/")
        case .antigravity: name == "transcript.jsonl"
        case .copilot: name == "events.jsonl"
        case .devin: name == "log.jsonl"
        case .grok: name == "updates.jsonl"
        case .openCode, .goose, .hermes, .cline: false
        }
        if isLines { return (agent, .lines) }
        return agent == .cline && name.hasSuffix(".messages.json") ? (agent, .document) : nil
    }

    /// The id the agent itself knows a session by, from where its log is.
    func sessionID(log path: String) -> String {
        let url = URL(fileURLWithPath: path), stem = url.deletingPathExtension().lastPathComponent
        switch self {
        case .codex: return String(stem.suffix(36))
        case .copilot, .grok, .devin, .cline: return url.deletingLastPathComponent().lastPathComponent
        case .pi: return stem.split(separator: "_").last.map(String.init) ?? stem
        case .antigravity:
            let parts = url.pathComponents
            return parts.firstIndex(of: "brain").flatMap { parts.indices.contains($0 + 1) ? parts[$0 + 1] : nil } ?? stem
        default: return stem
        }
    }
}

extension AgentActivityMonitor {
    struct Header: Equatable { var id: String?, folder: String?, model: String? }

    /// What a session's first line, or the file beside its log, says about it.
    nonisolated static func header(log path: String, agent: Agent) -> Header {
        let url = URL(fileURLWithPath: path), dir = url.deletingLastPathComponent()
        func json(_ url: URL) -> [String: Any] {
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        }
        func firstLine() -> [String: Any] {
            guard let handle = FileHandle(forReadingAtPath: path) else { return [:] }
            defer { try? handle.close() }
            let head = (try? handle.read(upToCount: 262_144)) ?? Data()
            return head.split(separator: 0x0A).first.flatMap { try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any] } ?? [:]
        }
        switch agent {
        case .codex:
            return Header(folder: (firstLine()["payload"] as? [String: Any])?["cwd"] as? String)
        case .copilot:
            let data = firstLine()["data"] as? [String: Any]
            return Header(folder: (data?["context"] as? [String: Any])?["cwd"] as? String, model: data?["selectedModel"] as? String)
        case .droid, .pi:
            let line = firstLine()
            return Header(id: line["id"] as? String, folder: line["cwd"] as? String)
        case .gemini:
            // …/tmp/<project>/chats/session-….jsonl; projects.json maps folders to those project names.
            let project = dir.deletingLastPathComponent()
            let known = json(project.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("projects.json"))["projects"] as? [String: String]
            return Header(id: firstLine()["sessionId"] as? String, folder: known?.first { $0.value == project.lastPathComponent }?.key)
        case .kiro:
            let meta = json(url.deletingPathExtension().appendingPathExtension("json"))
            return Header(id: meta["session_id"] as? String, folder: meta["cwd"] as? String)
        case .grok:
            let meta = json(dir.appendingPathComponent("summary.json")), info = meta["info"] as? [String: Any]
            return Header(id: info?["id"] as? String, folder: info?["cwd"] as? String ?? dir.deletingLastPathComponent().lastPathComponent.removingPercentEncoding,
                          model: meta["current_model_id"] as? String)
        case .devin:
            let meta = json(dir.appendingPathComponent("meta.json"))
            return Header(id: meta["id"] as? String, folder: meta["working_directory"] as? String ?? (meta["workspace_dirs"] as? [String])?.first,
                          model: meta["model"] as? String)
        case .cline:
            let id = dir.lastPathComponent, meta = json(dir.appendingPathComponent("\(id).json"))
            return Header(id: meta["session_id"] as? String, folder: meta["cwd"] as? String ?? meta["workspace_root"] as? String, model: meta["model"] as? String)
        case .cursor:
            let parts = url.pathComponents
            return Header(folder: parts.firstIndex(of: "agent-transcripts").flatMap { $0 > 0 ? folder(slug: parts[$0 - 1]) : nil })
        default: return Header()
        }
    }

    /// Cursor names a project's folder by its path with dashes ("Users-me-my-app"); finds the folder that exists.
    nonisolated static func folder(slug: String) -> String? {
        var path = "", parts = slug.split(separator: "-").map(String.init)[...]
        while !parts.isEmpty {
            // The longest run of parts that is a folder here, so "my-app" wins over "my".
            guard let n = (1...parts.count).reversed().first(where: {
                FileManager.default.fileExists(atPath: path + "/" + parts.prefix($0).joined(separator: "-"))
            }) else { return nil }
            path += "/" + parts.prefix(n).joined(separator: "-")
            parts = parts.dropFirst(n)
        }
        return path.isEmpty ? nil : path
    }

    /// The project a folder belongs to. An agent's own worktree counts as the repository it came from.
    nonisolated static func project(folder: String) -> String {
        let root = folder.components(separatedBy: "/.claude/worktrees/")[0]
        return URL(fileURLWithPath: root).lastPathComponent
    }

    // MARK: Lines

    /// One log line from any agent but Claude Code and Codex.
    nonisolated static func parseOther(_ obj: [String: Any], agent: Agent) -> Parsed? {
        let type = obj["type"] as? String
        let message = obj["message"] as? [String: Any]
        var parsed = Parsed(event: .thinking, cwd: obj["cwd"] as? String, timestamp: date(obj["timestamp"]))
        switch agent {
        case .cursor:
            if type == "turn_ended" { parsed.event = obj["status"] as? String == "error" ? .failed : .finished; return parsed }
            guard obj["role"] as? String == "assistant" else { return nil }
            // Only turn_ended ends a turn here: Cursor writes text between tools too.
            if let tool = tools(message?["content"]).last { parsed.event = .tool(tool) }
        case .droid:
            guard type == "message", message?["role"] as? String == "assistant" else { return nil }
            parsed.event = turn(tools(message?["content"]), text: text(message?["content"]))
        case .pi:
            guard type == "message", message?["role"] as? String == "assistant" else { return nil }
            parsed.model = message?["model"] as? String
            switch message?["stopReason"] as? String {
            case "stop"?, "length"?: parsed.event = .finished
            case "error"?: parsed.event = .failed
            case "aborted"?: parsed.event = .closed
            default: if let tool = tools(message?["content"]).last { parsed.event = .tool(tool) }
            }
        case .gemini:
            if type == "error" { parsed.event = .failed; return parsed }
            guard type == "gemini" else { return nil }
            parsed.model = obj["model"] as? String
            let calls = (obj["toolCalls"] as? [[String: Any]] ?? []).map { describe($0["name"] as? String ?? "", arguments($0["args"])) }
            parsed.event = turn(calls, text: text(obj["content"]))
        case .qwen:
            guard type == "assistant" else { return nil }
            parsed.model = obj["model"] as? String
            let parts = message?["parts"] as? [[String: Any]] ?? []
            let calls = parts.compactMap { $0["functionCall"] as? [String: Any] }.map { describe($0["name"] as? String ?? "", arguments($0["args"])) }
            parsed.event = turn(calls, text: parts.contains { $0["text"] != nil && $0["thought"] as? Bool != true })
        case .copilot:
            let data = obj["data"] as? [String: Any] ?? [:]
            switch type {
            case "tool.execution_start": parsed.event = .tool(describe(data["toolName"] as? String ?? "", arguments(data["arguments"])))
            case "subagent.started": parsed.event = .tool("Running a subagent")
            case "assistant.turn_start": break
            case "assistant.message":
                guard (data["toolRequests"] as? [Any] ?? []).isEmpty, data["parentToolCallId"] == nil, text(data["content"]) else { return parsed }
                parsed.event = .finished
            case "session.error": parsed.event = .failed
            case "abort", "session.shutdown": parsed.event = .closed
            default: return nil
            }
        case .kiro:
            let data = obj["data"] as? [String: Any] ?? [:]
            guard obj["kind"] as? String == "AssistantMessage" else { return nil }
            parsed.timestamp = date((data["meta"] as? [String: Any])?["timestamp"])
            let content = data["content"] as? [[String: Any]] ?? []
            let calls = content.filter { $0["kind"] as? String == "toolUse" }.compactMap { $0["data"] as? [String: Any] }
                .map { describe($0["name"] as? String ?? "", arguments($0["input"])) }
            parsed.event = turn(calls, text: content.contains { $0["kind"] as? String == "text" })
        case .antigravity:
            parsed.timestamp = date(obj["created_at"])
            let calls = obj["tool_calls"] as? [[String: Any]] ?? []
            // Arguments arrive as JSON inside JSON, so a folder can be wrapped in quotes.
            parsed.cwd = calls.lazy.compactMap { ($0["args"] as? [String: Any])?["Cwd"] as? String }.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            switch type {
            case "PLANNER_RESPONSE": parsed.event = turn(calls.map { describe($0["name"] as? String ?? "", arguments($0["args"])) }, text: text(obj["content"]))
            case "RUN_COMMAND": parsed.event = .thinking   // its result; the call was logged with the response
            case "ERROR_MESSAGE": parsed.event = .failed
            default: return nil
            }
        case .grok:
            guard let update = (obj["params"] as? [String: Any])?["update"] as? [String: Any] else { return nil }
            switch update["sessionUpdate"] as? String {
            case "tool_call": parsed.event = .tool(describe(update["title"] as? String ?? "", arguments(update["rawInput"])))
            case "agent_message_chunk", "agent_thought_chunk": break
            case "turn_completed": parsed.event = .finished
            default: return nil
            }
        case .devin:
            guard obj["kind"] as? String == "node", let message = (obj["node"] as? [String: Any])?["message"] as? [String: Any],
                  message["role"] as? String == "assistant" else { return nil }
            parsed.timestamp = date(obj["at"])
            parsed.model = (message["metadata"] as? [String: Any])?["generation_model"] as? String
            parsed.event = turn(functionCalls(message["tool_calls"]), text: text(message["content"]))
        default: return nil
        }
        return parsed
    }

    /// Cline rewrites its whole conversation each time; returns the assistant's messages.
    nonisolated static func parseDocument(_ data: Data) -> [Parsed] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let messages = root["messages"] as? [[String: Any]] else { return [] }
        return messages.filter { $0["role"] as? String == "assistant" }.map {
            Parsed(event: turn(tools($0["content"]), text: text($0["content"])), timestamp: date($0["ts"]))
        }
    }

    /// A turn goes on while it calls tools, and ends with words and no call.
    nonisolated private static func turn(_ calls: [String], text: Bool) -> Event {
        calls.last.map { .tool($0) } ?? (text ? .finished : .thinking)
    }

    /// The calls in a message's content blocks, described.
    nonisolated private static func tools(_ content: Any?) -> [String] {
        (content as? [[String: Any]] ?? []).filter { ["tool_use", "toolCall"].contains($0["type"] as? String) }
            .map { describe($0["name"] as? String ?? "", arguments($0["input"] ?? $0["arguments"])) }
    }

    /// Calls in the OpenAI shape: `[{function: {name, arguments: "{…}"}}]`.
    nonisolated private static func functionCalls(_ calls: Any?) -> [String] {
        (calls as? [[String: Any]] ?? []).map { $0["function"] as? [String: Any] ?? $0 }
            .map { describe($0["name"] as? String ?? "", arguments($0["arguments"])) }
    }

    nonisolated private static func text(_ content: Any?) -> Bool {
        if let string = content as? String { return !string.isEmpty }
        return (content as? [[String: Any]] ?? []).contains { !($0["text"] as? String ?? "").isEmpty }
    }

    nonisolated private static func arguments(_ value: Any?) -> [String: Any] { value as? [String: Any] ?? object(value) ?? [:] }

    nonisolated private static func object(_ value: Any?) -> [String: Any]? {
        (value as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    /// An ISO date, or seconds or milliseconds since 1970.
    nonisolated static func date(_ value: Any?) -> Date? {
        if let string = value as? String { return iso(string) }
        guard let n = (value as? NSNumber)?.doubleValue, n > 0 else { return nil }
        return Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
    }

    // MARK: Tools

    /// What a tool is doing, plus at most a file name; commands and queries are never shown.
    nonisolated static func describe(_ name: String, _ input: [String: Any]) -> String {
        if name.hasPrefix("mcp__") {   // mcp__server__tool_name → "Using tool name"
            return "Using \((name.components(separatedBy: "__").last ?? "a tool").replacingOccurrences(of: "_", with: " "))"
        }
        let file = ["file_path", "filePath", "path", "notebook_path", "target_file", "TargetFile", "AbsolutePath", "absolute_path"].lazy
            .compactMap { input[$0] as? String }.first
            .map { URL(fileURLWithPath: $0.trimmingCharacters(in: CharacterSet(charactersIn: "\""))).lastPathComponent }
        // Agents spell the same tool many ways: "run_shell_command", "RunCommand", "developer__shell".
        let key = (name.components(separatedBy: "__").last ?? name).lowercased().filter(\.isLetter)
        switch key {
        case "edit", "multiedit", "write", "notebookedit", "create", "createfile", "applypatch", "patch", "replace", "writefile", "editfile", "deletefile",
             "strreplace", "strreplaceeditor", "strreplacebasededittool", "searchreplace", "writetofile", "replaceinfile", "replacefilecontent",
             "multireplacefilecontent", "fswrite", "texteditor", "editor":
            return "Editing \(file ?? "files")"
        case "read", "readfile", "readfiles", "readmanyfiles", "view", "viewfile", "fsread", "openfile": return "Reading \(file ?? "files")"
        case "bash", "shell", "execute", "exec", "execcommand", "localshell", "terminal", "runcommand", "runcommands", "runshellcommand", "executecommand",
             "executebash", "runterminalcmd", "runterminalcommand", "powershell", "writestdin":
            return "Running a command"
        case "grep", "glob", "ls", "search", "searchfiles", "searchfilecontent", "listdir", "listdirectory", "listfiles", "grepsearch", "codebasesearch",
             "find", "findbyname", "filesearch", "semanticsearch", "code", "tree":
            return "Searching"
        case "webfetch", "websearch", "googlewebsearch", "searchweb", "readurlcontent", "fetch", "fetchwebcontent", "browser", "browseraction", "webextract":
            return "Browsing the web"
        case "task", "agent", "subagent", "spawnagent", "spawnsubagent", "invokesubagent", "delegatetask", "newtask", "delegate": return "Running a subagent"
        case "todowrite", "todoread", "todo", "updateplan", "updatetodolist", "writetodos", "exitplanmode", "tasktracker": return "Planning"
        case "": return "Working"
        default: return "Using \(name.replacingOccurrences(of: "_", with: " "))"
        }
    }

    // MARK: Databases

    struct Row: Sendable { var key: String, session: String, model: String?, parsed: Parsed }

    /// Messages an agent added to its SQLite database after `since`, oldest first. Opened read-only.
    nonisolated static func rows(database path: String, agent: Agent, since: Double) -> [Row] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else { sqlite3_close(db); return [] }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 300)
        /// Every query selects: row id, session, time in seconds, role or kind, JSON, folder, model, extra.
        func query(_ sql: String) -> [[String?]] {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
            defer { sqlite3_finalize(statement) }
            var out: [[String?]] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                out.append((0..<sqlite3_column_count(statement)).map { sqlite3_column_text(statement, $0).map { String(cString: $0) } })
            }
            return out
        }
        func event(_ row: [String?], _ json: Any) -> Event? {
            let body = json as? [String: Any] ?? [:]
            switch agent {
            case .openCode where row[3] == "part":
                switch body["type"] as? String {
                case "tool":
                    guard let state = body["state"] as? [String: Any], state["status"] as? String != "pending" else { return nil }
                    return .tool(describe(body["tool"] as? String ?? "", arguments(state["input"])))
                case "step-finish": return body["reason"] as? String == "tool-calls" ? .thinking : .finished
                case "reasoning": return .thinking
                default: return nil
                }
            case .openCode:
                guard row[3] == "assistant" else { return nil }
                if body["error"] is [String: Any] { return .failed }
                if let finish = body["finish"] as? String, finish != "tool-calls" { return .finished }
                let calls = (body["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "tool" }
                return calls.last.map { .tool(describe($0["name"] as? String ?? "", arguments(($0["state"] as? [String: Any])?["input"]))) } ?? .thinking
            case .goose:
                guard row[3] == "assistant" else { return nil }
                let content = json as? [[String: Any]] ?? []
                let calls = content.filter { $0["type"] as? String == "toolRequest" }
                    .compactMap { ($0["toolCall"] as? [String: Any])?["value"] as? [String: Any] }
                    .map { describe($0["name"] as? String ?? "", arguments($0["arguments"])) }
                return turn(calls, text: text(json))
            case .hermes:
                guard row[3] == "assistant" else { return nil }
                return functionCalls(json).last.map { .tool($0) } ?? (row[7] == "stop" ? .finished : .thinking)
            case .devin:
                guard body["role"] as? String == "assistant" else { return nil }
                return turn(functionCalls(body["tool_calls"]), text: text(body["content"]))
            default: return nil
            }
        }
        /// Seconds, whether a column holds seconds or milliseconds.
        func seconds(_ column: String) -> String { "(CASE WHEN \(column) > 1e11 THEN \(column) / 1000.0 ELSE \(column) END)" }
        let sql: [String] = switch agent {
        case .openCode: [
            // 1.x keeps parts, 2.x whole messages. A child session is a subagent, so its end isn't the session's.
            "SELECT p.id, p.session_id, p.time_updated / 1000.0, 'part', p.data, s.directory, NULL, s.parent_id FROM part p JOIN session s ON s.id = p.session_id WHERE p.time_updated / 1000.0 >= \(since) ORDER BY p.time_updated LIMIT 500",
            "SELECT m.id, m.session_id, m.time_updated / 1000.0, m.type, m.data, s.directory, NULL, s.parent_id FROM session_message m JOIN session_v2 s ON s.id = m.session_id WHERE m.time_updated / 1000.0 >= \(since) ORDER BY m.time_updated LIMIT 500",
        ]
        case .goose: ["SELECT m.id, m.session_id, \(seconds("m.created_timestamp")) AS t, m.role, m.content_json, s.working_dir, NULL, NULL FROM messages m JOIN sessions s ON s.id = m.session_id WHERE t >= \(since) ORDER BY m.id LIMIT 500"]
        case .hermes: ["SELECT m.id, m.session_id, m.timestamp, m.role, m.tool_calls, s.cwd, s.model, m.finish_reason FROM messages m JOIN sessions s ON s.id = m.session_id WHERE m.timestamp >= \(since) ORDER BY m.id LIMIT 500"]
        case .devin: ["SELECT m.row_id, m.session_id, \(seconds("m.created_at")) AS t, NULL, m.chat_message, s.working_directory, s.model, NULL FROM message_nodes m JOIN sessions s ON s.id = m.session_id WHERE t >= \(since) ORDER BY m.row_id LIMIT 500"]
        default: []
        }
        return sql.flatMap(query).compactMap { row in
            guard let id = row[0], let session = row[1], let time = row[2].flatMap(Double.init) else { return nil }
            let json = (row[4]?.data(using: .utf8)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [String: Any]()
            guard var event = event(row, json) else { return nil }
            if agent == .openCode, row[7] != nil, event == .finished { event = .thinking }
            return Row(key: "\(id) \(event)", session: session, model: row[6],
                       parsed: Parsed(event: event, cwd: row[5], timestamp: Date(timeIntervalSince1970: time), model: row[6]))
        }
    }
}
