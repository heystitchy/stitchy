// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Activity page: what's running as a row of tiles, then what happened, newest first,
/// then short suggestions for features that are off.
struct ActivityView: View {
    @Environment(DownloadsMonitor.self) private var downloads
    @Environment(ActivityFeed.self) private var feed
    @Environment(AppSettings.self) private var settings
    @Environment(AIUsageMonitor.self) private var ai
    @Environment(AgentActivityMonitor.self) private var agents
    @Environment(TimerStore.self) private var timers
    @Environment(IslandModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasLive { live }
            HStack {
                Text("Recent").font(.system(size: 13, weight: .bold))
                if !feed.items.isEmpty {
                    Text("\(feed.items.count)").font(DS.numerals(11)).foregroundStyle(Color.tertiaryText).contentTransition(.numericText())
                }
                Spacer()
                if downloads.downloads.contains(where: { !$0.isActive }) {
                    Chip(title: "Clear Downloads") { withAnimation(.snappy) { downloads.clearFinished() } }
                }
                if !feed.items.isEmpty { Chip(title: "Clear") { withAnimation(.snappy) { feed.clear() } } }
            }
            .frame(height: 24)
            IslandScroll(axis: .vertical) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(feed.items.enumerated()), id: \.element.id) { i, event in
                        NotificationRow(event: event).cascade(i + 1).scrollEdge(.vertical)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                    removal: .offset(x: 60).combined(with: .opacity)))
                    }
                    if feed.items.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("All caught up").font(DS.title)
                                Text("Timers, downloads, devices, builds and power changes land here.")
                                    .font(DS.caption).foregroundStyle(Color.secondaryText)
                            }
                        }
                        .padding(.vertical, 10).padding(.horizontal, 6)
                    }
                    suggestions
                }
            }
        }
        .onAppear { feed.markRead() }
        .task(id: settings.aiUsageEnabled) {
            while settings.aiUsageEnabled, !Task.isCancelled {
                ai.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // MARK: Live

    private var shownDownloads: [DownloadsMonitor.Download] {
        settings.downloadsEnabled && !downloads.accessDenied ? downloads.downloads : []
    }
    private var agent: AgentActivityMonitor.Session? { settings.agentActivityEnabled ? agents.live : nil }
    private var usage: AIUsageMonitor.ClaudeSummary? { settings.aiUsageEnabled ? ai.claude : nil }
    private var running: [TimerService] { timers.countdowns.filter(\.isActive) }
    private var hasLive: Bool { !shownDownloads.isEmpty || agent != nil || usage != nil || !running.isEmpty }

    private var live: some View {
        IslandScroll(axis: .horizontal) {
            HStack(spacing: 8) {
                if let agent {
                    LiveTile(title: agent.status, detail: agent.project.isEmpty ? agent.agent.rawValue : agent.project) {
                        AgentMascot(agent: agent.agent, state: MascotState(status: agent.status)).frame(width: 28, height: 28)
                    } action: { model.select(.agents) }
                    .cascade(0)
                }
                ForEach(shownDownloads) { d in
                    LiveTile(title: d.name, detail: d.statusText) { DownloadRing(download: d) } action: {
                        if d.isActive { NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]) } else { downloads.reveal(d) }
                    }
                    .cascade(1)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
                ForEach(running, id: \.id) { timer in
                    TimelineView(.periodic(from: .timelineAnchor, by: timer.isRunning ? 1 : 3600)) { context in
                        LiveTile(title: timer.remaining(at: context.date).clockString, detail: timer.label) {
                            ZStack {
                                ProgressRing(fraction: timer.fraction(at: context.date), color: .clockOrange, lineWidth: 3)
                                Image(systemName: "timer").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.clockOrange)
                            }
                            .frame(width: 28, height: 28)
                        } action: { model.select(.timer) }
                    }
                    .cascade(2)
                }
                if let usage {
                    LiveTile(title: "\(Tokens.short(usage.blockTokens)) tokens",
                             detail: usage.blockEnd.map { "Resets \($0.formatted(date: .omitted, time: .shortened))" } ?? "This 5-hour block") {
                        AgentMascot(agent: .claude, state: usage.activeSessions > 0 ? .working : .idle).frame(width: 28, height: 28)
                    } action: { model.select(.agents) }
                    .cascade(3)
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.82), value: shownDownloads.map(\.id))
        }
        .frame(height: 52)
    }

    @ViewBuilder private var suggestions: some View {
        let showDownloads = !settings.downloadsEnabled || downloads.accessDenied
        if showDownloads || !settings.aiUsageEnabled {
            SectionLabel("Suggestions").padding(.top, 4)
            if !settings.downloadsEnabled {
                SuggestionRow(icon: .symbol("arrow.down.circle.fill", .gray), title: "Download progress",
                              detail: "macOS asks for access to Downloads.", action: "Turn On") { settings.downloadsEnabled = true }
            } else if downloads.accessDenied {
                SuggestionRow(icon: .symbol("arrow.down.circle.fill", .gray), title: "Downloads access is off",
                              detail: "Allow it in Privacy & Security › Files and Folders.", action: "Open Settings") {
                    SystemSettingsLink.open(SystemSettingsLink.filesAndFolders)
                }
            }
            if !settings.aiUsageEnabled {
                SuggestionRow(icon: .mascot(.claude, .idle), title: "AI usage",
                              detail: "Claude Code and Codex usage from local logs.", action: "Turn On") {
                    settings.aiUsageEnabled = true
                    ai.refresh()
                }
            }
        }
    }
}

/// One thing that's running: its icon or ring, what it is, how far along. Click to go there.
private struct LiveTile<Icon: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                icon
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1).truncationMode(.middle)
                        .contentTransition(.numericText())
                    Text(detail).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(width: 164, height: 50)
            .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.white.opacity(0.09)))
            .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A download's ring; it turns into a tick when the file lands.
private struct DownloadRing: View {
    let download: DownloadsMonitor.Download

    var body: some View {
        let tint: Color = download.isActive ? .accent : download.status == .stopped ? .gray : .green
        ZStack {
            if download.isActive, download.fraction == nil {
                LoadingRing(color: NSColor(tint), animating: true)
            } else {
                ProgressRing(fraction: download.isActive ? download.fraction ?? 0 : 1, color: tint, lineWidth: 3)
                    .animation(.smooth(duration: 0.5), value: download.fraction)
            }
            Image(systemName: download.isActive ? "arrow.down" : download.status == .stopped ? "xmark" : "checkmark")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 28, height: 28)
    }
}

private extension DownloadsMonitor.Download {
    /// Real numbers only: a percentage when the browser publishes progress, otherwise the size on disk so far.
    var statusText: String {
        switch status {
        case .completed: return "Done · click to show"
        case .stopped: return "Stopped"
        case .inProgress:
            if let f = fraction { return f.formatted(.percent.precision(.fractionLength(0))) }
            return bytes.map { "\($0.byteString) so far" } ?? "In progress"
        }
    }
}

/// One compact line offering to turn a feature on.
private struct SuggestionRow: View {
    let icon: CardIcon
    let title: String
    let detail: String
    let action: String
    let run: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            CardIconView(icon: icon, size: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(DS.body.weight(.semibold)).lineLimit(1)
                Text(detail).font(DS.caption).foregroundStyle(Color.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 4)
            Chip(title: action, action: run)
        }
        .padding(.vertical, 2)
    }
}

/// One notification: glyph, title and detail on one card. Pointing at it swaps the time for a dismiss button.
private struct NotificationRow: View {
    let event: ActivityEvent
    @Environment(ActivityFeed.self) private var feed
    @Environment(IslandModel.self) private var model
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            CardIconView(icon: .symbol(event.symbol, event.tint == .white ? .gray : event.tint), size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(DS.body.weight(.semibold)).lineLimit(1)
                if let detail = event.detail { Text(detail).font(DS.caption).foregroundStyle(Color.secondaryText).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if let value = event.trailing { Text(value).font(DS.numerals(12)).foregroundStyle(event.tint) }
            ZStack(alignment: .trailing) {
                Text(event.date.ago)
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.tertiaryText).opacity(hovering ? 0 : 1)
                Button { withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { feed.remove(event) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.8))
                        .frame(width: 20, height: 20).background(Circle().fill(.white.opacity(0.14))).contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .help("Dismiss").accessibilityLabel("Dismiss \(event.title)")
                .opacity(hovering ? 1 : 0).scaleEffect(hovering ? 1 : 0.6)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(hovering ? 0.11 : 0.06)))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { if let tab = event.tab { model.select(tab) } }
        .onHover { h in withAnimation(Interaction.spring) { hovering = h } }
    }
}

/// An SF Symbol on a tinted rounded square, or an app icon.
struct CardIconView: View {
    let icon: CardIcon
    var size: CGFloat = 26

    var body: some View {
        switch icon {
        case .symbol(let name, let tint):
            SymbolIcon(name: name, size: size * 0.55)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(tint.opacity(0.85), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        case .app(let image):
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size)
        case .mascot(let agent, let state):
            AgentMascot(agent: agent, state: state).frame(width: size, height: size)
        }
    }
}

/// Icon for a card: an SF Symbol on a tinted rounded square, or an app icon.
enum CardIcon {
    case symbol(String, Color)
    case app(NSImage)
    /// Animated agent mascots for AI usage.
    case mascot(AgentActivityMonitor.Agent, MascotState)
}
