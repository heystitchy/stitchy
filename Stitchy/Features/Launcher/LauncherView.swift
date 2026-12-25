// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Searchable command interface: launcher items, Stitchy actions, apps.
/// Before you type, your apps and actions are a grid of icons; typing turns it into two-line
/// results under the search bar. One highlight glides between them, with key hints at the bottom.
struct LauncherView: View {
    @Environment(Launcher.self) private var launcher
    @Environment(IslandModel.self) private var model
    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool
    @Namespace private var highlight
    private static let columns = 6

    private var browsing: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let results = Array(launcher.search(query).prefix(30))
        let selected = results.indices.contains(selection) ? results[selection] : nil
        VStack(spacing: 8) {
            searchBar(selected)
                .onKeyPress(.downArrow) { move(browsing ? Self.columns : 1, in: results); return .handled }
                .onKeyPress(.upArrow) { move(browsing ? -Self.columns : -1, in: results); return .handled }
                // Sideways moves through the grid only while there's no text for the caret to move in.
                .onKeyPress(.rightArrow) { guard browsing else { return .ignored }; move(1, in: results); return .handled }
                .onKeyPress(.leftArrow) { guard browsing else { return .ignored }; move(-1, in: results); return .handled }
                .onChange(of: query) { _, _ in selection = 0 }
                .layoutPriority(1)
            ScrollViewReader { scroller in
                IslandScroll(axis: .vertical) {
                    Group {
                        if browsing { grid(results) } else { list(results) }
                    }
                    .transition(.blurReplace)
                }
                .onChange(of: selection) { _, i in
                    guard results.indices.contains(i) else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { scroller.scrollTo(results[i].id) }
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.86), value: browsing)
            .frame(minHeight: 0, alignment: .top).clipped()   // the list gives way; bar and footer always show
            footer(selected).layoutPriority(1)
        }
        .onChange(of: model.focusSearchToken) { _, _ in focused = true }
        .onAppear { if model.focusSearchToken > 0 { focused = true } }
    }

    private func grid(_ results: [Launcher.Result]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: Self.columns), spacing: 4) {
            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                GridTile(result: result, highlighted: index == selection, highlight: highlight)
                    .onTapGesture { selection = index; run(results) }
                    .cascade(index / 2)
            }
        }
    }

    private func list(_ results: [Launcher.Result]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                ResultRow(result: result, highlighted: index == selection, highlight: highlight)
                    .onTapGesture { selection = index; run(results) }
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            if results.isEmpty {
                Text("No matches").font(.system(size: 12)).foregroundStyle(Color.tertiaryText).padding(.top, 24)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: results.map(\.id))
    }

    private func searchBar(_ selected: Launcher.Result?) -> some View {
        HStack(spacing: 10) {
            ZStack(alignment: .leading) {
                // The hint rides right after the typed text: an invisible copy of it pushes the hint along.
                if !query.isEmpty, let selected {
                    HStack(spacing: 0) {
                        Text(query).hidden()
                        Text("  –  \(selected.verb)").foregroundStyle(.white.opacity(0.35))
                    }
                    .lineLimit(1)
                    .allowsHitTesting(false)
                }
                TextField("Search your Mac", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { run(launcher.search(query)) }
            }
            .font(.system(size: 17))
            if !query.isEmpty, let selected {
                ResultIcon(result: selected).frame(width: 22, height: 22)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .id(selected.id)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(Capsule().fill(.white.opacity(0.07)))
        .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0.12 : 0.06), lineWidth: 0.75))
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: selected?.id)
    }

    private func footer(_ selected: Launcher.Result?) -> some View {
        HStack(spacing: 10) {
            if let error = launcher.lastError {
                Text(error).foregroundStyle(.red.opacity(0.8)).lineLimit(1)
            } else {
                Text("Try 12*7 or todo …").foregroundStyle(Color.tertiaryText)
            }
            Spacer()
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Text(selected?.verb ?? "Open").foregroundStyle(.white.opacity(0.9))
                    KeyCap("↩")
                }
                HStack(spacing: 5) {
                    Text("Choose").foregroundStyle(.white.opacity(0.5))
                    if browsing { KeyCap("←"); KeyCap("→") }
                    KeyCap("↑"); KeyCap("↓")
                }
            }
            .fixedSize()
            .padding(.leading, 10).padding(.trailing, 5).frame(height: 24)
            .background(Capsule().fill(.white.opacity(0.07)))
        }
        .font(.system(size: 11, weight: .semibold))
    }

    private func move(_ step: Int, in results: [Launcher.Result]) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
            selection = min(max(selection + step, 0), max(results.count - 1, 0))
        }
    }

    private func run(_ results: [Launcher.Result]) {
        guard results.indices.contains(selection) else { return }
        let result = results[selection]
        launcher.run(result)
        if case .action = result { return }
        model.collapse()
    }
}

private struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            .frame(minWidth: 16, minHeight: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
    }
}

private extension Launcher.Result {
    var title: String {
        switch self {
        case .item(let i): i.name
        case .action(let a): a.title
        case .app(let u): u.deletingPathExtension().lastPathComponent
        }
    }

    var subtitle: String {
        switch self {
        case .item(let i): i.kind == .shortcut ? "Shortcut" : i.kind == .folder ? "Folder" : "Application"
        case .action(let a): a.id == "calc" ? "Calculator" : "Stitchy"
        case .app: "Application"
        }
    }

    /// What Enter does, shown after the typed text and in the footer.
    var verb: String {
        switch self {
        case .item(let i): i.kind == .shortcut ? "Run" : "Open"
        case .action(let a): a.id == "calc" ? "Copy Result" : "Run"
        case .app: "Open"
        }
    }
}

private struct ResultIcon: View {
    let result: Launcher.Result
    var body: some View {
        switch result {
        case .item(let i) where i.kind != .shortcut:
            Image(nsImage: NSWorkspace.shared.icon(forFile: i.target)).resizable()
        case .item:
            Image(systemName: "square.2.layers.3d").resizable().scaledToFit().foregroundStyle(.white.opacity(0.85)).padding(2)
        case .action(let a):
            Image(systemName: a.symbol).resizable().scaledToFit().fontWeight(.medium).foregroundStyle(.white.opacity(0.85)).padding(3)
        case .app(let u):
            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable()
        }
    }
}

/// An app or action as an icon with its name under it.
private struct GridTile: View {
    let result: Launcher.Result
    let highlighted: Bool
    let highlight: Namespace.ID
    @State private var hovering = false

    private var isApp: Bool {
        switch result { case .app: true; case .item(let i): i.kind != .shortcut; case .action: false }
    }

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if isApp {
                    ResultIcon(result: result).frame(width: 38, height: 38)
                } else {
                    ResultIcon(result: result).frame(width: 21, height: 21).frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.09)], startPoint: .top, endPoint: .bottom)))
                }
            }
            .frame(height: 38)
            .scaleEffect(hovering ? 1.1 : 1).offset(y: hovering ? -1.5 : 0)
            Text(result.title).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(highlighted || hovering ? 1 : 0.7))
                .multilineTextAlignment(.center).lineLimit(2).frame(height: 24, alignment: .top)
        }
        .padding(.top, 6).padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.11))
                    .matchedGeometryEffect(id: "selection", in: highlight)
            }
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.spring(duration: 0.28, bounce: 0.4)) { hovering = h } }
        .help(result.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(highlighted ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ResultRow: View {
    let result: Launcher.Result
    let highlighted: Bool
    let highlight: Namespace.ID
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            ResultIcon(result: result).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(result.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(height: 44)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.11))
                    .matchedGeometryEffect(id: "selection", in: highlight)
            } else if hovering {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.05))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
