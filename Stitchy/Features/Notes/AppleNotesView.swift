// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Apple Notes in the island: list, search, folders, preview/edit, create,
/// Open in Notes. Everything is read from and written to Apple Notes.
struct AppleNotesView: View {
    @Environment(AppleNotesService.self) private var notes
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var folderID: String?

    var body: some View {
        Group {
            if !settings.appleNotesEnabled {
                connect
            } else {
                switch notes.status {
                case .denied: denied
                case .failed(let message) where notes.notes.isEmpty: failure(message)
                default: browser
                }
            }
        }
        .task(id: settings.appleNotesEnabled) {
            if settings.appleNotesEnabled { await notes.refresh() }
        }
    }

    private var browser: some View {
        HStack(spacing: 12) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    SearchField(text: $query, prompt: "Search")
                    Button { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { notes.startCompose() } } label: {
                        Image(systemName: "square.and.pencil").font(.system(size: 12.5, weight: .bold)).foregroundStyle(.black).offset(y: -0.5)
                            .frame(width: 28, height: 28).background(Circle().fill(.yellow)).contentShape(Circle())
                    }
                    .buttonStyle(PressableStyle()).help("New Note in Apple Notes").accessibilityLabel("New Note")
                }
                let found = notes.search(query, folderID: folderID)
                IslandScroll(axis: .vertical) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Self.sections(found.prefix(150)), id: \.title) { section in
                            Text(section.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.tertiaryText)
                                .padding(.horizontal, 9).padding(.top, 5).padding(.bottom, 1)
                            ForEach(section.notes) { note in
                                Button { Task { await notes.select(note.id) } } label: {
                                    NoteRow(title: note.name, detail: folderID == nil ? "\(NoteRow.stamp(note.modified)) · \(note.folder)" : NoteRow.stamp(note.modified),
                                            locked: note.locked, selected: notes.selectedID == note.id && !notes.isComposing)
                                }
                                .buttonStyle(.plainHit)
                                .scrollEdge(.vertical)
                                .transition(.opacity.combined(with: .offset(y: 4)))
                            }
                        }
                        if found.isEmpty, case .ready = notes.status {
                            Text(query.isEmpty ? "No notes" : "No matches").font(DS.caption).foregroundStyle(Color.tertiaryText)
                                .frame(maxWidth: .infinity).padding(.top, 24)
                        }
                    }
                    .animation(.spring(response: 0.34, dampingFraction: 0.85), value: found.map(\.id))
                }
                HStack(spacing: 4) {
                    folderMenu
                    Spacer(minLength: 0)
                    if case .loading = notes.status {
                        LoadingRing(color: .secondaryLabelColor, animating: true).frame(width: 11, height: 11)
                    } else {
                        Button { Task { await notes.refresh(force: true) } } label: {
                            Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.plainHit).foregroundStyle(Color.secondaryText).help("Refresh from Apple Notes").accessibilityLabel("Refresh")
                    }
                }
                .padding(.horizontal, 6).frame(height: 18)
            }
            .frame(width: 158).cascade(0)

            NoteDetailPane(folderID: folderID).cascade(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Groups notes the way Notes does: Today, Previous 7 Days, Previous 30 Days, Earlier.
    static func sections(_ list: some Sequence<AppleNotesService.Note>) -> [(title: String, notes: [AppleNotesService.Note])] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func bucket(_ d: Date) -> Int {
            if d >= today { return 0 }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: today).day ?? 99
            return days <= 7 ? 1 : days <= 30 ? 2 : 3
        }
        let titles = ["Today", "Previous 7 Days", "Previous 30 Days", "Earlier"]
        let grouped = Dictionary(grouping: list, by: { bucket($0.modified) })
        return (0..<4).compactMap { i in grouped[i].map { (titles[i], $0) } }
    }

    private var folderMenu: some View {
        Menu {
            Button("All Notes") { folderID = nil }
            let accounts = Dictionary(grouping: notes.folders, by: \.account)
            ForEach(accounts.keys.sorted(), id: \.self) { account in
                Section(account) {
                    ForEach(accounts[account] ?? []) { folder in Button(folder.name) { folderID = folder.id } }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "folder.fill").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.yellow)
                Text(notes.folders.first { $0.id == folderID }.map(\.name) ?? "All Notes").font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 7.5, weight: .bold)).opacity(0.6)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plainHit).menuIndicator(.hidden)
        .foregroundStyle(Color.secondaryText)
    }

    private var connect: some View {
        EmptyState(symbol: "note.text", tint: .yellow, title: "Apple Notes in Stitchy",
                   message: "Browse, search and create notes in iCloud and On My Mac. Notes stay in Apple Notes; macOS asks once to let Stitchy control Notes.",
                   actionTitle: "Connect Apple Notes") { settings.appleNotesEnabled = true }
    }

    private var denied: some View {
        VStack(spacing: DS.Space.s) {
            EmptyState(symbol: "hand.raised.fill", tint: .red, title: "Stitchy isn't allowed to control Notes",
                       message: "Turn on Notes for Stitchy in Privacy & Security › Automation, then try again.")
            HStack(spacing: DS.Space.s) {
                Chip(title: "Open Automation Settings") { SystemSettingsLink.open(SystemSettingsLink.automation) }
                Chip(title: "Try Again") { Task { await notes.refresh(force: true) } }
            }
            .padding(.bottom, DS.Space.s)
        }
    }

    private func failure(_ message: String) -> some View {
        EmptyState(symbol: "exclamationmark.triangle.fill", tint: .red, title: "Couldn't read Apple Notes", message: message,
                   actionTitle: "Try Again") { Task { await notes.refresh(force: true) } }
    }
}

struct NoteRow: View {
    let title: String
    let detail: String
    var locked = false
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if locked { Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(Color.secondaryText) }
                Text(title.isEmpty ? "Untitled" : title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(selected ? .yellow : Color.secondaryText).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? Color.yellow.opacity(0.17) : .white.opacity(hovering ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .animation(.spring(duration: 0.3, bounce: 0.15), value: selected)
    }

    /// Time for today, weekday this week, otherwise a short date (like Notes).
    static func stamp(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return d.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: d, to: Date()).day, days < 7 { return d.formatted(.dateTime.weekday(.wide)) }
        return d.formatted(date: .numeric, time: .omitted)
    }
}

/// The sheet a note is written on.
struct NotePaper: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        content
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(shape.fill(.white.opacity(0.065)))
            .background(shape.fill(RadialGradient(colors: [.yellow.opacity(0.12), .clear], center: .topTrailing, startRadius: 0, endRadius: 210)))
            .overlay(shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.75))
    }
}

/// Reads and edits the selected note, or writes a new one.
private struct NoteDetailPane: View {
    let folderID: String?
    @Environment(AppleNotesService.self) private var notes
    @Environment(AppSettings.self) private var settings
    @State private var draft = ""
    @State private var preview = false
    @State private var saveTask: Task<Void, Never>?
    /// The note with typing not saved yet.
    @State private var unsaved: AppleNotesService.Detail?
    @State private var editor = MarkdownEditorHandle()

    var body: some View {
        Group {
            if notes.isComposing {
                VStack(alignment: .leading, spacing: 6) {
                    text(placeholder: "New note", focused: true)
                    HStack(spacing: 5) {
                        MarkdownBar(handle: editor)
                        statusText
                        Spacer(minLength: 0)
                        DockButton(symbol: "xmark", help: "Discard") { notes.composeDraft = ""; notes.isComposing = false }
                        Button(action: save) {
                            Text(notes.saveState == .saving ? "Saving…" : "Save").font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 28).background(Capsule().fill(.yellow)).contentShape(Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(isBlank || notes.saveState == .saving).opacity(isBlank ? 0.4 : 1)
                        .help("Saves to \(targetFolderName)")
                        .keyboardShortcut(.return, modifiers: .command)
                    }
                }
                .modifier(NotePaper())
            } else if let id = notes.selectedID, let note = notes.notes.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 6) {
                    if notes.isLoadingDetail {
                        Text(note.name).font(.system(size: 19, weight: .bold)).lineLimit(1)
                        LoadingRing(color: .systemYellow, animating: true).frame(width: 18, height: 18).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let detail = notes.detail, detail.id == id, let reason = detail.readOnlyReason {
                        IslandScroll(axis: .vertical) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.name).font(.system(size: 19, weight: .bold))
                                Text(body(of: detail.text)).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Label(reason, systemImage: detail.locked ? "lock.fill" : "info.circle").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(2)
                    } else if notes.detail?.id == id {
                        text(placeholder: "Title", focused: false)
                    } else {
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 5) {
                        if notes.detail?.id == id, notes.detail?.readOnlyReason == nil, !notes.isLoadingDetail {
                            if !preview { MarkdownBar(handle: editor).transition(.move(edge: .leading).combined(with: .opacity)) }
                            DockButton(symbol: "eye", help: preview ? "Edit" : "Read it with the formatting applied", active: preview) { withAnimation(.snappy) { preview.toggle() } }
                        }
                        statusText
                        Spacer(minLength: 0)
                        DockButton(symbol: "arrow.up.forward.app", help: "Open in Notes") { notes.open(id) }
                    }
                }
                .modifier(NotePaper())
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "note.text").font(.system(size: 24, weight: .semibold)).foregroundStyle(.yellow)
                    Text(notes.notes.isEmpty ? "No notes yet" : "Pick a note").font(.system(size: 14, weight: .bold))
                    if case .ready(let date) = notes.status {
                        Text("Synced \(date.formatted(date: .omitted, time: .shortened))").font(DS.caption).foregroundStyle(Color.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(NotePaper())
            }
        }
        .animation(.spring(duration: 0.32, bounce: 0.15), value: notes.selectedID)
        .animation(.spring(duration: 0.32, bounce: 0.15), value: notes.isComposing)
        .onChange(of: notes.selectedID) { flush() }
        .onChange(of: notes.detail?.id) { _, id in if id != nil || !notes.isComposing { draft = notes.detail?.text ?? "" } }
        .onChange(of: notes.isComposing) { _, composing in draft = composing ? notes.composeDraft : notes.detail?.text ?? "" }
        .onAppear { draft = notes.isComposing ? notes.composeDraft : notes.detail?.text ?? "" }
        .onDisappear { flush() }
        .onChange(of: draft) { _, text in
            if notes.isComposing { notes.composeDraft = text } else { scheduleSave() }
        }
    }

    private var isBlank: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    @ViewBuilder private func text(placeholder: String, focused: Bool) -> some View {
        if preview && !notes.isComposing || SnapshotRenderer.isRendering {
            MarkdownPreview(text: $draft, titled: true).font(.system(size: 13))
        } else {
            MarkdownEditor(text: $draft, handle: editor, placeholder: placeholder, focused: focused)
                .padding(.horizontal, -5)   // the text view insets its lines by 5
        }
    }

    /// The note without its first line, which is shown as the title.
    private func body(of text: String) -> String {
        guard let end = text.firstIndex(of: "\n") else { return "" }
        return text[end...].trimmingCharacters(in: .newlines)
    }

    private func save() {
        Task { await notes.create(text: draft, folderID: folderID ?? (settings.notesFolderID.isEmpty ? nil : settings.notesFolderID)) }
    }

    @ViewBuilder private var statusText: some View {
        Group {
            switch notes.saveState {
            case .idle: EmptyView()
            case .saving: Text("Saving…").foregroundStyle(Color.secondaryText)
            case .saved: Label("Saved", systemImage: "checkmark").foregroundStyle(.green).help("Saved to Apple Notes")
            case .conflict:
                Button { if let id = notes.selectedID { Task { await notes.select(id) } } } label: {
                    Label("Changed in Notes. Reload", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.plainHit).foregroundStyle(.yellow)
                .help("This note changed in Apple Notes, so your edit wasn't saved over it.")
            case .failed(let m): Label(m, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).help(m)
            }
        }
        .font(.system(size: 10.5, weight: .semibold)).lineLimit(1).padding(.leading, 4)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.2), value: notes.saveState)
    }

    private var targetFolderName: String {
        let id = folderID ?? settings.notesFolderID
        return notes.folders.first { $0.id == id }.map { "\($0.name) · \($0.account)" } ?? "your default Notes folder"
    }

    /// Edits are written to Apple Notes after a short pause in typing.
    private func scheduleSave() {
        guard let detail = notes.detail, detail.readOnlyReason == nil, detail.text != draft else { return }
        saveTask?.cancel()
        unsaved = detail
        let text = draft
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            unsaved = nil
            await notes.save(text: text, to: detail)
        }
    }

    /// Saves at once when you leave the note before the pause is over.
    private func flush() {
        guard let note = unsaved else { return }
        saveTask?.cancel()
        unsaved = nil
        let text = draft
        Task { await notes.save(text: text, to: note) }
    }
}
