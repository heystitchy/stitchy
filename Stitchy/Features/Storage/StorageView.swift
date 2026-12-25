// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Storage tab: what fills the disk, as one bar, over three places to go: things to
/// clear, the biggest files, and apps to uninstall with what they left behind.
/// Everything removed goes to the Trash and can be put back.
struct StorageView: View {
    @Environment(StorageService.self) private var storage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    enum Pane: Hashable { case cleanup, large, apps }
    @State var pane: Pane?
    @State private var app: StorageService.App?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if let app {
                    AppDetail(app: app) { go { self.app = nil } }.transition(move(24))
                } else if let pane {
                    detail(pane).transition(move(24))
                } else {
                    DiskOverview { p in go { pane = p } }.transition(move(-24))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let error = storage.lastError {
                Text(error).font(.system(size: 10, weight: .medium)).foregroundStyle(.red).lineLimit(2)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: storage.lastMoved?.bytes)
        .task { storage.refreshVolume() }
    }

    private func go(_ change: () -> Void) { withAnimation(.spring(response: 0.36, dampingFraction: 0.9), change) }
    /// Deeper pages come from the right and leave the same way.
    private func move(_ x: CGFloat) -> AnyTransition { reduceMotion ? .opacity : .offset(x: x).combined(with: .opacity) }

    private func detail(_ pane: Pane) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                BackButton(title: pane == .cleanup ? "Clean Up" : pane == .large ? "Big Files" : "Apps") { go { self.pane = nil } }
                Spacer(minLength: 0)
                if let moved = storage.lastMoved { MovedBanner(bytes: moved.bytes) }
            }
            switch pane {
            case .cleanup: CleanupList()
            case .large: largeFiles
            case .apps: AppList { a in go { app = a } }
            }
        }
    }

    @ViewBuilder private var largeFiles: some View {
        if storage.largest.isEmpty {
            Placeholder(text: storage.isScanning ? "Measuring your folders…" : "No files over 50 MB in your folders.", symbol: "doc.fill")
        } else {
            IslandScroll(axis: .vertical) {
                VStack(spacing: 3) {
                    ForEach(Array(storage.largest.enumerated()), id: \.element.id) { i, file in
                        FileRow(item: file, biggest: storage.largest[0].bytes).cascade(i).scrollEdge(.vertical)
                    }
                }
            }
        }
    }
}

/// The way back from a page inside a tab.
struct BackButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.secondaryText)
                Text(title).font(.system(size: 14, weight: .bold))
            }
            .frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plainHit).accessibilityLabel("Back from \(title)")
    }
}

// MARK: - Disk

/// Free space, the disk as one bar, and the three places to go.
/// Pointing at part of the bar or its name shows that part's size in the headline.
private struct DiskOverview: View {
    let open: (StorageView.Pane) -> Void
    @Environment(StorageService.self) private var storage
    @State private var hovered: String?

    private struct Slice: Identifiable { let id: String; let name: String; let color: Color; let bytes: Int64 }

    private var slices: [Slice] {
        let known = storage.categories.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
            .map { Slice(id: $0.id, name: $0.name, color: $0.color, bytes: $0.bytes) }
        return known + [Slice(id: "other", name: known.isEmpty ? "Used" : "macOS & other", color: Color(white: known.isEmpty ? 0.75 : 0.42), bytes: storage.otherBytes)]
    }

    var body: some View {
        let slices = slices
        let shown = slices.first { $0.id == hovered }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text((shown?.bytes ?? storage.free).shortSize)
                    .font(DS.numerals(30, weight: .bold)).tracking(-0.6).contentTransition(.numericText())
                Text(shown?.name ?? (storage.lastMoved == nil ? "free of \(storage.total.shortSize)" : "free"))
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(shown?.color ?? Color.secondaryText).lineLimit(1)
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
                status.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            }
            .frame(height: 36)
            bar(slices).padding(.top, 8)
            legend(slices).padding(.top, 9)
            Spacer(minLength: 10)
            cards
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: hovered)
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: storage.categories)
    }

    private func bar(_ slices: [Slice]) -> some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(slices) { s in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(s.color.gradient)
                        .overlay(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous)))
                        .frame(width: max(geo.size.width * Double(s.bytes) / Double(max(storage.total, 1)) - 2, 3))
                        .opacity(hovered == nil || hovered == s.id ? 1 : 0.3)
                        .onHover { hover(s.id, $0) }
                }
                Spacer(minLength: 0)
            }
            .padding(3)
        }
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(storage.volumeName)
        .accessibilityValue("\(storage.used.fileSize) used, \(storage.free.fileSize) free")
    }

    private func legend(_ slices: [Slice]) -> some View {
        HStack(spacing: 13) {
            ForEach(slices.prefix(6)) { s in
                HStack(spacing: 5) {
                    Circle().fill(s.color).frame(width: 7, height: 7)
                    Text(s.name).font(.system(size: 10, weight: .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(.white.opacity(hovered == s.id ? 1 : 0.65))
                }
                .frame(height: 14).contentShape(Rectangle())
                .onHover { hover(s.id, $0) }
            }
        }
        .accessibilityHidden(true)
    }

    private func hover(_ id: String, _ inside: Bool) { hovered = inside ? id : hovered == id ? nil : hovered }

    @ViewBuilder private var cards: some View {
        let cleanable = storage.suggestions.filter { $0.action == .trash }.reduce(0) { $0 + $1.bytes }
        let apps = storage.categories.first { $0.id == "apps" }?.bytes ?? 0
        let appsCard = PlaceCard(symbol: "square.grid.2x2.fill", tint: .accent, title: "Apps",
                                 value: apps > 0 ? apps.shortSize : nil, detail: "Uninstall with leftovers") { open(.apps) }
        HStack(spacing: 8) {
            if storage.phase == .idle {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("What's using space?").font(DS.title)
                        Text("Nothing moves until you say so, and then only to the Trash.")
                            .font(DS.caption).foregroundStyle(Color.secondaryText).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button { Task { await storage.scan() } } label: {
                        Text("Scan Disk").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black).fixedSize()
                            .padding(.horizontal, 15).frame(height: 32).background(Capsule().fill(Color.accent)).contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle())
                }
                .frame(maxHeight: .infinity)
                .well()
                appsCard.frame(width: 128)
            } else {
                PlaceCard(symbol: "sparkles", tint: .mint, title: "Clean Up", value: cleanable > 0 ? cleanable.shortSize : nil,
                          detail: cleanable > 0 ? "Can be cleared" : storage.isScanning ? "Looking…" : "All clean") { open(.cleanup) }.cascade(0)
                PlaceCard(symbol: "doc.fill", tint: .indigo, title: "Big Files",
                          value: storage.largest.isEmpty ? nil : storage.largest.reduce(0) { $0 + $1.bytes }.shortSize,
                          detail: storage.largest.isEmpty ? storage.isScanning ? "Looking…" : "None over 50 MB" : "\(storage.largest.count) over 50 MB") { open(.large) }.cascade(1)
                appsCard.cascade(2)
            }
        }
        .frame(height: 92)
    }

    @ViewBuilder private var status: some View {
        if let moved = storage.lastMoved {
            MovedBanner(bytes: moved.bytes)
        } else {
            switch storage.phase {
            case .idle: EmptyView()
            case .scanning(let what):
                HStack(spacing: 6) {
                    LoadingRing(color: .secondaryLabelColor, animating: true).frame(width: 11, height: 11)
                    Text(what == "cleanup" ? "Finding clutter…" : "Measuring \(what)…").font(DS.caption).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
            case .done:
                Button { Task { await storage.scan() } } label: {
                    Label("Rescan", systemImage: "arrow.clockwise").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondaryText)
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(.white.opacity(0.08))).contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}

/// A place to go: its icon and name, with the space at stake in large type.
private struct PlaceCard: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String?
    let detail: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
                    Text(title).font(.system(size: 11.5, weight: .semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.3)).offset(x: hovering ? 2 : 0)
                }
                Spacer(minLength: 0)
                if let value { Text(value).font(DS.numerals(20, weight: .bold)).tracking(-0.3).contentTransition(.numericText()) }
                Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RadialGradient(colors: [tint.opacity(hovering ? 0.34 : 0.2), .clear], center: .topLeading, startRadius: 0, endRadius: 130))
            .clipShape(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous))
            .modifier(GlassPanel(radius: DS.wellRadius))
            .contentShape(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(Interaction.spring, value: hovering)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Clean up

private struct CleanupList: View {
    @Environment(StorageService.self) private var storage
    /// Rows the user flipped from their starting state.
    @State private var flipped: Set<String> = []

    private var ticked: [StorageService.Suggestion] {
        storage.suggestions.filter { $0.action == .trash && $0.rebuildable != flipped.contains($0.id) }
    }

    var body: some View {
        if storage.suggestions.isEmpty {
            Placeholder(text: storage.isScanning ? "Looking for things to clear…" : "All clean. Nothing worth clearing.", symbol: "sparkles")
        } else {
            VStack(spacing: 8) {
                IslandScroll(axis: .vertical) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(Array(storage.suggestions.enumerated()), id: \.element.id) { i, s in tile(s).cascade(i).scrollEdge(.vertical) }
                    }
                }
                if !storage.suggestions.allSatisfy({ $0.action == .reveal }) {
                    let ticked = ticked
                    TrashButton(title: ticked.isEmpty ? "Pick something to clean" : "Clean \(ticked.reduce(0) { $0 + $1.bytes }.fileSize)",
                                enabled: !ticked.isEmpty) {
                        await storage.trash(ticked.flatMap(\.urls))
                        flipped = []
                    }
                }
            }
        }
    }

    private func tile(_ s: StorageService.Suggestion) -> some View {
        let on = s.action == .trash && s.rebuildable != flipped.contains(s.id)
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: s.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(s.color.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(s.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                Text(s.bytes.shortSize).font(DS.numerals(15, weight: .bold))
                Text(s.detail).font(.system(size: 9.5)).foregroundStyle(Color.secondaryText).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if s.action == .reveal {
                Image(systemName: "arrow.up.forward").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.secondaryText).frame(width: 18)
            } else {
                Tick(on: on)
            }
        }
        .padding(.horizontal, 11).frame(height: 62)
        .background(shape.fill(on ? s.color.opacity(0.16) : .white.opacity(0.06)))
        .overlay(shape.strokeBorder(on ? s.color.opacity(0.5) : .white.opacity(0.07), lineWidth: 1))
        .modifier(HoverHighlight(cornerRadius: 15))
        .contentShape(shape)
        .onTapGesture { act(s) }
        .contextMenu { Button("Show in Finder") { storage.reveal(s.urls) } }
        .help(s.action == .reveal ? "Show in Finder" : s.detail)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { act(s) }
    }

    private func act(_ s: StorageService.Suggestion) {
        if s.action == .reveal { storage.reveal(s.urls) } else { withAnimation(.snappy(duration: 0.2)) { flipped.formSymmetricDifference([s.id]) } }
    }
}

/// What the last clean moved, with the way back.
private struct MovedBanner: View {
    let bytes: Int64
    @Environment(StorageService.self) private var storage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(.green)
            Text("\(bytes.fileSize) in the Trash").font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Button("Put Back") { Task { await storage.putBack() } }
                .buttonStyle(.plainHit).font(.system(size: 11, weight: .bold)).foregroundStyle(.white).disabled(storage.isMoving)
            Button { storage.forgetLastMoved() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                .buttonStyle(.plainHit).foregroundStyle(Color.secondaryText).accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 11).frame(height: 28)
        .background(Capsule().fill(Color.green.opacity(0.18)))
        .fixedSize()
        .transition(.scale(scale: 0.9, anchor: .trailing).combined(with: .opacity))
    }
}

// MARK: - Apps

private struct AppList: View {
    let open: (StorageService.App) -> Void
    @Environment(StorageService.self) private var storage
    enum Order: Hashable { case size, unused }
    @State private var order: Order = .size

    private var sorted: [StorageService.App] {
        storage.apps.sorted {
            order == .size ? ($0.bytes ?? 0) > ($1.bytes ?? 0) : ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(storage.apps.isEmpty ? "Finding your apps…" : "\(storage.apps.count) apps").font(DS.caption).foregroundStyle(Color.tertiaryText)
                Spacer()
                Button { withAnimation(.snappy) { order = order == .size ? .unused : .size } } label: {
                    Label(order == .size ? "Largest" : "Least used", systemImage: "arrow.up.arrow.down").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plainHit).foregroundStyle(Color.secondaryText).help("Change the order")
            }
            IslandScroll(axis: .vertical) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 6) {
                    ForEach(sorted) { app in
                        Button { open(app) } label: {
                            HStack(spacing: 9) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(app.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                                    Text(app.lastUsed.map { $0.formatted(.relative(presentation: .named)) } ?? "No record of use")
                                        .font(.system(size: 9.5)).foregroundStyle(Color.secondaryText).lineLimit(1)
                                }
                                .help("Last opened")
                                Spacer(minLength: 4)
                                Text(app.bytes?.shortSize ?? "…").font(DS.numerals(12, weight: .bold)).fixedSize()
                            }
                            .padding(.leading, 7).padding(.trailing, 11).frame(height: 48)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(0.06)))
                            .modifier(HoverHighlight(cornerRadius: 13))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle()).scrollEdge(.vertical)
                    }
                }
            }
        }
        .task { if storage.apps.contains(where: { $0.bytes == nil }) || storage.apps.isEmpty { await storage.loadApps() } }
    }
}

/// One app and every file it left in the Library, each tickable.
struct AppDetail: View {
    let app: StorageService.App
    let back: () -> Void
    @Environment(StorageService.self) private var storage
    @State var files: [StorageService.AppFile]?
    @State var ticked: Set<URL> = []
    @State private var running = false

    var body: some View {
        let chosen = (files ?? []).filter { ticked.contains($0.url) }
        VStack(spacing: 8) {
            HStack { BackButton(title: "Uninstall", action: back); Spacer() }
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 2) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 64, height: 64)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                    Text(app.name).font(.system(size: 13, weight: .bold)).lineLimit(1).padding(.top, 4)
                    Text(chosen.reduce(0) { $0 + $1.bytes }.shortSize).font(DS.numerals(17, weight: .bold)).contentTransition(.numericText())
                    Text(files.map { "with \($0.count - 1) leftover file\($0.count == 2 ? "" : "s")" } ?? "Finding leftovers…")
                        .font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
                .frame(width: 108).frame(maxHeight: .infinity)
                .well()
                VStack(spacing: 8) {
                    IslandScroll(axis: .vertical) {
                        VStack(spacing: 0) { ForEach(Array((files ?? []).enumerated()), id: \.element.id) { i, file in row(file).cascade(i) } }
                    }
                    TrashButton(title: running ? "Quit \(app.name) first" : "Move \(chosen.count) to the Trash", enabled: !running && !chosen.isEmpty) {
                        running = StorageService.isRunning(app)
                        guard !running else { return }
                        await storage.trash(chosen.map(\.url))
                        back()
                    }
                }
            }
        }
        .animation(.snappy, value: ticked)
        .task {
            let found = await storage.files(for: app)
            ticked = Set(found.filter(\.certain).map(\.url))
            withAnimation(.snappy) { files = found }
            while !Task.isCancelled {
                running = StorageService.isRunning(app)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func row(_ file: StorageService.AppFile) -> some View {
        Button { ticked.formSymmetricDifference([file.url]) } label: {
            HStack(spacing: 8) {
                Tick(on: ticked.contains(file.url))
                Text(file.place).font(.system(size: 11.5, weight: .semibold)).frame(width: 78, alignment: .leading).lineLimit(1)
                Text(file.url.lastPathComponent).font(.system(size: 10)).foregroundStyle(Color.secondaryText).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(file.bytes.shortSize).font(DS.numerals(11, weight: .bold)).fixedSize()
            }
            .padding(.horizontal, 5).frame(height: 26)
            .modifier(HoverHighlight(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plainHit)
        .help(file.certain ? file.url.path : "\(file.url.path)\nMatches the app's name only, so check it first")
        .accessibilityAddTraits(ticked.contains(file.url) ? .isSelected : [])
        .contextMenu { Button("Show in Finder") { storage.reveal([file.url]) } }
    }
}

// MARK: - Shared pieces

private struct Tick: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15, weight: .medium))
            .foregroundStyle(on ? Color.black : .white.opacity(0.3), Color.accent)
            .frame(width: 18)
            .contentTransition(.symbolEffect(.replace))
    }
}

/// The one button that removes things. It needs a second click within three seconds.
private struct TrashButton: View {
    let title: String
    let enabled: Bool
    let action: () async -> Void
    @Environment(StorageService.self) private var storage
    @State private var armed = false

    var body: some View {
        Button {
            if armed {
                armed = false
                Task { await action() }
            } else {
                withAnimation(.snappy) { armed = true }
                Task { try? await Task.sleep(for: .seconds(3)); withAnimation(.snappy) { armed = false } }
            }
        } label: {
            Text(storage.isMoving ? "Moving to the Trash…" : armed ? "Click again to move to the Trash" : title)
                .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .foregroundStyle(!enabled || storage.isMoving ? .white.opacity(0.45) : armed ? .white : .black)
                .frame(maxWidth: .infinity).frame(height: 30)
                .background(Capsule().fill(!enabled || storage.isMoving ? .white.opacity(0.08) : armed ? Color.red : .accent))
                .contentShape(Capsule())
        }
        .buttonStyle(.plainHit)
        .disabled(!enabled || storage.isMoving)
        .onChange(of: title) { armed = false }  // the choice changed, so confirm again
    }
}

private struct Placeholder: View {
    let text: String
    let symbol: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Color.tertiaryText)
            Text(text).font(DS.caption).foregroundStyle(Color.secondaryText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A big file: its size as a bar behind the row, relative to the biggest one.
private struct FileRow: View {
    let item: StorageService.Item
    let biggest: Int64
    @Environment(StorageService.self) private var storage
    @State private var hovering = false
    @State private var armed = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text([item.url.deletingLastPathComponent().lastPathComponent,
                      item.modified.map { $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 9.5)).foregroundStyle(Color.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 4)
            if hovering {
                Button { storage.reveal([item.url]) } label: { Image(systemName: "arrow.up.forward").frame(width: 20, height: 24) }
                    .buttonStyle(.plainHit).help("Show in Finder")
                Button {
                    if armed { Task { await storage.trash([item.url]) } } else { withAnimation(.snappy) { armed = true } }
                } label: { Image(systemName: armed ? "trash.fill" : "trash").foregroundStyle(armed ? .red : .white).frame(width: 20, height: 24) }
                    .buttonStyle(.plainHit).help(armed ? "Click again to move to the Trash" : "Move to the Trash").disabled(storage.isMoving)
            }
            Text(item.bytes.shortSize).font(DS.numerals(11.5, weight: .bold))
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 6).frame(height: 36)
        .background(alignment: .leading) {
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(hovering ? 0.22 : 0.13))
                    .frame(width: max(geo.size.width * Double(item.bytes) / Double(max(biggest, 1)), 18))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0; if !$0 { armed = false } }
        .contextMenu {
            Button("Show in Finder") { storage.reveal([item.url]) }
            Button("Move to Trash") { Task { await storage.trash([item.url]) } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Show in Finder") { storage.reveal([item.url]) }
        .accessibilityAction(named: "Move to Trash") { Task { await storage.trash([item.url]) } }
    }
}

extension Int64 {
    /// "293 GB", "1.2 GB", "640 MB": short enough for a ring or a row.
    var shortSize: String {
        let units = ["bytes", "KB", "MB", "GB", "TB"]
        var value = Double(self), unit = 0
        while value >= 999.5, unit < units.count - 1 { value /= 1000; unit += 1 }
        return "\(unit > 2 && value < 100 ? String(format: "%.1f", value) : String(Int(value.rounded()))) \(units[unit])"
    }
}
