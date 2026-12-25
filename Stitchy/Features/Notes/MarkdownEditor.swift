// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Edits to Markdown text, as "replace this range with that" so typing, undo and the cursor stay right.
enum MarkdownEdit {
    struct Change: Equatable { var range: NSRange; var text: String; var cursor: NSRange }

    static let task = "- [ ] ", bullet = "- ", heading = "# "

    /// What a line starts with when it is a list item or heading ("  - [x] ", "3. ", "# ").
    static func marker(of line: String) -> String {
        line.range(of: #"^\s*([-*•] \[[ xX]\] |[-*•] |\d+\. |#{1,3} |> )"#, options: .regularExpression).map { String(line[$0]) } ?? ""
    }

    /// Turns the selected lines into `prefix` lines, or back into plain ones if they all are already.
    static func toggle(_ prefix: String, in text: String, at selection: NSRange) -> Change {
        let ns = text as NSString
        var range = ns.lineRange(for: selection)
        if range.length > 0, ns.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
        let lines = ns.substring(with: range).components(separatedBy: "\n")
        let same = { (line: String) in normal(marker(of: line)) == prefix }
        let off = lines.allSatisfy(same)
        let out = lines.map { line -> String in
            let bare = String(line.dropFirst(marker(of: line).count))
            return off ? bare : same(line) ? line : prefix + bare
        }.joined(separator: "\n")
        let grown = (out as NSString).length - range.length
        let cursor = lines.count > 1 ? NSRange(location: range.location, length: (out as NSString).length)
                                     : NSRange(location: max(range.location, NSMaxRange(selection) + grown), length: 0)
        return Change(range: range, text: out, cursor: cursor)
    }

    private static func normal(_ marker: String) -> String {
        let m = marker.trimmingCharacters(in: .whitespaces)
        return m.contains("[") ? task : ["-", "*", "•"].contains(m) ? bullet : m.hasPrefix("#") ? heading : marker
    }

    /// Puts `mark` around the selection, or takes it off.
    static func wrap(_ mark: String, in text: String, at selection: NSRange) -> Change {
        let ns = text as NSString, inner = ns.substring(with: selection), n = (mark as NSString).length
        let outer = NSRange(location: selection.location - n, length: selection.length + 2 * n)
        if outer.location >= 0, NSMaxRange(outer) <= ns.length, ns.substring(with: outer) == mark + inner + mark {
            return Change(range: outer, text: inner, cursor: NSRange(location: outer.location, length: selection.length))
        }
        return Change(range: selection, text: mark + inner + mark, cursor: NSRange(location: selection.location + n, length: selection.length))
    }

    /// Return inside a list starts the next item; on an empty item it ends the list. Nil means a normal new line.
    static func newline(in text: String, at selection: NSRange) -> Change? {
        guard selection.length == 0 else { return nil }
        let ns = text as NSString
        var range = ns.lineRange(for: selection)
        if range.length > 0, ns.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
        let line = ns.substring(with: range), marker = marker(of: line)
        guard !marker.isEmpty, !marker.contains("#"), selection.location >= range.location + (marker as NSString).length else { return nil }
        if line == marker { return Change(range: range, text: "", cursor: NSRange(location: range.location, length: 0)) }
        var next = marker.replacingOccurrences(of: "[x]", with: "[ ]").replacingOccurrences(of: "[X]", with: "[ ]")
        if let n = Int(marker.trimmingCharacters(in: .whitespaces).dropLast()) { next = marker.replacingOccurrences(of: "\(n).", with: "\(n + 1).") }
        next = "\n" + next
        return Change(range: selection, text: next, cursor: NSRange(location: selection.location + (next as NSString).length, length: 0))
    }

    /// The box of the task at `index`, flipped. Nil when that isn't a task's box.
    static func tick(in text: String, at index: Int) -> Change? {
        let ns = text as NSString
        guard index >= 0, index < ns.length else { return nil }
        let range = ns.lineRange(for: NSRange(location: index, length: 0))
        let marker = marker(of: ns.substring(with: range)) as NSString
        let box = marker.range(of: #"\[[ xX]\]"#, options: .regularExpression)
        guard box.location != NSNotFound, index - range.location < marker.length else { return nil }
        let at = NSRange(location: range.location + box.location, length: 3)
        return Change(range: at, text: ns.substring(with: at) == "[ ]" ? "[x]" : "[ ]", cursor: NSRange(location: NSMaxRange(at), length: 0))
    }
}

/// Lets the buttons under a note act on the text view.
@MainActor final class MarkdownEditorHandle {
    fileprivate weak var view: MarkdownTextView?

    func toggle(_ prefix: String) { edit { MarkdownEdit.toggle(prefix, in: $0, at: $1) } }
    func wrap(_ mark: String) { edit { MarkdownEdit.wrap(mark, in: $0, at: $1) } }

    private func edit(_ change: (String, NSRange) -> MarkdownEdit.Change?) {
        guard let view, let c = change(view.string, view.selectedRange()) else { return }
        view.window?.makeFirstResponder(view)
        view.apply(c)
    }
}

/// A note's text with its Markdown styled as you type: a large title, bold, code, quotes and boxes you can tick.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    let handle: MarkdownEditorHandle
    var placeholder = ""
    var focused = false

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        let view = MarkdownTextView(frame: .zero)
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.insertionPointColor = .systemYellow
        view.textContainerInset = NSSize(width: 0, height: 2)
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.placeholder = placeholder
        view.string = text
        view.restyle()
        scroll.documentView = view
        handle.view = view
        if focused { DispatchQueue.main.async { [weak view] in view?.window?.makeFirstResponder(view) } }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? MarkdownTextView else { return }
        handle.view = view
        if view.string != text {   // another note, or the note was reloaded
            view.string = text
            view.undoManager?.removeAllActions(withTarget: view.textStorage as Any)
            view.restyle()
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? MarkdownTextView else { return }
            text.wrappedValue = view.string
            // Styling while an accent or kana is half typed would drop it.
            if !view.hasMarkedText() { view.restyle() }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)), let view = textView as? MarkdownTextView,
                  let change = MarkdownEdit.newline(in: view.string, at: view.selectedRange()) else { return false }
            view.apply(change)
            return true
        }
    }
}

final class MarkdownTextView: NSTextView {
    var placeholder = ""

    func apply(_ change: MarkdownEdit.Change) {
        guard shouldChangeText(in: change.range, replacementString: change.text) else { return }
        textStorage?.replaceCharacters(in: change.range, with: change.text)
        didChangeText()
        setSelectedRange(change.cursor)
        scrollRangeToVisible(change.cursor)
    }

    /// The island isn't the active window until you click in it.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: at)
        let near = firstRect(near: index).insetBy(dx: -6, dy: -2)
        if near.contains(at), let change = MarkdownEdit.tick(in: string, at: index) {
            let before = selectedRange()
            apply(change)
            setSelectedRange(before)
            return
        }
        super.mouseDown(with: event)
    }

    /// Where the marker of the line at `index` is drawn.
    private func firstRect(near index: Int) -> NSRect {
        guard let layoutManager, let textContainer else { return .zero }
        let ns = string as NSString
        guard ns.length > 0 else { return .zero }
        let line = ns.lineRange(for: NSRange(location: min(index, ns.length - 1), length: 0))
        let marker = (MarkdownEdit.marker(of: ns.substring(with: line)) as NSString).length
        guard marker > 0 else { return .zero }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: line.location, length: marker), actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawBoxes(in: dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        (placeholder as NSString).draw(at: NSPoint(x: textContainerOrigin.x + 5, y: textContainerOrigin.y),
                                       withAttributes: [.font: NSFont.systemFont(ofSize: 17, weight: .bold), .foregroundColor: NSColor.white.withAlphaComponent(0.3)])
    }

    private static func box(_ name: String, _ color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold).applying(.init(paletteColors: name.contains("check") ? [.black, color] : [color])))
    }
    private static let open = box("circle", .systemYellow), ticked = box("checkmark.circle.fill", .systemGreen)

    private func drawBoxes(in dirty: NSRect) {
        let ns = string as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line else { return }
            let marker = MarkdownEdit.marker(of: line)
            guard marker.contains("["), let image = marker.contains("[ ]") ? Self.open : Self.ticked else { return }
            let r = self.firstRect(near: range.location)
            guard r.intersects(dirty) else { return }
            image.draw(in: NSRect(x: r.minX, y: r.midY - image.size.height / 2, width: image.size.width, height: image.size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    // MARK: Styling

    private static let inline: [(NSRegularExpression, Int, NSFontTraitMask?)] = [
        (#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#, 2, .boldFontMask), (#"`([^`\n]+)`"#, 1, nil), (#"~~(.+?)~~"#, 2, nil),
    ].map { (try! NSRegularExpression(pattern: $0), $1, $2) }

    /// Colors and sizes only; the characters are never touched.
    func restyle() {
        guard let storage = textStorage else { return }
        let ns = string as NSString, all = NSRange(location: 0, length: ns.length)
        let body = NSFont.systemFont(ofSize: 13), dim = NSColor.white.withAlphaComponent(0.35)
        let spacing = NSMutableParagraphStyle()
        spacing.lineSpacing = 2
        spacing.paragraphSpacing = 2
        storage.beginEditing()
        storage.setAttributes([.font: body, .foregroundColor: NSColor.white.withAlphaComponent(0.92), .paragraphStyle: spacing], range: all)
        var first = true, fenced = false
        ns.enumerateSubstrings(in: all, options: .byLines) { line, range, _, _ in
            guard let line, !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            defer { first = false }
            if line.hasPrefix("```") { fenced.toggle(); storage.addAttribute(.foregroundColor, value: dim, range: range); return }
            if fenced { storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular), range: range); return }
            let marker = MarkdownEdit.marker(of: line)
            let mark = NSRange(location: range.location, length: (marker as NSString).length)
            // Like Notes, the first line is the title.
            if first || marker.hasPrefix("#") {
                let size: CGFloat = first ? 19 : marker == "# " ? 17 : 15
                storage.addAttribute(.font, value: NSFont.systemFont(ofSize: size, weight: .bold), range: range)
            }
            if marker.contains("[") {
                let done = !marker.contains("[ ]")
                // The marker keeps its place but isn't drawn; `draw` puts a round box there.
                storage.addAttributes([.foregroundColor: NSColor.clear, .font: NSFont.monospacedSystemFont(ofSize: 6.5, weight: .regular)], range: mark)
                if done {
                    let rest = NSRange(location: NSMaxRange(mark), length: range.length - mark.length)
                    storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.white.withAlphaComponent(0.45)], range: rest)
                }
            } else if mark.length > 0 {
                storage.addAttribute(.foregroundColor, value: marker.hasPrefix("#") || marker.hasPrefix(">") ? dim : .systemYellow, range: mark)
            }
        }
        for (regex, n, trait) in Self.inline {
            regex.enumerateMatches(in: string, range: all) { match, _, _ in
                guard let r = match?.range else { return }
                let inner = NSRange(location: r.location + n, length: r.length - 2 * n)
                if let trait {
                    let font = storage.attribute(.font, at: inner.location, effectiveRange: nil) as? NSFont ?? body
                    storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: inner)
                } else if n == 1 {
                    storage.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
                                           .backgroundColor: NSColor.white.withAlphaComponent(0.1)], range: inner)
                } else {
                    storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: inner)
                }
                storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: r.location, length: n))
                storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(r) - n, length: n))
            }
        }
        storage.endEditing()
        typingAttributes = [.font: body, .foregroundColor: NSColor.white.withAlphaComponent(0.92), .paragraphStyle: spacing]
        needsDisplay = true
    }
}

/// The formatting buttons under a note.
struct MarkdownBar: View {
    let handle: MarkdownEditorHandle

    var body: some View {
        HStack(spacing: 2) {
            button("checklist", "Checklist") { handle.toggle(MarkdownEdit.task) }
            button("list.bullet", "List") { handle.toggle(MarkdownEdit.bullet) }
            button("textformat.size", "Heading") { handle.toggle(MarkdownEdit.heading) }
            button("bold", "Bold") { handle.wrap("**") }
        }
        .padding(.horizontal, 5).frame(height: 28)
        .background(Capsule().fill(.white.opacity(0.09)))
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle()).help(help).accessibilityLabel(help)
    }
}
