// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

/// Clipboard history: point at a copy to see all of it, click to copy it again.
struct ClipboardView: View {
    typealias Entry = ClipboardHistory.Entry
    let query: String
    @Environment(ClipboardHistory.self) private var clipboard
    @Environment(AppSettings.self) private var settings
    @State private var kind: Entry.Kind?
    /// The copy shown large; the newest one until you point at another.
    @State private var shownID: UUID?
    @State private var copiedID: UUID?

    var body: some View {
        if !settings.clipboardEnabled {
            EmptyState(symbol: "doc.on.clipboard", title: "Clipboard History is off",
                       message: "When on, Stitchy keeps your recent copies in memory only. Password managers and concealed items are never recorded.",
                       actionTitle: "Turn On") { settings.clipboardEnabled = true }
        } else if clipboard.entries.isEmpty {
            EmptyState(symbol: "doc.on.clipboard", title: "Nothing copied yet", message: "Copy something and it lands here. Click it to copy it again.")
        } else {
            let kinds = Entry.Kind.allCases.filter { k in clipboard.entries.contains { $0.kind == k } }
            let list = clipboard.search(query).filter { kind == nil || $0.kind == kind }
            HStack(spacing: 12) {
                if let entry = list.first(where: { $0.id == shownID }) ?? list.first {
                    ClipPreview(entry: entry, copied: copiedID == entry.id) { copy(entry) }
                        .frame(width: 196)
                        .cascade(0)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if kinds.count > 1 {
                        IconTabs(tabs: [.init(value: nil, title: "All", symbol: "square.stack.fill")]
                                 + kinds.map { .init(value: $0, title: $0.title, symbol: $0.symbol, tint: $0.tint) },
                                 selection: $kind, height: 25)
                    }
                    if list.isEmpty {
                        Text("No matches").font(DS.caption).foregroundStyle(Color.tertiaryText).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        rows(list)
                    }
                }
                .cascade(1)
            }
            .onChange(of: kinds) { _, kinds in if let k = kind, !kinds.contains(k) { kind = nil } }
        }
    }

    private func rows(_ list: [Entry]) -> some View {
        let shown = (list.first { $0.id == shownID } ?? list.first)?.id
        return IslandScroll(axis: .vertical) {
            VStack(spacing: 2) {
                ForEach(list) { entry in
                    ClipRow(entry: entry, shown: entry.id == shown, copied: entry.id == copiedID) { copy(entry) }
                        .onHover { if $0 { withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) { shownID = entry.id } } }
                        .scrollEdge(.vertical)
                        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity.combined(with: .scale(scale: 0.95))))
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.84), value: list.map(\.id))
        }
    }

    private func copy(_ entry: Entry) {
        shownID = entry.id
        clipboard.copy(entry)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.7)) { copiedID = entry.id }
        Task {
            try? await Task.sleep(for: .seconds(1.1))
            if copiedID == entry.id { withAnimation(.easeOut(duration: 0.2)) { copiedID = nil } }
        }
    }
}

extension ClipboardHistory.Entry.Kind {
    var tint: Color {
        switch self {
        case .text: .white
        case .link: .mint
        case .code: .green
        case .image: .teal
        case .color: .yellow
        case .file: .indigo
        }
    }
}

extension ClipboardHistory.Entry {
    /// Icon of the app it was copied in.
    @MainActor var appIcon: NSImage? {
        guard let bundleID else { return nil }
        if let known = Self.icons[bundleID] { return known }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        Self.icons[bundleID] = icon
        return icon
    }
    @MainActor private static var icons: [String: NSImage] = [:]

    /// What another app receives when the entry is dragged out.
    @MainActor var itemProvider: NSItemProvider {
        switch content {
        case .text(let s):
            if case .link(let url) = smart { return NSItemProvider(object: url as NSURL) }
            return NSItemProvider(object: s as NSString)
        case .files(let urls): return NSItemProvider(contentsOf: urls[0]) ?? NSItemProvider()
        case .image(let image): return NSItemProvider(object: image)
        }
    }
}

// MARK: - Row

private struct ClipRow: View {
    let entry: ClipboardHistory.Entry
    let shown: Bool
    let copied: Bool
    let copy: () -> Void
    @Environment(ClipboardHistory.self) private var clipboard

    var body: some View {
        HStack(spacing: 8) {
            badge.frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(copied ? "Copied" : title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    .foregroundStyle(copied ? .green : .white)
                    .contentTransition(.opacity)
                Text([entry.sourceApp, entry.date.ago].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 0)
            if entry.pinned { Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.accent).accessibilityLabel("Pinned") }
        }
        .padding(.horizontal, 7).frame(height: 37)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(shown ? 0.12 : 0)))
        .contentShape(Rectangle())
        .onTapGesture(perform: copy)
        .onDrag { entry.itemProvider }
        .contextMenu {
            Button("Copy", action: copy)
            Button(entry.pinned ? "Unpin" : "Pin") { withAnimation(.snappy) { clipboard.togglePin(entry) } }
            Divider()
            Button("Delete") { withAnimation(.snappy) { clipboard.delete(entry) } }
        }
        .help("Click to copy, or drag it out")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, copy)
    }

    private var title: String {
        if case .link(let url) = entry.smart { return ClipPreview.host(url) }
        return entry.preview.split(whereSeparator: \.isNewline).first.map(String.init) ?? entry.preview
    }

    @ViewBuilder private var badge: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if case .image(let image) = entry.content {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: 26, height: 26).clipShape(shape)
        } else if case .files(let urls) = entry.content {
            Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path)).resizable()
        } else if case .color(let color) = entry.smart {
            shape.fill(Color(nsColor: color)).strokeBorder(.white.opacity(0.2), lineWidth: 0.75)
        } else {
            let symbol = if case .email = entry.smart { "envelope.fill" } else { entry.kind.symbol }
            shape.fill(entry.kind.tint.opacity(entry.kind == .text ? 0.1 : 0.2))
                .overlay(Image(systemName: symbol).font(.system(size: 10.5, weight: .bold)).foregroundStyle(entry.kind.tint))
        }
    }
}

// MARK: - Preview

/// The whole of one copy, and everything you can do with it.
private struct ClipPreview: View {
    let entry: ClipboardHistory.Entry
    let copied: Bool
    let copy: () -> Void
    @Environment(ClipboardHistory.self) private var clipboard
    @Environment(FileShelf.self) private var shelf
    @Environment(IslandModel.self) private var model

    static func host(_ url: URL) -> String { url.host()?.replacingOccurrences(of: "www.", with: "") ?? url.absoluteString }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            face.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(entry.id).transition(.opacity)
            HStack(spacing: 5) {
                if let icon = entry.appIcon { Image(nsImage: icon).resizable().frame(width: 15, height: 15) }
                Text(entry.measure).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            actions
        }
        .padding(11)
        .background { backdrop }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.75))
    }

    @ViewBuilder private var face: some View {
        switch entry.content {
        case .image: Color.clear
        case .files(let urls):
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: -14) {
                    ForEach(Array(urls.prefix(4).enumerated()), id: \.offset) { _, url in
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 46, height: 46)
                    }
                }
                Text(entry.preview).font(.system(size: 12, weight: .semibold)).lineLimit(3)
            }
        case .text(let text):
            switch entry.smart {
            case .color:
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.preview.uppercased()).font(.system(size: 21, weight: .bold, design: .rounded))
                    ForEach(entry.forms.dropFirst(), id: \.title) { form in
                        Text(form.text).font(.system(size: 11, weight: .medium, design: .monospaced)).opacity(0.85)
                    }
                }
                .shadow(color: .black.opacity(0.4), radius: 3)
            case .link(let url):
                VStack(alignment: .leading, spacing: 4) {
                    // The site's initial stands in for its icon: fetching one would tell the site what you copied.
                    Text(Self.host(url).prefix(1).uppercased()).font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black).frame(width: 34, height: 34).background(Color.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(Self.host(url)).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(url.path() + (url.query().map { "?" + $0 } ?? "")).font(.system(size: 10.5)).foregroundStyle(Color.secondaryText).lineLimit(2)
                }
            default:
                IslandScroll(axis: .vertical) {
                    Text(text.trimmingCharacters(in: .newlines).prefix(4000)).font(font(for: text)).lineSpacing(1.5)
                        .foregroundStyle(.white.opacity(0.94))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// Short copies are set large; long ones small enough to read more of.
    private func font(for text: String) -> Font {
        if entry.isCode { return .system(size: 10.5, design: .monospaced) }
        return text.count < 40 ? .system(size: 17, weight: .bold) : text.count < 130 ? .system(size: 13, weight: .semibold) : .system(size: 11.5, weight: .medium)
    }

    @ViewBuilder private var backdrop: some View {
        if case .image(let image) = entry.content {
            Color(white: 0.1)
                .overlay(Image(nsImage: image).resizable().aspectRatio(contentMode: .fill))
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .init(x: 0.5, y: 0.4), endPoint: .bottom))
        } else if case .color(let color) = entry.smart {
            Color(nsColor: color).overlay(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .init(x: 0.5, y: 0.35), endPoint: .bottom))
        } else {
            Color.white.opacity(0.07)
                .overlay(RadialGradient(colors: [entry.kind.tint.opacity(entry.kind == .text ? 0.07 : 0.24), .clear], center: .topLeading, startRadius: 0, endRadius: 190))
        }
    }

    private var actions: some View {
        HStack(spacing: 5) {
            Button(action: copy) {
                HStack(spacing: 5) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc.fill").font(.system(size: 10.5, weight: .bold)).contentTransition(.symbolEffect(.replace))
                    Text(copied ? "Copied" : "Copy").font(.system(size: 11.5, weight: .semibold)).fixedSize()
                }
                .foregroundStyle(copied ? .white : .black)
                .frame(maxWidth: .infinity).frame(height: 28)
                .background(Capsule().fill(copied ? Color.green.opacity(0.85) : .white))
                .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            switch entry.smart {
            case .link(let url): DockButton(symbol: "arrow.up.right", help: "Open link") { NSWorkspace.shared.open(url) }
            case .email(let address):
                DockButton(symbol: "envelope.fill", help: "New email") { if let u = URL(string: "mailto:\(address)") { NSWorkspace.shared.open(u) } }
            default: EmptyView()
            }
            if case .files(let urls) = entry.content {
                DockButton(symbol: "tray.and.arrow.down.fill", help: "Put on the shelf") { shelf.add(urls) }
            }
            DockButton(symbol: entry.pinned ? "pin.fill" : "pin", help: entry.pinned ? "Unpin" : "Pin (kept when clearing)", active: entry.pinned) {
                withAnimation(.snappy) { clipboard.togglePin(entry) }
            }
            if SnapshotRenderer.isRendering {
                DockIcon(symbol: "ellipsis")
            } else {
                Menu {
                    let forms = entry.forms
                    if !forms.isEmpty {
                        Section("Copy as") { ForEach(forms, id: \.title) { form in Button(form.title) { clipboard.copy(text: form.text) } } }
                    }
                    if case .text(let text) = entry.content, entry.smart == nil, #available(macOS 15.0, *) {
                        Button("Translate") { model.translateRequest = text; model.select(.tools) }
                    }
                    Button("Delete") { withAnimation(.snappy) { clipboard.delete(entry) } }
                } label: { DockIcon(symbol: "ellipsis") }
                    .menuStyle(.button).buttonStyle(PressableStyle()).menuIndicator(.hidden).fixedSize()
                    .help("More").accessibilityLabel("More")
            }
        }
    }
}
