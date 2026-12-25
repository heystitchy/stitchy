// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Notes page: Apple Notes first; legacy notes saved by earlier Stitchy
/// versions appear under "On This Mac" until you move them.
struct NotesView: View {
    enum Source: Hashable { case apple, local }
    @Environment(NotesStore.self) private var local
    @State private var source: Source = .apple

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !local.notes.isEmpty {
                IconTabs(tabs: [.init(value: .apple, title: "Apple Notes", symbol: "note.text", tint: .yellow),
                                .init(value: .local, title: "On This Mac", symbol: "laptopcomputer")], selection: $source, height: 25)
            }
            if source == .local, !local.notes.isEmpty { LocalNotesView() } else { AppleNotesView() }
        }
    }
}

/// Notes saved inside Stitchy by earlier versions. Kept until moved.
struct LocalNotesView: View {
    @Environment(NotesStore.self) private var notes
    @Environment(AppleNotesService.self) private var apple
    @State private var confirmMove = false
    @State private var moveStatus: String?
    @State private var query = ""
    @State private var draft = ""
    @State private var editor = MarkdownEditorHandle()

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    SearchField(text: $query, prompt: "Search")
                    DockButton(symbol: "arrow.up.forward.app", help: "Move all to Apple Notes") {
                        confirmMove = true
                    }
                }
                IslandScroll(axis: .vertical) {
                    VStack(spacing: 2) {
                        ForEach(notes.search(query)) { note in
                            Button { select(note) } label: {
                                NoteRow(title: note.title, detail: NoteRow.stamp(note.updated), selected: notes.selectedID == note.id)
                            }
                            .buttonStyle(.plainHit)
                        }
                    }
                }
            }
            .frame(width: 158)

            Group {
                if let selected = notes.selected {
                    VStack(spacing: 6) {
                        if SnapshotRenderer.isRendering {
                            MarkdownPreview(text: $draft, titled: true)
                        } else {
                            MarkdownEditor(text: $draft, handle: editor).padding(.horizontal, -5)
                                .onChange(of: draft) { _, text in if let id = notes.selectedID { notes.update(id, text: text) } }
                        }
                        HStack {
                            MarkdownBar(handle: editor)
                            Spacer()
                            DockButton(symbol: "trash", help: "Delete") { notes.delete(selected.id) }
                        }
                    }
                } else {
                    VStack(spacing: 6) {
                        Text("Pick a note").font(.system(size: 14, weight: .bold))
                        Text("Saved on this Mac only.").font(DS.caption).foregroundStyle(Color.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .modifier(NotePaper())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { draft = notes.selected?.text ?? "" }
        .onDisappear { notes.saveNow() }
        .overlay(alignment: .bottomLeading) {
            if let moveStatus { Text(moveStatus).font(.system(size: 10)).foregroundStyle(Color.secondaryText) }
        }
        .confirmationDialog("Move \(notes.notes.count) notes to Apple Notes?", isPresented: $confirmMove) {
            Button("Move to Apple Notes") { Task { await moveAll() } }
        } message: {
            Text("Each note is created in Apple Notes first; the copy in Stitchy is removed only after Apple Notes confirms it was saved.")
        }
    }

    /// Explicit migration: create in Apple Notes, then delete locally on success.
    private func moveAll() async {
        var moved = 0
        for note in notes.notes {
            if await apple.create(text: note.text, folderID: nil) != nil {
                notes.delete(note.id)
                moved += 1
            }
        }
        notes.saveNow()
        moveStatus = moved == 0 ? "Nothing moved. Check Apple Notes access." : "Moved \(moved) notes to Apple Notes."
    }

    private func select(_ note: NotesStore.Note) {
        notes.selectedID = note.id
        draft = note.text
    }
}

/// Compact search field styled for the island.
struct SearchField: View {
    @Binding var text: String
    var prompt: String
    var focusToken: Int = 0
    var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.secondaryText)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($focused)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.tertiaryText) }
                    .buttonStyle(.plainHit)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(.white.opacity(0.09), in: Capsule())
        .onChange(of: focusToken) { _, _ in focused = true }
        .onAppear { if focusToken > 0 { focused = true } }
    }
}
