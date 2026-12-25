// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Stitchy

private typealias Monitor = AgentActivityMonitor
private typealias Agent = AgentActivityMonitor.Agent

private func scratch() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("stitchy-agents-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite struct CodingAgentTests {
    @Test func readsAStepFromEveryLineLog() {
        // One tool line and one end-of-turn line per agent, in the shapes they write.
        let lines: [(Agent, String, Monitor.Event)] = [
            (.cursor, #"{"role":"assistant","message":{"content":[{"type":"text","text":"x"},{"type":"tool_use","name":"StrReplace","input":{"path":"/a/B.swift"}}]}}"#, .tool("Editing B.swift")),
            (.cursor, #"{"role":"assistant","message":{"content":[{"type":"text","text":"working on it"}]}}"#, .thinking),
            (.cursor, #"{"type":"turn_ended","status":"success"}"#, .finished),
            (.cursor, #"{"type":"turn_ended","status":"error","error":"x"}"#, .failed),
            (.antigravity, #"{"source":"MODEL","type":"PLANNER_RESPONSE","content":"ok","tool_calls":[{"name":"run_command","args":{"Cwd":"\"/a/repo\"","CommandLine":"secret"}}],"created_at":"2026-01-01T00:00:01Z"}"#, .tool("Running a command")),
            (.antigravity, #"{"source":"MODEL","type":"PLANNER_RESPONSE","content":"Done.","created_at":"2026-01-01T00:00:01Z"}"#, .finished),
            (.gemini, #"{"type":"gemini","timestamp":"2026-01-01T00:00:01Z","model":"gemini-4","content":"","toolCalls":[{"name":"run_shell_command","args":{"command":"secret"}}]}"#, .tool("Running a command")),
            (.gemini, #"{"type":"gemini","timestamp":"2026-01-01T00:00:01Z","content":"Done."}"#, .finished),
            (.copilot, #"{"type":"tool.execution_start","data":{"toolName":"view","arguments":{"path":"/a/B.swift"}},"timestamp":"2026-01-01T00:00:01Z"}"#, .tool("Reading B.swift")),
            (.copilot, #"{"type":"assistant.message","data":{"content":"Done.","toolRequests":[]},"timestamp":"2026-01-01T00:00:01Z"}"#, .finished),
            (.copilot, #"{"type":"abort","data":{"reason":"user"}}"#, .closed),
            (.droid, #"{"type":"message","timestamp":"2026-01-01T00:00:01Z","message":{"role":"assistant","content":[{"type":"tool_use","name":"Execute","input":{"command":"secret"}}]}}"#, .tool("Running a command")),
            (.droid, #"{"type":"message","message":{"role":"assistant","content":[{"type":"text","text":"Done."}]}}"#, .finished),
            (.kiro, #"{"kind":"AssistantMessage","data":{"content":[{"kind":"toolUse","data":{"name":"fs_write","input":{"path":"/a/B.swift"}}}]}}"#, .tool("Editing B.swift")),
            (.kiro, #"{"kind":"AssistantMessage","data":{"content":[{"kind":"text","data":"Done."}]}}"#, .finished),
            (.qwen, #"{"type":"assistant","timestamp":"2026-01-01T00:00:01Z","cwd":"/a/repo","model":"qwen4","message":{"role":"model","parts":[{"functionCall":{"name":"read_file","args":{"file_path":"/a/B.swift"}}}]}}"#, .tool("Reading B.swift")),
            (.qwen, #"{"type":"assistant","message":{"parts":[{"text":"Done."}]}}"#, .finished),
            (.devin, #"{"kind":"node","at":1775645530.5,"node":{"id":2,"message":{"role":"assistant","tool_calls":[{"name":"grep","arguments":{}}]}}}"#, .tool("Searching")),
            (.grok, #"{"params":{"update":{"sessionUpdate":"tool_call","title":"run_terminal_command","rawInput":{"command":"secret"}}}}"#, .tool("Running a command")),
            (.grok, #"{"params":{"update":{"sessionUpdate":"turn_completed"}}}"#, .finished),
            (.pi, #"{"type":"message","message":{"role":"assistant","content":[{"type":"toolCall","name":"edit","arguments":{"path":"/a/B.swift"}}],"stopReason":"toolUse"}}"#, .tool("Editing B.swift")),
            (.pi, #"{"type":"message","message":{"role":"assistant","content":[{"type":"text","text":"Hi"}],"stopReason":"stop"}}"#, .finished),
        ]
        for (agent, line, event) in lines {
            #expect(Monitor.parse(Data(line.utf8), agent: agent)?.event == event, "\(agent.rawValue): \(line)")
        }
        #expect(Monitor.parse(Data(lines[4].1.utf8), agent: .antigravity)?.cwd == "/a/repo")
        // What the user writes is never a step.
        #expect(Monitor.parse(Data(#"{"role":"user","message":{"content":"secret"}}"#.utf8), agent: .cursor) == nil)
        let cline = Monitor.parseDocument(Data(#"{"messages":[{"role":"user","content":[],"ts":1767225600000},{"role":"assistant","content":[{"type":"tool_use","name":"run_commands","input":{}}],"ts":1767225601000},{"role":"assistant","content":[{"type":"text","text":"Done"}],"ts":1767225602000}]}"#.utf8))
        #expect(cline.map(\.event) == [.tool("Running a command"), .finished])
        #expect(cline.first?.timestamp == Date(timeIntervalSince1970: 1_767_225_601))
    }

    @Test func findsTheAgentAndSessionOfALog() {
        let cases: [(String, Agent, String)] = [
            ("/Users/me/.claude/projects/-a/1f0e.jsonl", .claude, "1f0e"),
            ("/Users/me/.codex/sessions/2026/12/22/rollout-2026-12-22T10-00-00-0199a213-81a0-7800-8aa1-bbab2a035a53.jsonl", .codex, "0199a213-81a0-7800-8aa1-bbab2a035a53"),
            ("/Users/me/.gemini/antigravity/brain/abc/.system/transcript.jsonl", .antigravity, "abc"),
            ("/Users/me/.gemini/tmp/app/chats/session-1.jsonl", .gemini, "session-1"),
            ("/Users/me/.copilot/session-state/abc/events.jsonl", .copilot, "abc"),
            ("/Users/me/.pi/agent/sessions/--a--/2026_abc.jsonl", .pi, "abc"),
        ]
        for (path, agent, id) in cases {
            #expect(Agent.log(at: path)?.agent == agent && Agent.log(at: path)?.kind == .lines)
            #expect(agent.sessionID(log: path) == id)
        }
        #expect(Agent.log(at: "/Users/me/.hermes/state.db-wal")?.kind == .database("/Users/me/.hermes/state.db"))
        #expect(Agent.log(at: "/Users/me/.cline/data/sessions/s/s.messages.json")?.kind == .document)
        #expect(Agent.log(at: "/Users/me/.cursor/projects/a/mcp.jsonl") == nil)
        #expect(Monitor.project(folder: "/a/repo/.claude/worktrees/blue-fox") == "repo")
    }

    @Test func readsDatabaseAgents() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        func database(_ name: String, _ sql: String) throws -> String {
            let path = dir.appendingPathComponent(name).path, p = Process()
            (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/sqlite3"), [path, sql])
            try p.run(); p.waitUntilExit()
            #expect(p.terminationStatus == 0)
            return path
        }
        let openCode = try database("opencode.db", """
        CREATE TABLE session(id TEXT, parent_id TEXT, directory TEXT); CREATE TABLE part(id TEXT, session_id TEXT, time_updated INTEGER, data TEXT);
        INSERT INTO session VALUES('s',NULL,'/a/repo'),('child','s','/a/repo');
        INSERT INTO part VALUES('old','s',1000,'{"type":"step-finish","reason":"stop"}'),
          ('p1','s',2000000,'{"type":"tool","tool":"edit","state":{"status":"running","input":{"filePath":"/a/B.swift"}}}'),
          ('p2','child',2001000,'{"type":"step-finish","reason":"stop"}'),('p3','s',2002000,'{"type":"step-finish","reason":"stop"}');
        """)
        let rows = Monitor.rows(database: openCode, agent: .openCode, since: 1500)
        #expect(rows.map(\.parsed.event) == [.tool("Editing B.swift"), .thinking, .finished])
        #expect(rows.first?.parsed.cwd == "/a/repo" && rows.first?.session == "s")
        let openCode2 = try database("opencode2.db", """
        CREATE TABLE session_v2(id TEXT, parent_id TEXT, directory TEXT); CREATE TABLE session_message(id TEXT, session_id TEXT, type TEXT, time_updated INTEGER, data TEXT);
        INSERT INTO session_v2 VALUES('s',NULL,'/a/repo');
        INSERT INTO session_message VALUES('m1','s','assistant',2000000,'{"content":[{"type":"tool","name":"bash","state":{"status":"running","input":{}}}]}'),
          ('m2','s','assistant',2001000,'{"content":[{"type":"text","text":"x"}],"finish":"stop"}');
        """)
        #expect(Monitor.rows(database: openCode2, agent: .openCode, since: 1500).map(\.parsed.event) == [.tool("Running a command"), .finished])
        let goose = try database("goose.db", """
        CREATE TABLE sessions(id TEXT, working_dir TEXT); CREATE TABLE messages(id INTEGER, session_id TEXT, role TEXT, content_json TEXT, created_timestamp INTEGER);
        INSERT INTO sessions VALUES('g','/a/repo');
        INSERT INTO messages VALUES(1,'g','user','[{"type":"text","text":"secret"}]',2000),
          (2,'g','assistant','[{"type":"toolRequest","id":"1","toolCall":{"status":"success","value":{"name":"developer__shell","arguments":{"command":"secret"}}}}]',2001),
          (3,'g','assistant','[{"type":"text","text":"Done"}]',2002);
        """)
        #expect(Monitor.rows(database: goose, agent: .goose, since: 1500).map(\.parsed.event) == [.tool("Running a command"), .finished])
        let hermes = try database("state.db", """
        CREATE TABLE sessions(id TEXT, model TEXT, cwd TEXT); CREATE TABLE messages(id INTEGER, session_id TEXT, role TEXT, tool_calls TEXT, timestamp REAL, finish_reason TEXT);
        INSERT INTO sessions VALUES('h','hermes-5','/a/repo');
        INSERT INTO messages VALUES(1,'h','assistant','[{"function":{"name":"web_search","arguments":"{}"}}]',2000.5,'tool_calls'),(2,'h','assistant',NULL,2001.5,'stop');
        """)
        #expect(Monitor.rows(database: hermes, agent: .hermes, since: 1500).map(\.parsed.event) == [.tool("Browsing the web"), .finished])
        let devin = try database("sessions.db", """
        CREATE TABLE sessions(id TEXT, model TEXT, working_directory TEXT); CREATE TABLE message_nodes(row_id INTEGER, session_id TEXT, chat_message TEXT, created_at INTEGER);
        INSERT INTO sessions VALUES('d','m','/a/repo'); INSERT INTO message_nodes VALUES(1,'d','{"role":"assistant","content":"Done"}',2000);
        """)
        #expect(Monitor.rows(database: devin, agent: .devin, since: 1500).map(\.parsed.event) == [.finished])
        #expect(Monitor.rows(database: dir.path + "/missing.db", agent: .goose, since: 0).isEmpty)
    }

    @Test func neverSkipsPermissions() {
        for agent in Agent.allCases {
            for access in agent.accesses {
                for reply in [nil, "id-1"] {
                    let arguments = agent.arguments(prompt: "do it; rm -rf ~", reply: reply, access: access)
                    #expect(arguments.contains("do it; rm -rf ~"), "\(agent.rawValue) passes the text whole")
                    #expect(reply == nil || arguments.contains { $0.contains("id-1") })
                    let joined = arguments.joined(separator: " ").lowercased()
                    for flag in ["yolo", "bypass", "dangerous", "always-approve", "allow-all", "trust-all", "--force"] { #expect(!joined.contains(flag)) }
                }
            }
        }
        #expect(Agent.claude.arguments(prompt: "hi", reply: "x", access: .edit) == ["--bg", "--resume", "x", "--", "hi"])
        #expect(Agent.codex.arguments(prompt: "hi", reply: nil, access: .read) == ["exec", "-c", "sandbox_mode=\"read-only\"", "hi"])
        #expect(AgentRunner.reason(["Reading…", "Workspace not trusted. Run `claude` once.", "bye"]) == "Workspace not trusted. Run `claude` once.")
    }

    @Test @MainActor func runsTheToolAndReportsFailure() async throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let tool = home.appendingPathComponent("copilot")
        try Data("#!/bin/sh\npwd > ran\nprintf '%s\\n' \"$@\" >> ran\ncase \"$*\" in *fail*) echo 'Error: not logged in' >&2; exit 1;; esac\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let runner = AgentRunner(home: home, searchPath: [home.path])
        var session = Monitor.Session(id: "/log/events.jsonl", agent: .copilot, project: "x", status: "", updated: Date())
        #expect(!runner.canReply(to: session))   // still working
        (session.finished, session.folder, session.sessionID) = (Date(), home.path, "abc")
        #expect(runner.canReply(to: session))

        runner.replies[session.id] = "go $HOME `on`"
        runner.reply(to: session)
        #expect(runner.run(for: session)?.failed == false && !runner.canReply(to: session))
        for _ in 0..<50 where !runner.runs.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(runner.runs.isEmpty)
        let ran = try String(contentsOf: home.appendingPathComponent("ran"), encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(ran.first?.hasSuffix(home.lastPathComponent) == true)
        #expect(Array(ran.dropFirst()) == ["--allow-tool=write", "--resume=abc", "-p", "go $HOME `on`"])

        runner.replies[session.id] = "please fail"
        runner.reply(to: session)
        for _ in 0..<50 where runner.run(for: session)?.failed != true { try await Task.sleep(for: .milliseconds(100)) }
        #expect(runner.run(for: session)?.status == "Error: not logged in")
        #expect(runner.replies[session.id] == "please fail")   // given back
        #expect(runner.canReply(to: session))
    }

    @Test @MainActor func releasesABackgroundSessionBeforeReplying() async throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let tool = home.appendingPathComponent("claude")
        try Data("#!/bin/sh\necho \"$*\" >> \"${0%/*}/ran\"\n[ $1 = stop ] || echo 'note: session is open, so this started a copy as 1.'\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let runner = AgentRunner(home: home, searchPath: [home.path])
        var session = Monitor.Session(id: "/log/12345678-aa.jsonl", agent: .claude, project: "x", status: "", updated: Date(), finished: Date(), folder: home.path)
        (session.sessionID, session.inBackground) = ("12345678-aa", true)
        runner.replies[session.id] = "go on"
        runner.reply(to: session)
        for _ in 0..<50 where runner.notes.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(try String(contentsOf: home.appendingPathComponent("ran"), encoding: .utf8) == "stop 12345678\n--bg --resume 12345678-aa -- go on\n")
        #expect(runner.notes["run-" + session.id] != nil && runner.runs.isEmpty)
    }

    @Test func saysWhyClaudeStopped() {
        let line = #"{"type":"assistant","isApiErrorMessage":true,"error":"authentication_failed","sessionKind":"bg","message":{"stop_reason":"stop_sequence","content":[{"type":"text","text":"x"}]}}"#
        let parsed = Monitor.parse(Data(line.utf8), agent: .claude)
        #expect(parsed?.event == .failed && parsed?.reason == "Not logged in. Run /login in Claude Code" && parsed?.inBackground == true)
    }

    @Test func petActsUseCellsTheSheetHas() {
        let filled = [6, 8, 8, 4, 5, 8, 6, 6, 6, 8, 8]
        for looksRound in [true, false] {
            let acts = MascotState.allCases.map { PetActs(looksRound: looksRound).poses($0) }
            #expect(Set(acts).count == acts.count)
            for act in acts {
                #expect(!act.isEmpty)
                #expect(act.allSatisfy { $0.row < (looksRound ? 11 : 9) && $0.col < filled[$0.row] && $0.time > 0 })
            }
        }
        for prop in PetProp.allCases { #expect(Set(prop.rows.map(\.count)).count == 1 && prop.rows.joined().allSatisfy { $0 == "." || PetProp.colors[$0] != nil }) }
    }

    @Test func decodesClawdSprites() throws {
        let source = ##"x={Waving:{cat:"Core",w:2,h:2,fps:12,palette:["#d97757","#000000"],base:"0.1.",deltas:["10,0.",""],a0:[0,0,2,2]},Spark:{cat:"Core",w:2,h:1,fps:10,palette:["#ffffff"],base:"0.",deltas:"10(0.".split("("),a0:[0,0,2,1]}}"##
        let sprites = ClawdEmotes.parse(source)
        #expect(sprites["Waving"]?.frames == [[0, 255, 1, 255], [255, 0, 1, 255], [255, 0, 1, 255]])
        #expect(sprites["Spark"]?.frames == [[0, 255], [0, 0], [255, 0]])
        #expect(sprites["Waving"]?.palette.first == 0xFF57_77D9)
        #expect(sprites["Waving"]?.image([0, 255, 1, 255], width: 4, height: 3)?.width == 4)
        #expect(MascotState(status: "Editing A.swift") == .editing && MascotState(status: "Using x") == .working)
    }

    /// With the Claude app here, every state has its official animation (skipped otherwise).
    @Test func findsClawdInTheInstalledApp() {
        guard FileManager.default.fileExists(atPath: "/Applications/Claude.app") else { return }
        let clips = ClawdEmotes.load()
        #expect(MascotState.allCases.allSatisfy { clips[$0]?.frames.isEmpty == false })
    }
}

@Suite struct DatabaseAgentLiveTests {
    @Test @MainActor func followsADatabase() async throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let dir = home.appendingPathComponent(".hermes")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func sql(_ text: String) throws {
            let p = Process()
            (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/sqlite3"), [dir.appendingPathComponent("state.db").path, text])
            p.standardOutput = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
        }
        try sql("PRAGMA journal_mode=WAL; CREATE TABLE sessions(id TEXT, model TEXT, cwd TEXT); CREATE TABLE messages(id INTEGER PRIMARY KEY, session_id TEXT, role TEXT, tool_calls TEXT, timestamp REAL, finish_reason TEXT); INSERT INTO sessions VALUES('h','m','/a/repo');")
        let monitor = AgentActivityMonitor(home: home)
        var finished = 0
        monitor.onFinished = { _ in finished += 1 }
        monitor.start()
        defer { monitor.stop() }
        try await Task.sleep(for: .milliseconds(600))
        let now = Date().timeIntervalSince1970
        try sql("INSERT INTO messages(session_id,role,tool_calls,timestamp) VALUES('h','assistant','[{\"function\":{\"name\":\"terminal\",\"arguments\":\"{}\"}}]',\(now));")
        for _ in 0..<40 where monitor.live == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(monitor.live?.agent == .hermes && monitor.live?.status == "Running a command" && monitor.live?.sessionID == "h" && monitor.live?.project == "repo")
        try sql("INSERT INTO messages(session_id,role,timestamp,finish_reason) VALUES('h','assistant',\(now + 1),'stop');")
        for _ in 0..<40 where finished == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(finished == 1 && monitor.live == nil && monitor.recent.first?.stepCount == 1)
    }
}
