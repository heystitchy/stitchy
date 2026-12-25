// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

/// Shelf page: dropped files and (when enabled) clipboard history.
struct ShelfView: View {
    enum Mode: Hashable { case files, clipboard }
    @Environment(AppSettings.self) private var settings
    @Environment(IslandModel.self) private var model
    @Environment(FileShelf.self) private var shelf
    @Environment(ClipboardHistory.self) private var clipboard
    @State private var mode: Mode
    /// Files picked for the next action; nothing picked means all of them.
    @State private var picked: Set<UUID> = []
    @State private var query = ""

    init(mode: Mode = .files) { _mode = State(initialValue: mode) }

    private var showsClipboard: Bool { mode == .clipboard || !settings.shelfEnabled }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if settings.shelfEnabled {
                    IconTabs(tabs: [.init(value: .files, title: "Files", symbol: "tray.full.fill"),
                                    .init(value: .clipboard, title: "Clipboard", symbol: "doc.on.clipboard.fill")], selection: $mode)
                }
                Spacer(minLength: 6)
                if showsClipboard { clipboardTools } else if !shelf.items.isEmpty { fileTools }
            }
            .frame(height: 28)
            Group {
                if showsClipboard {
                    PrivateGate { ClipboardView(query: query) }
                } else {
                    FilesView(picked: $picked, selection: selection)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.blurReplace)
            .id(showsClipboard)
        }
        .onChange(of: model.isFileDragActive) { _, dragging in if dragging { mode = .files } }
        .onChange(of: shelf.items.map(\.id)) { _, ids in picked.formIntersection(ids) }
    }

    @ViewBuilder private var clipboardTools: some View {
        if settings.clipboardEnabled, !clipboard.entries.isEmpty {
            SearchField(text: $query, prompt: "Search").frame(width: 150)
            DockButton(symbol: "trash", help: "Clear everything except pinned copies") { withAnimation(.snappy) { clipboard.clear() } }
        }
    }

    @ViewBuilder private var fileTools: some View {
        DockButton(symbol: "plus", help: "Add files, or drop them here") { chooseShelfFiles(shelf, model) }
        DockButton(symbol: "eye", help: "Quick Look") { shelf.quickLook(selection) }
        DockButton(symbol: "trash", help: picked.isEmpty ? "Remove unpinned files from the shelf. Files on disk are not touched."
                                                         : "Remove the picked files from the shelf. Files on disk are not touched.") {
            withAnimation(.snappy) {
                if picked.isEmpty { shelf.clear() } else { selection.forEach(shelf.remove) }
            }
        }
    }

    private var selection: [FileShelf.Item] { picked.isEmpty ? shelf.items : shelf.items.filter { picked.contains($0.id) } }
}

/// The island panel can't host a sheet, so Stitchy activates first.
@MainActor private func chooseShelfFiles(_ shelf: FileShelf, _ model: IslandModel) {
    model.collapse()
    NSApp.activate()
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.canChooseDirectories = true
    panel.begin { if $0 == .OK { shelf.add(panel.urls) } }
}

/// How much is on the shelf. Drag it and every file comes along in one go.
private struct DragAllHandle: View {
    let urls: [URL]
    let title: String
    let bytes: Int64
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "hand.draw.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(hovering ? 1 : 0.6))
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).contentTransition(.numericText())
            if bytes > 0 {
                Text(bytes.byteString).font(.system(size: 12.5, weight: .medium).monospacedDigit()).foregroundStyle(Color.secondaryText)
                    .contentTransition(.numericText())
            }
        }
        .fixedSize()
        .padding(.horizontal, 13).frame(height: 34)
        .background(Capsule().fill(.white.opacity(hovering ? 0.16 : 0.07)))
        .overlay { if !SnapshotRenderer.isRendering { DragSource(urls: urls) } }
        .onHover { hovering = $0 }
        .animation(Interaction.spring, value: hovering)
        .animation(.snappy, value: title)
        .help("Drag from here to take these files out together")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). Drag to take them out together")
    }
}

/// SwiftUI drags one item at a time; this AppKit view drags them all.
private struct DragSource: NSViewRepresentable {
    let urls: [URL]
    func makeNSView(context: Context) -> DragNSView { DragNSView() }
    func updateNSView(_ view: DragNSView, context: Context) { view.urls = urls }

    final class DragNSView: NSView, NSDraggingSource {
        var urls: [URL] = []
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { dragging = false }
        override func mouseDragged(with event: NSEvent) {
            guard !dragging, !urls.isEmpty else { return }
            dragging = true
            let at = convert(event.locationInWindow, from: nil)
            let items = urls.enumerated().map { i, url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                let shift = CGFloat(min(i, 4)) * 5   // a small fan under the pointer
                item.setDraggingFrame(NSRect(x: at.x - 24 + shift, y: at.y - 24 - shift, width: 48, height: 48),
                                      contents: NSWorkspace.shared.icon(forFile: url.path))
                return item
            }
            beginDraggingSession(with: items, event: event, source: self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .link, .generic] : [.copy, .generic]
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}

private struct FilesView: View {
    @Binding var picked: Set<UUID>
    let selection: [FileShelf.Item]
    @Environment(FileShelf.self) private var shelf
    @Environment(IslandModel.self) private var model
    @Environment(CaptureService.self) private var capture

    var body: some View {
        if shelf.items.isEmpty {
            dropZone
        } else {
            VStack(spacing: 8) {
                tiles
                    // The files stay put while something is dragged in or out; the drop target glows over them.
                    .opacity(model.isDropTargeted ? 0.25 : 1)
                    .overlay { if model.isDropTargeted { dropZone.transition(.opacity.combined(with: .scale(scale: 0.97))) } }
                    .animation(.spring(response: 0.3, dampingFraction: 0.8), value: model.isDropTargeted)
                actions
            }
        }
    }

    /// Files lie on the page as themselves: centred while they fit, then the row scrolls.
    private var tiles: some View {
        GeometryReader { geo in
            IslandScroll(axis: .horizontal) {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(shelf.items.enumerated()), id: \.element.id) { i, item in
                        FileTile(item: item, picked: picked.contains(item.id)) {
                            withAnimation(Interaction.spring) { picked.formSymmetricDifference([item.id]) }
                        }
                        .cascade(i)
                        .scrollEdge(.horizontal)
                        .transition(.asymmetric(insertion: .scale(scale: 0.5, anchor: .bottom).combined(with: .opacity).combined(with: .offset(y: -24)),
                                                removal: .scale(scale: 0.7).combined(with: .opacity)))
                    }
                }
                .padding(.horizontal, 2)
                .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                .animation(.spring(duration: 0.45, bounce: 0.3), value: shelf.items.map(\.id))
            }
            .scrollClipDisabled()
        }
    }

    // MARK: Actions

    /// What you have on the left; on the right AirDrop and what fits these files best. The rest is in the menu.
    private var actions: some View {
        let files = selection.filter(shelf.exists)
        let all = FileShelf.actions(for: files.map(shelf.kind))
        let shown = Array(all.prefix(3)), rest = Array(all.dropFirst(3))
        let title = picked.isEmpty ? (shelf.items.count == 1 ? "1 file" : "\(shelf.items.count) files") : "\(picked.count) of \(shelf.items.count)"
        return HStack(spacing: 6) {
            DragAllHandle(urls: files.map(\.url), title: title, bytes: shelf.totalBytes(selection))
            Spacer(minLength: 0)
            ForEach(shown, id: \.self) { action in
                let face = face(of: action)
                ActionButton(title: face.title, symbol: face.symbol, help: face.help, prominent: action == .airDrop) { run(action) }
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            if !SnapshotRenderer.isRendering {
                Menu {
                    ForEach(rest, id: \.self) { action in Button(face(of: action).title) { run(action) } }
                    if !rest.isEmpty { Divider() }
                    Button("Show in Finder") { shelf.reveal(selection) }
                    Button("Copy Paths") { shelf.copyPaths(selection) }
                } label: { more }
                    .menuStyle(.button).buttonStyle(PressableStyle()).menuIndicator(.hidden).fixedSize()
                    .help("More").accessibilityLabel("More actions")
            } else { more }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: shown)
    }

    private var more: some View {
        Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            .frame(width: 34, height: 34).background(Circle().fill(.white.opacity(0.09))).contentShape(Circle())
    }

    private func face(of action: FileShelf.Action) -> (title: String, symbol: String, help: String) {
        switch action {
        case .airDrop: (shelf.airDropInProgress == nil ? "AirDrop" : "Sending…", "stitchy.airdrop", "Send with AirDrop")
        case .unzip: ("Unzip", "archivebox", "Unpacks into a new folder next to the zip.")
        case .cutOut: ("Cut Out", "scissors", "Cuts the subject out of each image into a new PNG.")
        case .shrink: ("Shrink", "arrow.down.right.and.arrow.up.left", "Saves a smaller copy of each image, PDF and video.")
        case .makePDF: ("Make PDF", "doc.richtext", "Combines PDFs and images, in order, into a new PDF.")
        case .copyText: ("Copy Text", "text.viewfinder", "Reads the text in the first image or PDF and copies it.")
        case .zip: ("Zip", "archivebox.fill", "Creates a .zip next to the first file. Originals are untouched.")
        case .gather: ("New Folder", "folder.badge.plus", "Copies the files into a new folder. Originals stay where they are.")
        }
    }

    private func run(_ action: FileShelf.Action) {
        let files = selection
        switch action {
        case .airDrop: shelf.airDrop(files)
        case .unzip: Task { for f in files where shelf.isZip(f) { await shelf.unzip(f) } }
        case .cutOut:
            Task { for f in files where shelf.isImage(f) { if let out = await capture.removeBackground(f.url) { shelf.add([out]) } } }
        case .shrink: Task { await shelf.shrink(files) }
        case .makePDF: shelf.combineIntoPDF(files)
        case .copyText: if let f = files.first(where: { shelf.isImage($0) || shelf.isPDF($0) }) { Task { await capture.copyText(from: f.url) } }
        case .zip: Task { await shelf.compress(files) }
        case .gather: shelf.gatherIntoFolder(files)
        }
    }

    // MARK: Empty

    private var dropZone: some View {
        let targeted = model.isDropTargeted
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 5) {
            Text(targeted ? "Let go to add" : "Drop files here").font(.system(size: 21, weight: .bold)).tracking(-0.3)
                .contentTransition(.opacity).scaleEffect(targeted ? 1.08 : 1)
            if shelf.items.isEmpty, !targeted {
                Text("They wait here until you drag them out.").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryText)
                Button { chooseShelfFiles(shelf, model) } label: {
                    Text("Choose Files").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 16).frame(height: 32).background(Capsule().fill(.white)).contentShape(Capsule())
                }
                .buttonStyle(PressableStyle()).padding(.top, 9)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Light pools at the bottom and rises to meet the files.
            shape.fill(RadialGradient(colors: [.white.opacity(targeted ? 0.4 : 0.1), .clear], center: .bottom,
                                      startRadius: 0, endRadius: targeted ? 330 : 190))
            shape.fill(.white.opacity(0.04))
            shape.strokeBorder(.white.opacity(targeted ? 0.35 : 0.08), lineWidth: 1)
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.72), value: targeted)
    }
}

/// A shelf action: a round button that names itself under the pointer.
private struct ActionButton: View {
    let title: String
    let symbol: String
    let help: String
    var prominent = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let open = prominent || hovering
        Button(action: action) {
            HStack(spacing: 6) {
                SymbolIcon(name: symbol, size: 15).font(.system(size: 14, weight: .semibold))
                if open { Text(title).font(.system(size: 12.5, weight: .semibold)).fixedSize().transition(.opacity) }
            }
            .foregroundStyle(prominent ? .black : .white.opacity(open ? 1 : 0.85))
            .padding(.horizontal, open ? 13 : 0).frame(minWidth: 34).frame(height: 34)
            .background(Capsule().fill(prominent ? Color.accent.opacity(hovering ? 0.85 : 1) : .white.opacity(hovering ? 0.18 : 0.09)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { hovering = h } }
        .help(help).accessibilityLabel(title)
    }
}

private struct FileTile: View {
    static let width: CGFloat = 98, art = CGSize(width: 92, height: 78)
    let item: FileShelf.Item
    let picked: Bool
    let pick: () -> Void
    @Environment(FileShelf.self) private var shelf
    @Environment(CaptureService.self) private var capture
    @Environment(AppServices.self) private var services
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false
    @State private var newName: String?
    @State private var opening: String?
    @FocusState private var naming: Bool

    /// "PDF · 1.4 MB" for a file; what it is for a folder or an app.
    private var detail: String {
        guard let v = try? item.url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]), v.isDirectory != true, let size = v.fileSize else { return item.kind }
        return [item.url.pathExtension.uppercased(), Int64(size).byteString].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let exists = shelf.exists(item)
        VStack(spacing: 7) {
            art(exists)
                .frame(width: Self.art.width, height: Self.art.height, alignment: .bottom)
                .scaleEffect(hovering ? 1.06 : 1, anchor: .bottom)
            VStack(spacing: 1) {
                if let name = newName {
                    TextField("Name", text: Binding(get: { name }, set: { newName = $0 }))
                        .textFieldStyle(.plain).font(.system(size: 11.5, weight: .semibold)).multilineTextAlignment(.center).focused($naming)
                        .onSubmit { if shelf.rename(item, to: name) { newName = nil } }
                        .onExitCommand { newName = nil }
                        .onChange(of: naming) { _, on in if !on { newName = nil } }
                        .padding(.horizontal, 6).frame(height: 18).background(.white.opacity(0.16), in: Capsule())
                } else {
                    // The name lights up when picked, as it does on the desktop.
                    Text(exists ? item.name : "Missing").font(.system(size: 11.5, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(picked ? .black : .white)
                        .padding(.horizontal, 7).frame(height: 18)
                        .background(Capsule().fill(Color.accent.opacity(picked ? 1 : 0)))
                }
                Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1)
            }
            .foregroundStyle(.white)
        }
        .padding(.top, 6)
        .frame(width: Self.width)
        .overlay(alignment: .topTrailing) {
            if hovering {
                corner("xmark", "Remove from Shelf (file is kept)") { withAnimation(.snappy) { shelf.remove(item) } }
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else if shelf.isPinned(item) {
                Image(systemName: "pin.fill").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                    .frame(width: 22, height: 22).accessibilityLabel("Pinned")
            }
        }
        .opacity(exists ? 1 : 0.4)
        .task(id: item.url) { opening = await Self.opening(of: item.url) }
        .animation(.spring(duration: 0.32, bounce: 0.35), value: hovering)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        // Two clicks open it, and pick it twice, which leaves the selection as it was.
        .onTapGesture(count: 2) { if exists { shelf.open(item) } }
        .simultaneousGesture(TapGesture().onEnded { if newName == nil { pick() } })
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .modifier(ReorderDrop(item: item))
        .contextMenu {
            Button("Open") { shelf.open(item) }.disabled(!exists)
            Button("Quick Look") { shelf.quickLook([item]) }.disabled(!exists)
            Button("Rename…") { startRename() }.disabled(!exists)
            Button("Show in Finder") { shelf.reveal([item]) }.disabled(!exists)
            Button("AirDrop") { shelf.airDrop([item]) }.disabled(!exists)
            Divider()
            Button("Compress to Zip") { Task { await shelf.compress([item]) } }.disabled(!exists)
            if shelf.isImage(item) {
                Button("Save a PNG Copy") { shelf.convertImage(item, toPNG: true) }
                Button("Save a JPEG Copy") { shelf.convertImage(item, toPNG: false) }
                Menu("Save a Resized Copy") {
                    ForEach([3840, 2560, 1920, 1280, 1024, 512], id: \.self) { px in
                        Button("\(px) px (longest side)") { shelf.resizeImage(item, maxPixels: px) }
                    }
                }
            }
            if shelf.isImage(item) {
                Button("Save a Compressed Copy") { shelf.compressImage(item) }.disabled(!exists)
            }
            if shelf.isVideo(item) {
                Button("Save a Compressed Copy (HEVC 1080p)") { Task { await shelf.compressVideo(item) } }.disabled(!exists)
            }
            if shelf.isImage(item) || item.url.pathExtension.lowercased() == "pdf" {
                Button("Copy Text (OCR)") { Task { await capture.copyText(from: item.url) } }.disabled(!exists)
            }
            if shelf.isImage(item) {
                Button("Annotate…") { services.annotator.open(item.url) }.disabled(!exists)
                Button("Remove Background") {
                    Task { if let out = await capture.removeBackground(item.url) { shelf.add([out]) } }
                }.disabled(!exists)
            }
            if shelf.isZip(item) {
                Button("Unzip Here") { Task { await shelf.unzip(item) } }.disabled(!exists)
            }
            if shelf.isPDF(item) {
                Button("Save a Smaller PDF") { shelf.shrinkPDF(item) }.disabled(!exists)
            }
            Button("Copy Path") { shelf.copyPaths([item]) }
            Divider()
            Button(shelf.isPinned(item) ? "Unpin" : "Pin to Shelf") { shelf.togglePin(item) }
            Button("Remove from Shelf") { shelf.remove(item) }
        }
        .help(exists ? item.url.path : "Missing: \(item.url.path)")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, pick)
    }

    /// The file as it looks: its own picture or first page, an app or folder's icon, or a plain page with its type.
    @ViewBuilder private func art(_ exists: Bool) -> some View {
        let edge = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let ring = edge.strokeBorder(picked ? Color.accent : .white.opacity(0.14), lineWidth: picked ? 2.5 : 0.75)
        let kind = shelf.kind(of: item)
        if kind == .folder || kind == .app {
            Image(nsImage: shelf.icon(for: item)).resizable().aspectRatio(contentMode: .fit)
                .shadow(color: picked ? .accent : .clear, radius: 7)
        } else if settings.shelfPreviews, let opening {
            // Quick Look's picture of a text file is too small to read here.
            Text(opening).font(.system(size: 6, weight: .medium, design: .monospaced)).lineSpacing(1).foregroundStyle(.black.opacity(0.75))
                .padding(7).frame(width: 60, height: 78, alignment: .topLeading).clipped()
                .background(edge.fill(Color(white: 0.96))).overlay(ring)
        } else if settings.shelfPreviews, exists, let thumb = shelf.thumbnail(for: item, size: 240) {
            Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fit)
                .clipShape(edge).overlay(ring).transition(.opacity)
        } else {
            let type = item.url.pathExtension.uppercased()
            VStack(alignment: .leading, spacing: 5) {
                ForEach([30.0, 38, 22], id: \.self) { Capsule().fill(.black.opacity(0.13)).frame(width: $0, height: 3.5) }
                Spacer(minLength: 0)
                Text(type.isEmpty ? "FILE" : String(type.prefix(5))).font(.system(size: 11, weight: .heavy)).foregroundStyle(.black.opacity(0.6))
            }
            .padding(9).frame(width: 60, height: 78, alignment: .topLeading)
            .background(edge.fill(Color(white: 0.94))).overlay(ring)
        }
    }

    /// The first lines of a text file; nil for everything else.
    nonisolated private static func opening(of url: URL) async -> String? {
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .plainText) == true,
              let file = try? FileHandle(forReadingFrom: url), let data = try? file.read(upToCount: 600) else { return nil }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func startRename() {
        newName = item.url.deletingPathExtension().lastPathComponent
        DispatchQueue.main.async { naming = true }
    }

    private func corner(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(Circle().fill(Color(white: 0.12).opacity(0.85))).contentShape(Circle())
        }
        .buttonStyle(PressableStyle()).help(help).accessibilityLabel(help)
    }
}

/// Dropping onto a tile reorders shelf files or inserts new ones there.
private struct ReorderDrop: ViewModifier {
    let item: FileShelf.Item
    @Environment(FileShelf.self) private var shelf
    @State private var targeted = false

    func body(content: Content) -> some View {
        if SnapshotRenderer.isRendering {
            content
        } else {
            content
                .overlay(alignment: .leading) {
                    if targeted { Capsule().fill(.white).frame(width: 3).padding(.vertical, 8).offset(x: -4).transition(.opacity) }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    // New files onto a folder tile are copied into it; shelf files dropped anywhere reorder.
                    let onShelf = Set(shelf.items.map(\.url))
                    let incoming = urls.map(\.standardizedFileURL).filter { !onShelf.contains($0) }
                    if shelf.isFolder(item), !incoming.isEmpty, incoming.count == urls.count {
                        shelf.copy(incoming, intoFolder: item)
                        return true
                    }
                    return withAnimation(.snappy) { shelf.place(urls, before: item) }
                } isTargeted: { t in withAnimation(.easeOut(duration: 0.12)) { targeted = t } }
        }
    }
}
