// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// AI tab: one page with the session at work on top and what's left of each plan
/// below. Clicking a part opens it. A permission request takes the whole page
/// until it's answered.
struct AgentsView: View {
    enum Page: Hashable { case overview, steps, claude, codex, connection, compose }
    @State var page: Page = .overview
    @State private var chosen: String?
    @State private var connected = AgentBridge.isInstalled()
    @Environment(AgentBridge.self) private var bridge
    @Environment(AIUsageMonitor.self) private var ai
    @Environment(AgentActivityMonitor.self) private var agents
    @Environment(AgentRunner.self) private var runner

    /// Tasks on their way come first; a reply on its way shows in the session it answers.
    private var sessions: [AgentActivityMonitor.Session] {
        runner.runs.filter { !$0.id.contains("/") } + agents.sessions.values.sorted { $0.started < $1.started } + agents.recent.filter { agents.sessions[$0.id] == nil }
    }

    var body: some View {
        let session = sessions.first { $0.id == chosen } ?? (runner.runs.contains { !$0.id.contains("/") } ? nil : agents.live) ?? sessions.first
        ZStack {
            if let request = bridge.pending.first {
                ApprovalCard(request: request, queued: bridge.pending.count - 1)
                    .id(request.id)
                    .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity), removal: .opacity))
            } else {
                Group {
                    switch page {
                    case .overview: overview(session)
                    case .steps: if let session { detail(session.project.isEmpty ? session.agent.rawValue : session.project) { StepList(session: session) } } else { overview(nil) }
                    case .claude: detail("Claude", trailing: { connectButton }) { ClaudeDetail() }
                    case .codex: detail("Codex") { CodexDetail() }
                    case .connection: detail("Claude Code") { ConnectionPage(connected: $connected) }
                    case .compose: detail("New task") { Composer { go(.overview) } }
                    }
                }
                .transition(AnyTransition(.blurReplace).combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: bridge.pending)
        .onChange(of: agents.sessions) { settle() }
        .onChange(of: agents.recent) { settle() }
        .task {
            agents.refreshAgents()
            runner.refresh(recent: Array(agents.sessions.values) + agents.recent)
            if runner.composing { page = .compose }
            while !Task.isCancelled {
                settle()
                ai.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func go(_ to: Page) {
        runner.composing = to == .compose
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { page = to }
    }

    private func settle() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { runner.settle(with: Array(agents.sessions.values) + agents.recent) }
    }

    private func overview(_ session: AgentActivityMonitor.Session?) -> some View {
        VStack(spacing: 8) {
            Group {
                if let session {
                    SessionHero(session: session, sessions: sessions, connected: connected,
                                choose: { id in withAnimation(.snappy) { chosen = id } }, go: go)
                } else {
                    IdleHero(connected: connected, go: go)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 8) {
                LimitCard(agent: .claude) { go(.claude) }
                LimitCard(agent: .codex) { go(.codex) }
            }
            .frame(height: 82)
        }
    }

    private func detail(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 6) {
            HStack {
                BackButton(title: title) { go(page == .connection ? .claude : .overview) }
                Spacer(minLength: 0)
                trailing()
            }
            .frame(height: 28)
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var connectButton: some View {
        Button { go(.connection) } label: {
            Label(connected ? "Connected" : "Connect Claude Code", systemImage: connected ? "checkmark.circle.fill" : "link")
                .agentPill(filled: !connected)
        }
        .buttonStyle(PressableStyle())
    }
}

private extension View {
    func agentCard(padding: CGFloat = 12) -> some View {
        self.padding(padding).background(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous).fill(.white.opacity(0.07)))
    }

    func agentPill(filled: Bool = false) -> some View {
        font(.system(size: 11, weight: .semibold)).foregroundStyle(filled ? .black : .white).lineLimit(1).fixedSize()
            .padding(.horizontal, 11).frame(height: 24)
            .background(Capsule().fill(filled ? Color.accent : .white.opacity(0.12)))
            .contentShape(Capsule())
    }
}

// MARK: - Permission

/// One permission request, with the exact command or file in full before any button can be used.
private struct ApprovalCard: View {
    let request: AgentBridge.Request
    let queued: Int
    @Environment(AgentBridge.self) private var bridge
    /// Buttons wake up a moment after the card appears, so a click meant for something else can't approve.
    @State private var armed = SnapshotRenderer.isRendering

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    let left = max(0, AgentBridge.answerTimeout - context.date.timeIntervalSince(request.received))
                    AgentMascot(agent: request.agent, state: .waiting).frame(width: 28, height: 28)
                        .frame(width: 48, height: 48)
                        .overlay { Ring(fraction: left / AgentBridge.answerTimeout, width: 3.5, color: .accent).animation(.linear(duration: 1), value: left) }
                        .help("\(left.clockStringFloor) to answer. After that, Claude Code asks in the terminal instead.")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.question(request.tool)).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text("\([request.agent.rawValue, request.project].filter { !$0.isEmpty }.joined(separator: " in ")) · \(request.tool)")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 4)
                if queued > 0 { Text("\(queued) more").agentPill() }
            }
            VStack(alignment: .leading, spacing: 4) {
                IslandScroll(axis: .vertical) {
                    Text(request.summary.isEmpty ? request.tool : request.summary)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let detail = request.detail, !detail.isEmpty {
                    Text(detail).font(.system(size: 10.5)).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .agentCard()
            HStack(spacing: 8) {
                choice("Deny", filled: false) { bridge.answer(request, allow: false) }
                if request.suggestions != nil {
                    choice("Always Allow", filled: false) { bridge.answer(request, allow: true, always: true) }
                        .help("Allow this and add Claude Code's suggested rule so it isn't asked again")
                }
                choice("Allow", filled: true) { bridge.answer(request, allow: true) }
            }
            .disabled(!armed)
            .opacity(armed ? 1 : 0.5)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.snappy) { armed = true }
        }
    }

    static func question(_ tool: String) -> String {
        switch tool {
        case "Bash": "Run this command?"
        case "Edit", "MultiEdit", "NotebookEdit": "Edit this file?"
        case "Write": "Write this file?"
        case "Read": "Read this file?"
        case "WebFetch": "Open this page?"
        case "WebSearch": "Search the web?"
        default: "Allow \(tool)?"
        }
    }

    private func choice(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(filled ? .black : .white)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(Capsule().fill(filled ? Color.accent : .white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(title) \(request.tool): \(request.summary)")
    }
}

// MARK: - The session at work

/// Who's working, on what, and the trail of steps that led here.
private struct SessionHero: View {
    let session: AgentActivityMonitor.Session
    let sessions: [AgentActivityMonitor.Session]
    let connected: Bool
    let choose: (String) -> Void
    let go: (AgentsView.Page) -> Void
    /// The step under the pointer; its name takes the place of the current one.
    @State private var pointed: AgentActivityMonitor.Step?
    @Environment(AgentRunner.self) private var runner

    private var reply: AgentActivityMonitor.Session? { runner.run(for: session) }
    private var failed: Bool { session.failed || reply?.failed == true }
    private var working: Bool { session.finished == nil || reply?.failed == false }
    private var status: String {
        if let reply { return reply.status }
        if session.id.hasPrefix("run-") || session.finished == nil { return session.status }
        return session.failed ? session.status : runner.notes["run-" + session.id] ?? "Finished"
    }
    private var mascot: MascotState { failed ? .failed : working ? MascotState(status: status) : .done }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                AgentMascot(agent: session.agent, state: mascot)
                    .frame(width: 54, height: 54)
                    .id(session.id).transition(.scale(scale: 0.6).combined(with: .opacity))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        names
                        if !connected {
                            Button { go(.connection) } label: { Label("Connect", systemImage: "link").agentPill(filled: true) }
                                .buttonStyle(PressableStyle()).help("Approve requests and see your real limits here")
                        }
                        if !runner.installed.isEmpty {
                            Button { go(.compose) } label: { Label("New", systemImage: "plus").agentPill(filled: connected) }
                                .buttonStyle(PressableStyle()).help("Give an agent a new task")
                        }
                        Button { AgentLauncher.open(session) } label: { Label("Open", systemImage: "arrow.up.forward").agentPill() }
                            .buttonStyle(PressableStyle())
                            .help(session.inApp ? "Bring the \(session.agent.appName) app forward" : "Bring your terminal or editor forward")
                    }
                    .frame(height: 24)
                    Text(pointed.map { "\($0.text) · \($0.date.formatted(date: .omitted, time: .shortened))" } ?? status)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(pointed != nil ? .white : failed ? Color(red: 1, green: 0.42, blue: 0.4) : working ? .white.opacity(0.8) : .green)
                        .lineLimit(failed ? 2 : 1).truncationMode(.middle).help(status)
                        .contentTransition(.opacity).animation(.snappy(duration: 0.2), value: pointed?.id).animation(.snappy, value: status)
                    facts
                }
            }
            Spacer(minLength: 4)
            Group {
                if runner.canReply(to: session) { ReplyBar(session: session) { go(.steps) } }
                else if session.id.hasPrefix("run-"), session.failed { retry }
                else { trail }
            }
            .transition(.blurReplace)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: session.finished == nil)
        .agentCard()
        .contextMenu {
            if runner.process(for: session) != nil { Button("Stop \(session.agent.appName)") { runner.stop(session) } }
            if let folder = session.folder {
                Button("Show Project in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder)]) }
            }
        }
    }

    /// A task that couldn't start; its text is back in the new-task page.
    private var retry: some View {
        HStack(spacing: 8) {
            Button { runner.dismiss(session.id); go(.compose) } label: { Text("Edit Task").agentPill(filled: true) }
            Button { withAnimation(.snappy) { runner.dismiss(session.id) } } label: { Text("Dismiss").agentPill() }
        }
        .buttonStyle(PressableStyle())
        .frame(height: 28)
    }

    /// The project's name is the title; other sessions wait beside it, dimmed.
    private var names: some View {
        IslandScroll(axis: .horizontal) {
            HStack(spacing: 10) {
                ForEach([session] + sessions.filter { $0.id != session.id }) { s in
                    Button { choose(s.id) } label: {
                        HStack(spacing: 5) {
                            if s.id != session.id { Circle().fill(s.finished == nil ? Color.accent : .green).frame(width: 5, height: 5) }
                            Text(s.project.isEmpty ? s.agent.rawValue : s.project)
                        }
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white.opacity(s.id == session.id ? 1 : 0.35))
                        .frame(height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plainHit)
                    .accessibilityAddTraits(s.id == session.id ? .isSelected : [])
                }
            }
        }
        .frame(height: 24)
    }

    private var facts: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
            HStack(spacing: 8) {
                Text(max(0, (session.finished ?? context.date).timeIntervalSince(session.started)).clockStringFloor)
                if session.added + session.removed > 0 {
                    HStack(spacing: 4) {
                        Text("+\(session.added)").foregroundStyle(.green)
                        Text("−\(session.removed)").foregroundStyle(.red)
                    }
                }
                if let model = session.model { Text(StepList.modelName(model)) }
                if let context = session.contextTokens { Text("\(Tokens.short(context)) context") }
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(Color.secondaryText).lineLimit(1)
        }
    }

    /// The latest steps as a row of icons, newest first; pointing at one names it.
    private var trail: some View {
        HStack(spacing: 0) {
            ForEach(Array(session.steps.suffix(8).reversed().enumerated()), id: \.element.id) { i, step in
                let now = i == 0 && working && session.status != "Thinking"
                HStack(spacing: 0) {
                    if i > 0 { Capsule().fill(.white.opacity(0.12)).frame(width: 8, height: 2) }
                    Image(systemName: StepList.symbol(step.text)).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(now ? .black : .white.opacity(pointed?.id == step.id ? 1 : max(0.75 - Double(i) * 0.06, 0.4)))
                        .symbolEffect(.pulse, isActive: now && !SnapshotRenderer.isRendering)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(now ? Color.accent : .white.opacity(pointed?.id == step.id ? 0.22 : 0.1)))
                        .onHover { inside in if inside { pointed = step } else if pointed?.id == step.id { pointed = nil } }
                }
                .transition(.scale(scale: 0.4).combined(with: .opacity))
                .accessibilityElement().accessibilityLabel(step.text)
            }
            Spacer(minLength: 6)
            if session.stepCount > 0 {
                Button { go(.steps) } label: {
                    HStack(spacing: 4) {
                        Text("\(session.stepCount) step\(session.stepCount == 1 ? "" : "s")").contentTransition(.numericText())
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .heavy))
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(Color.secondaryText)
                    .frame(height: 28).contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
        .frame(height: 28)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: session.steps.last?.id)
    }
}

/// Writes back to an agent that has finished.
private struct ReplyBar: View {
    let session: AgentActivityMonitor.Session
    let steps: () -> Void
    @Environment(AgentRunner.self) private var runner
    @FocusState private var focused: Bool

    var body: some View {
        let text = Binding(get: { runner.replies[session.id] ?? "" }, set: { runner.replies[session.id] = $0 })
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                TextField("Reply to \(session.agent.appName)", text: text)
                    .textFieldStyle(.plain).font(.system(size: 12.5, weight: .medium))
                    .focused($focused).onSubmit(send)
                SendButton(enabled: !text.wrappedValue.isEmpty, size: 22, label: "Send reply", action: send)
            }
            .padding(.leading, 12).padding(.trailing, 3).frame(height: 28)
            .background(Capsule().fill(.white.opacity(focused ? 0.14 : 0.09)))
            .contentShape(Capsule()).onTapGesture { focused = true }
            if session.stepCount > 0 {
                Button(action: steps) {
                    Image(systemName: "list.bullet").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                        .frame(width: 28, height: 28).background(Circle().fill(.white.opacity(0.1))).contentShape(Circle())
                }
                .buttonStyle(PressableStyle()).help("Show its \(session.stepCount) steps").accessibilityLabel("Show steps")
            }
        }
    }

    private func send() { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { runner.reply(to: session) } }
}

private struct SendButton: View {
    let enabled: Bool
    let size: CGFloat
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(enabled ? .black : .white.opacity(0.4))
                .frame(width: size, height: size).background(Circle().fill(enabled ? Color.accent : .white.opacity(0.1))).contentShape(Circle())
        }
        .buttonStyle(PressableStyle()).disabled(!enabled).accessibilityLabel(label)
        .animation(.snappy(duration: 0.2), value: enabled)
    }
}

/// A new task: what to do, who does it, and where.
private struct Composer: View {
    let done: () -> Void
    @Environment(AgentRunner.self) private var runner
    @Environment(IslandModel.self) private var island
    @FocusState private var focused: Bool

    private var ready: Bool { runner.draft.folder != nil && !runner.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        @Bindable var runner = runner
        let agent = runner.draft.agent
        if runner.installed.isEmpty {
            Text("Install a coding agent's command-line tool, like Claude Code or Codex, and start tasks from here.")
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.secondaryText).multilineTextAlignment(.center)
                .frame(maxWidth: 300, maxHeight: .infinity).frame(maxWidth: .infinity).agentCard()
        } else {
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    AgentMascot(agent: agent, state: runner.draft.text.isEmpty ? .idle : .waiting).frame(width: 46, height: 46)
                        .id(agent).transition(.scale(scale: 0.6).combined(with: .opacity))
                    TextField("What should \(agent.appName) do?", text: $runner.draft.text, axis: .vertical)
                        .textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).lineLimit(4)
                        .focused($focused).onSubmit(start)
                        .frame(maxHeight: .infinity, alignment: .topLeading).padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .agentCard()
                .contentShape(Rectangle()).onTapGesture { focused = true }
                IslandScroll(axis: .horizontal) {
                    HStack(spacing: 6) {
                        ForEach(runner.installed, id: \.self) { choice in
                            Button { withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) { runner.draft.agent = choice } } label: {
                                HStack(spacing: 6) {
                                    AgentMascot(agent: choice, state: .sleeping).frame(width: 20, height: 20)
                                    Text(choice.rawValue).font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(.white.opacity(choice == agent ? 1 : 0.6))
                                .padding(.leading, 7).padding(.trailing, 11).frame(height: 30)
                                .background(Capsule().fill(.white.opacity(choice == agent ? 0.18 : 0.06)))
                                .contentShape(Capsule())
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityAddTraits(choice == agent ? .isSelected : [])
                        }
                    }
                }
                .frame(height: 30)
                HStack(spacing: 8) {
                    menu { Label(runner.draft.folder.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Choose a folder", systemImage: "folder.fill").agentPill() } items: {
                        ForEach(runner.folders, id: \.self) { folder in
                            Button(URL(fileURLWithPath: folder).lastPathComponent) { runner.draft.folder = folder }
                        }
                        Divider()
                        Button("Choose Folder…") {
                            island.collapse()
                            runner.chooseFolder { runner.composing = true; island.expand(.menu, tab: .agents) }
                        }
                    }
                    .help(runner.draft.folder ?? "The project it works in")
                    let access = agent.access(readOnly: runner.draft.readOnly)
                    Button { runner.draft.readOnly.toggle() } label: {
                        Label(access.rawValue, systemImage: access == .edit ? "pencil" : access == .read ? "eye.fill" : "gearshape.fill")
                            .contentTransition(.opacity).agentPill()
                    }
                    .buttonStyle(PressableStyle()).disabled(agent.accesses.count < 2)
                    .help(Self.help(access, agent))
                    Spacer(minLength: 0)
                    SendButton(enabled: ready, size: 28, label: "Start task", action: start)
                }
                .frame(height: 28)
            }
            .onAppear { focused = true }
        }
    }

    private func start() {
        guard ready else { return }
        runner.startDraft()
        done()
    }

    static func help(_ access: AgentRunner.Access, _ agent: AgentActivityMonitor.Agent) -> String {
        switch access {
        case .edit: "\(agent.appName) may change files in this folder. Anything riskier it has to ask for, or skip."
        case .read: "\(agent.appName) reads and answers, and changes nothing."
        case .own: "\(agent.appName) follows the permissions in its own settings."
        }
    }

    @ViewBuilder private func menu(@ViewBuilder label: () -> some View, @ViewBuilder items: () -> some View) -> some View {
        if SnapshotRenderer.isRendering { label() } else {
            Menu(content: items, label: label).menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }
}

private struct IdleHero: View {
    let connected: Bool
    let go: (AgentsView.Page) -> Void
    @Environment(AgentRunner.self) private var runner

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                AgentMascot(agent: .claude, state: .idle).frame(width: 58, height: 58)
                AgentMascot(agent: .codex, state: .idle).frame(width: 58, height: 58)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Nobody's working").font(.system(size: 17, weight: .bold))
                Text("Start a task here, or work in your terminal and every step shows up.")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.secondaryText).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if !runner.installed.isEmpty {
                        Button { go(.compose) } label: { Label("New Task", systemImage: "plus").agentPill(filled: true) }
                    }
                    if !connected {
                        Button { go(.connection) } label: { Label("Connect", systemImage: "link").agentPill(filled: runner.installed.isEmpty) }
                            .help("Approve Claude Code's requests and see your real limits here")
                    }
                }
                .buttonStyle(PressableStyle()).padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .agentCard()
    }
}

/// Every step, newest first, joined by a line like a route on a map.
private struct StepList: View {
    let session: AgentActivityMonitor.Session

    var body: some View {
        IslandScroll(axis: .vertical) {
            VStack(alignment: .leading, spacing: 0) {
                if session.finished == nil, session.status == "Thinking" {
                    row("Thinking", symbol: "ellipsis", date: nil, count: 1, current: true, last: session.steps.isEmpty)
                }
                ForEach(Array(session.steps.reversed().enumerated()), id: \.element.id) { i, step in
                    row(step.text, symbol: Self.symbol(step.text), date: step.date, count: step.count,
                        current: i == 0 && session.finished == nil && session.status != "Thinking", last: i == session.steps.count - 1)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: session.steps.last?.id)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .agentCard()
    }

    private func row(_ text: String, symbol: String, date: Date?, count: Int, current: Bool, last: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                .foregroundStyle(current ? .black : .white.opacity(0.6))
                .frame(width: 20, height: 20)
                .background(Circle().fill(current ? Color.accent : Color(white: 0.2)))
                .background(alignment: .top) {
                    if !last { Rectangle().fill(.white.opacity(0.14)).frame(width: 1.5, height: 26).offset(y: 10) }
                }
            Text(text).font(.system(size: 11.5, weight: current ? .semibold : .medium))
                .foregroundStyle(.white.opacity(current ? 1 : 0.65)).lineLimit(1).truncationMode(.middle)
            if count > 1 { Text("×\(count)").font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(Color.tertiaryText) }
            Spacer(minLength: 4)
            if let date {
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 9.5).monospacedDigit()).foregroundStyle(Color.tertiaryText)
            }
        }
        .frame(height: 26)
        .accessibilityElement(children: .combine)
    }

    static func symbol(_ step: String) -> String {
        for (prefix, symbol) in [("Editing", "pencil"), ("Reading", "doc.text"), ("Running a command", "terminal"), ("Searching", "magnifyingglass"),
                                 ("Browsing", "globe"), ("Running a subagent", "person.2.fill"), ("Planning", "checklist")]
        where step.hasPrefix(prefix) { return symbol }
        return "wrench.and.screwdriver.fill"
    }

    /// "claude-opus-5-6" → "Opus 5.6"
    static func modelName(_ id: String) -> String {
        let parts = id.replacingOccurrences(of: "claude-", with: "").split(separator: "-").filter { $0.count < 8 || Int($0) == nil }
        let words = parts.filter { Int($0) == nil }.map { $0.capitalized }
        return (words + [parts.filter { Int($0) != nil }.joined(separator: ".")]).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Brings forward the app a session is running in.
@MainActor
enum AgentLauncher {
    private static let terminals = ["com.mitchellh.ghostty", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
                                    "com.apple.Terminal", "com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode", "dev.zed.Zed"]

    static func open(_ session: AgentActivityMonitor.Session) {
        if session.inApp, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return
        }
        // shortcut: the most likely terminal that's running, not the exact window; needs the hook's tty to do better.
        let running = NSWorkspace.shared.runningApplications
        if let app = terminals.lazy.compactMap({ id in running.first { $0.bundleIdentifier == id } }).first {
            app.activate()
        } else if let folder = session.folder {
            NSWorkspace.shared.open(URL(fileURLWithPath: folder))
        }
    }
}

// MARK: - Limits

enum Tokens {
    static func short(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000) : n >= 1_000 ? "\(n / 1_000)K" : "\(n)"
    }

    /// "2h 15m", "3d 4h", "12m".
    static func countdown(_ seconds: TimeInterval) -> String {
        let m = max(Int(seconds / 60), 0)
        return m >= 1440 ? "\(m / 1440)d \(m % 1440 / 60)h" : m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}

/// One arc of a gauge, drawn from the top. It fills when it first appears.
private struct Ring: View {
    let fraction: Double
    let width: CGFloat
    let color: Color
    @State private var drawn = SnapshotRenderer.isRendering
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: width)
            Circle().trim(from: 0, to: drawn ? min(max(fraction, 0), 1) : 0)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .padding(width / 2)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.85).delay(0.08)) { drawn = true } }
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: fraction)
    }
}

/// The agent inside what's left of its plan: the short window outside, the week inside.
private struct LimitRings: View {
    let agent: AgentActivityMonitor.Agent
    let outer: (fraction: Double, warning: Bool)?
    let inner: (fraction: Double, warning: Bool)?
    let size: CGFloat

    static let week = Color(white: 0.55)

    var body: some View {
        let width = size * 0.085
        ZStack {
            Ring(fraction: outer?.fraction ?? 0, width: width, color: outer == nil ? .white.opacity(0.5) : outer!.warning ? .red : .accent)
            if let inner { Ring(fraction: inner.fraction, width: width, color: inner.warning ? .red : Self.week).padding(width * 1.45) }
            AgentMascot(agent: agent, state: .idle).frame(width: size * 0.42, height: size * 0.42)
                .opacity(outer == nil ? 0.5 : 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// What both the cards and the details need to know about an agent's plan.
@MainActor private struct Plan {
    var short: AIUsageMonitor.Limit?
    var week: AIUsageMonitor.Limit?
    /// Claude without a connection: this window's tokens against the busiest one.
    var estimate: AIUsageMonitor.ClaudeSummary?

    init(_ agent: AgentActivityMonitor.Agent, _ ai: AIUsageMonitor) {
        switch agent {
        case .claude:
            (short, week) = (ai.claude?.fiveHour, ai.claude?.weekly)
            if short == nil, week == nil { estimate = ai.claude }
        case .codex: (short, week) = (ai.codex?.primary, ai.codex?.secondary)
        default: break
        }
    }

    static func ring(_ limit: AIUsageMonitor.Limit?, at now: Date) -> (fraction: Double, warning: Bool)? {
        limit.map { (Double($0.left) / 100, $0.left <= 10 || $0.runsOut(at: now) != nil) }
    }

    func outer(at now: Date) -> (fraction: Double, warning: Bool)? {
        if let e = estimate { return e.peakBlockTokens > 0 ? (Double(e.blockTokens) / Double(e.peakBlockTokens), false) : nil }
        return Self.ring(short, at: now)
    }

    static func name(_ limit: AIUsageMonitor.Limit?, _ fallback: String) -> String {
        guard let m = limit?.windowMinutes else { return fallback }
        return m == 10080 ? "Week" : m >= 1440 ? "\(m / 1440) days" : "\(m / 60) hours"
    }
}

private struct LimitCard: View {
    let agent: AgentActivityMonitor.Agent
    let action: () -> Void
    @Environment(AIUsageMonitor.self) private var ai
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 60)) { context in
            let plan = Plan(agent, ai), now = context.date
            Button(action: action) {
                HStack(spacing: 12) {
                    LimitRings(agent: agent, outer: plan.outer(at: now), inner: Plan.ring(plan.week, at: now), size: 60)
                    VStack(alignment: .leading, spacing: 1) { text(plan, now) }
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(Color.secondaryText).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .padding(.horizontal, 11)
                .background(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous).fill(.white.opacity(hovering ? 0.12 : 0.07)))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color.secondaryText)
                        .padding(12).opacity(hovering ? 1 : 0)
                }
                .contentShape(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous))
            }
            .buttonStyle(.plainHit)
            .onHover { inside in withAnimation(.snappy(duration: 0.2)) { hovering = inside } }
            .accessibilityHint("Shows \(agent.appName)'s limits")
        }
    }

    @ViewBuilder private func text(_ plan: Plan, _ now: Date) -> some View {
        if let limit = plan.short ?? plan.week {
            big("\(limit.left)%", "left")
            Text("\(Plan.name(limit, "5 hours"))\(limit.resetsAt.map { " · \(Tokens.countdown($0.timeIntervalSince(now)))" } ?? "")")
            if plan.short != nil, let week = plan.week {
                Text("\(Plan.name(week, "Week")) · \(week.left)% left").foregroundStyle(Plan.ring(week, at: now)!.warning ? .red : LimitRings.week)
            }
        } else if let e = plan.estimate {
            big(Tokens.short(e.blockTokens), "tokens")
            Text(e.blockEnd.map { "5 hours · \(Tokens.countdown($0.timeIntervalSince(now)))" } ?? "Idle for 5 hours")
            Text("\(Tokens.short(e.todayTokens)) today")
        } else {
            Text(agent.appName).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            Text(ai.lastRefresh == nil ? "Reading logs…" : "Not used yet")
        }
    }

    private func big(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(DS.numerals(22, weight: .bold)).foregroundStyle(.white).contentTransition(.numericText())
            Text(unit).font(.system(size: 11.5, weight: .semibold))
        }
    }
}

private struct ClaudeDetail: View {
    @Environment(AIUsageMonitor.self) private var ai

    var body: some View {
        let plan = Plan(.claude, ai)
        VStack(spacing: 8) {
            HStack(spacing: 18) {
                LimitRings(agent: .claude, outer: plan.outer(at: Date()), inner: Plan.ring(plan.week, at: Date()), size: 96)
                VStack(spacing: 10) {
                    if let c = plan.estimate {
                        Gauge(title: "5 hours, estimate", value: Tokens.short(c.blockTokens), unit: "tokens",
                              fraction: c.peakBlockTokens > 0 ? Double(c.blockTokens) / Double(c.peakBlockTokens) : nil, marker: nil,
                              caption: Self.estimate(c))
                        HStack {
                            Text("\(Tokens.short(c.todayTokens)) tokens today")
                            Spacer()
                            Text("\(c.todayMessages) replies").foregroundStyle(Color.secondaryText)
                        }
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    } else if ai.claude != nil {
                        LimitGauge(title: "5 hours", limit: plan.short)
                        LimitGauge(title: "Week", limit: plan.week, color: LimitRings.week)
                    } else {
                        PlanNote(text: ai.lastRefresh == nil ? "Reading logs…" : "No Claude Code sessions found.")
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous).fill(.white.opacity(0.07)))
            if let week = ai.claude?.week, !week.isEmpty { WeekChart(days: week) }
        }
    }

    private static func estimate(_ c: AIUsageMonitor.ClaudeSummary) -> String {
        guard let end = c.blockEnd else { return "No use in this window" }
        let reset = "resets in \(Tokens.countdown(end.timeIntervalSinceNow))"
        guard c.peakBlockTokens > 0 else { return reset }
        return "\(Int(Double(c.blockTokens) / Double(c.peakBlockTokens) * 100))% of your busiest · \(reset)"
    }
}

private struct CodexDetail: View {
    @Environment(AIUsageMonitor.self) private var ai

    var body: some View {
        let plan = Plan(.codex, ai)
        HStack(spacing: 22) {
            LimitRings(agent: .codex, outer: plan.outer(at: Date()), inner: Plan.ring(plan.week, at: Date()), size: 124)
            VStack(spacing: 18) {
                if plan.short != nil || plan.week != nil {
                    LimitGauge(title: Plan.name(plan.short, "5 hours"), limit: plan.short)
                    if plan.week != nil { LimitGauge(title: Plan.name(plan.week, "Week"), limit: plan.week, color: LimitRings.week) }
                } else {
                    PlanNote(text: ai.lastRefresh == nil ? "Reading logs…" : ai.codexFound ? "No limits in your recent Codex sessions." : "Use Codex and its limits show here.")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .agentCard(padding: 16)
    }
}

private struct PlanNote: View {
    let text: String
    var body: some View {
        Text(text).font(DS.body).foregroundStyle(Color.secondaryText).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LimitGauge: View {
    let title: String
    let limit: AIUsageMonitor.Limit?
    var color = Color.accent

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 60)) { context in
            if let limit {
                Gauge(title: title, value: "\(limit.left)%", unit: "left", fraction: 1 - limit.usedPercent / 100,
                      marker: limit.elapsed(at: context.date).map { 1 - $0 }, caption: caption(limit, now: context.date), color: color,
                      warning: limit.left <= 10 || limit.runsOut(at: context.date) != nil)
            } else {
                Gauge(title: title, value: "–", unit: "", fraction: nil, marker: nil, caption: "Updates with your next message")
            }
        }
    }

    private func caption(_ limit: AIUsageMonitor.Limit, now: Date) -> String {
        if let out = limit.runsOut(at: now) { return "At this pace, out in \(Tokens.countdown(out.timeIntervalSince(now)))" }
        return limit.resetsAt.map { "Resets in \(Tokens.countdown($0.timeIntervalSince(now)))" } ?? "Reset time unknown"
    }
}

/// A big number over a bar. For a limit the bar is what's left and the tick is the time left:
/// a bar shorter than the tick means it's being used faster than the window allows.
private struct Gauge: View {
    let title: String
    let value: String
    let unit: String
    let fraction: Double?
    let marker: Double?
    let caption: String
    var color = Color.accent
    var warning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(DS.numerals(18, weight: .bold)).contentTransition(.numericText())
                Text(unit).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.secondaryText)
                Spacer(minLength: 2)
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.secondaryText)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12)).frame(height: 6)
                    if let fraction {
                        Capsule().fill(warning ? .red : color).frame(width: max(geo.size.width * min(fraction, 1), 6), height: 6)
                    }
                    if let marker {
                        Capsule().fill(.white).frame(width: 2.5, height: 10).offset(x: (geo.size.width - 2) * marker)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 6)
            Text(caption).font(.system(size: 9.5, weight: .medium)).foregroundStyle(warning ? Color.red : Color.secondaryText)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .help(marker == nil ? caption : "The bar is what's left; the white tick is the time left")
    }
}

/// Claude Code tokens for the last seven days.
private struct WeekChart: View {
    let days: [Int]

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Tokens.short(days.reduce(0, +))).font(DS.numerals(15, weight: .bold))
                Text("Claude tokens, 7 days").font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.secondaryText)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, n in
                    let day = Calendar.current.date(byAdding: .day, value: i - days.count + 1, to: Date())!
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(i == days.count - 1 ? Color.accent : .white.opacity(0.3))
                            .frame(width: 16, height: max(CGFloat(n) / CGFloat(max(days.max() ?? 1, 1)) * 22, 3))
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.system(size: 8, weight: .bold)).foregroundStyle(Color.tertiaryText)
                    }
                    .help("\(day.formatted(.dateTime.weekday(.wide))): \(Tokens.short(n)) tokens")
                    .accessibilityElement()
                    .accessibilityLabel(day.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue("\(Tokens.short(n)) tokens")
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity).frame(height: 46)
        .background(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous).fill(.white.opacity(0.07)))
    }
}

// MARK: - Connecting

/// Says exactly what connecting changes before the user agrees to it.
private struct ConnectionPage: View {
    @Binding var connected: Bool
    @Environment(AgentBridge.self) private var bridge
    @State private var limits = AgentBridge.reportsLimits()
    @State private var otherStatusLine = AgentBridge.hasOtherStatusLine()
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            fact("hand.raised.fill", "Approve from the island", "Permission prompts open here, with Allow and Deny.", on: connected)
            fact("gauge.with.needle.fill", "Real plan limits",
                 otherStatusLine ? "You have your own status line. Stitchy won't replace it, so limits stay estimates."
                                 : "Read from Claude Code's status line in the terminal. Stitchy becomes that line.", on: limits)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Text(error ?? "Edits ~/.claude/settings.json and keeps a backup beside it. New sessions pick it up.")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(error == nil ? Color.tertiaryText : .red)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if connected { button("Disconnect", filled: false) { try AgentBridge.uninstall() } }
                if !connected || (!limits && !otherStatusLine) {
                    button(connected ? "Add Limits" : "Connect", filled: true) {
                        try AgentBridge.install(executable: Bundle.main.executablePath ?? "")
                        bridge.start()
                    }
                }
            }
        }
        .agentCard(padding: 14)
    }

    private func fact(_ symbol: String, _ title: String, _ text: String, on: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                .frame(width: 32, height: 32).background(Circle().fill(Color.accent))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(DS.title)
                Text(text).font(DS.caption).foregroundStyle(Color.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(.green).accessibilityLabel("On") }
        }
    }

    private func button(_ title: String, filled: Bool, action: @escaping () throws -> Void) -> some View {
        Button {
            do { try action(); error = nil } catch { self.error = "Couldn't update ~/.claude/settings.json. Nothing was changed." }
            withAnimation(.snappy) {
                connected = AgentBridge.isInstalled()
                limits = AgentBridge.reportsLimits()
            }
        } label: {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(filled ? .black : .white).fixedSize()
                .padding(.horizontal, 14).frame(height: 28)
                .background(Capsule().fill(filled ? Color.accent : .white.opacity(0.1)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}
