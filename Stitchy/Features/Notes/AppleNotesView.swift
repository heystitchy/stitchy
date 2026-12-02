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
                HStack(spacing: 5) {
                    SearchField(text: $query, prompt: "Search Notes")
                    Button { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { notes.startCompose() } } label: {
                        Image(systemName: "square.and.pencil").font(.system(size: 12, weight: .semibold)).foregroundStyle(.yellow)
                            .frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plainHit).help("New Note in Apple Notes")
                }
                HStack(spacing: 4) {
                    folderMenu
                    Spacer(minLength: 0)
                    if case .loading = notes.status {
                        LoadingRing(color: .secondaryLabelColor, animating: true).frame(width: 10, height: 10)
                    } else {
                        Button { Task { await notes.refresh(force: true) } } label: {
                            Image(systemName: "arrow.clockwise").font(.system(size: 9, weight: .semibold))
                        }
                        .buttonStyle(.plainHit).foregroundStyle(Color.secondaryText).help("Refresh from Apple Notes")
                    }
                }
                IslandScroll(axis: .vertical) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Self.sections(notes.search(query, folderID: folderID).prefix(150)), id: \.title) { section in
                            Text(section.title).font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color.tertiaryText)
                                .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 1)
                            ForEach(section.notes) { note in
                                Button { Task { await notes.select(note.id) } } label: { NoteRow(note: note, selected: notes.selectedID == note.id) }
                                    .buttonStyle(.plainHit)
                                    .transition(.opacity.combined(with: .offset(y: 4)))
                            }
                        }
                        if notes.search(query, folderID: folderID).isEmpty, case .ready = notes.status {
                            Text(query.isEmpty ? "No notes" : "No matches").font(.system(size: 10.5)).foregroundStyle(Color.tertiaryText).padding(.top, 12)
                        }
                    }
                }
            }
            .frame(width: 168)

            NoteDetailPane(folderID: folderID)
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
            Text(notes.folders.first { $0.id == folderID }.map { "\($0.name) · \($0.account)" } ?? "All Notes")
                .font(.system(size: 10, weight: .semibold)).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(Color.secondaryText)
    }

    private var connect: some View {
        EmptyState(symbol: "note.text", tint: .yellow, title: "Apple Notes in Stitchy",
                   message: "Browse, search and create notes in iCloud and On My Mac. Notes stay in Apple Notes; macOS asks once to let Stitchy control Notes.",
                   actionTitle: "Connect Apple Notes") { settings.appleNotesEnabled = true }
    }

    private var denied: some View {
        VStack(spacing: DS.Space.s) {
            EmptyState(symbol: "hand.raised.fill", tint: .orange, title: "Stitchy isn't allowed to control Notes",
                       message: "Turn on Notes for Stitchy in Privacy & Security › Automation, then try again.")
            HStack(spacing: DS.Space.s) {
                Chip(title: "Open Automation Settings") { SystemSettingsLink.open(SystemSettingsLink.automation) }
                Chip(title: "Try Again") { Task { await notes.refresh(force: true) } }
            }
            .padding(.bottom, DS.Space.s)
        }
    }

    private func failure(_ message: String) -> some View {
        EmptyState(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Couldn't read Apple Notes", message: message,
                   actionTitle: "Try Again") { Task { await notes.refresh(force: true) } }
    }
}

private struct NoteRow: View {
    let note: AppleNotesService.Note
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if note.locked { Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(Color.secondaryText) }
                Text(note.name.isEmpty ? "Untitled" : note.name).font(DS.body.weight(.semibold)).lineLimit(1)
            }
            HStack(spacing: 4) {
                Text(Self.stamp(note.modified)).foregroundStyle(selected ? .white.opacity(0.8) : Color.secondaryText)
                Image(systemName: "folder").font(.system(size: 7.5))
                Text(note.folder).lineLimit(1)
            }
            .font(.system(size: 9.5)).foregroundStyle(Color.tertiaryText).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color.yellow.opacity(0.28) : hovering ? .white.opacity(0.06) : .clear))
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

/// Preview/edit pane for the selected note, or the composer.
private struct NoteDetailPane: View {
    let folderID: String?
    @Environment(AppleNotesService.self) private var notes
    @Environment(AppSettings.self) private var settings
    @State private var draft = ""
    @State private var preview = false
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if notes.isComposing {
                header(title: "New Note", subtitle: "Saves to \(targetFolderName)")
                editor
                HStack {
                    statusText
                    Spacer()
                    PillButton(title: "Cancel") { notes.isComposing = false }
                    PillButton(title: "Save to Apple Notes", symbol: "square.and.arrow.down", tint: .yellow, prominent: true) {
                        Task { await notes.create(text: draft, folderID: folderID ?? (settings.notesFolderID.isEmpty ? nil : settings.notesFolderID)) }
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else if let id = notes.selectedID, let note = notes.notes.first(where: { $0.id == id }) {
                header(title: note.name, subtitle: "\(note.modified.formatted(.dateTime.month(.wide).day().year().hour().minute())) · \(note.folder)")
                if notes.isLoadingDetail {
                    LoadingRing(color: .secondaryLabelColor, animating: true).frame(width: 16, height: 16).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let detail = notes.detail, detail.id == id {
                    if let reason = detail.readOnlyReason {
                        IslandScroll(axis: .vertical) {
                            Text(detail.text.isEmpty ? reason : detail.text).font(.system(size: 12)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Label(reason, systemImage: "info.circle").font(.system(size: 10)).foregroundStyle(Color.secondaryText)
                    } else {
                        editor
                    }
                }
                HStack {
                    statusText
                    Spacer()
                    PillButton(title: "Open in Notes", symbol: "arrow.up.forward.app") { notes.open(id) }
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "note.text").font(.system(size: 20)).foregroundStyle(Color.tertiaryText)
                    Text(notes.notes.isEmpty ? "No notes yet" : "Select a note").font(.system(size: 12, weight: .semibold))
                    if case .ready(let date) = notes.status {
                        Text("Synced \(date.formatted(date: .omitted, time: .shortened))").font(.system(size: 10)).foregroundStyle(Color.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(.spring(duration: 0.32, bounce: 0.15), value: notes.selectedID)
        .animation(.spring(duration: 0.32, bounce: 0.15), value: notes.isComposing)
        .onChange(of: notes.detail?.id) { _, _ in draft = notes.detail?.text ?? "" }
        .onChange(of: notes.isComposing) { _, composing in if composing { draft = ""; focused = true } }
        .onAppear { draft = notes.isComposing ? "" : notes.detail?.text ?? "" }
        .onDisappear { flush() }
    }

    private var editor: some View {
        Group {
            if preview {
                MarkdownPreview(text: $draft).font(.system(size: 12.5))
            } else {
                TextEditor(text: $draft)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .focused($focused)
            }
        }
        .well(padding: 6)
        .overlay(alignment: .topTrailing) {
            IconButton(symbol: preview ? "pencil" : "eye", size: 9, diameter: 20, help: preview ? "Edit" : "Markdown preview (tick - [ ] tasks)") {
                withAnimation(.snappy) { preview.toggle() }
            }
            .padding(4)
        }
        .onChange(of: draft) { _, _ in scheduleSave() }
    }

    private func header(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.isEmpty ? "Untitled" : title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                .contentTransition(.opacity)
            Text(subtitle).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.tertiaryText).lineLimit(1)
        }
    }

    @ViewBuilder private var statusText: some View {
        switch notes.saveState {
        case .idle: EmptyView()
        case .saving: Label("Saving…", systemImage: "arrow.triangle.2.circlepath").font(.system(size: 10)).foregroundStyle(Color.secondaryText)
        case .saved: Label("Saved to Apple Notes", systemImage: "checkmark").font(.system(size: 10)).foregroundStyle(.green)
        case .conflict:
            Button { if let id = notes.selectedID { Task { await notes.select(id) } } } label: {
                Label("Changed in Apple Notes. Reload", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
            }
            .buttonStyle(.plainHit).font(.system(size: 10, weight: .semibold)).foregroundStyle(.orange)
        case .failed(let m): Label(m, systemImage: "exclamationmark.triangle").font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
        }
    }

    private var targetFolderName: String {
        let id = folderID ?? settings.notesFolderID
        return notes.folders.first { $0.id == id }.map { "\($0.name) · \($0.account)" } ?? "your default Notes folder"
    }

    /// Edits are written to Apple Notes after a short pause in typing.
    private func scheduleSave() {
        guard !notes.isComposing, notes.detail?.readOnlyReason == nil else { return }
        saveTask?.cancel()
        let text = draft
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            await notes.save(text: text)
        }
    }

    private func flush() {
        guard saveTask != nil, !notes.isComposing else { return }
        saveTask?.cancel()
        let text = draft
        Task { await notes.save(text: text) }
    }
}
