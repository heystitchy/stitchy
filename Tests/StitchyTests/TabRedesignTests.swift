// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Foundation
import Testing
@testable import Stitchy

@Suite("Files, clipboard, tools and notes") @MainActor
struct TabRedesignTests {
    @Test("Alerts pick the iPhone's pill or card")
    func alertShapes() {
        #expect(ActivityEvent(symbol: "", tint: .red, title: "20% Battery", battery: 20).pillView == nil)
        #expect(ActivityEvent(symbol: "", tint: .green, title: "AirPods", detail: "L 85%", trailing: "85%", pill: true).pillView?.trailing == .ring(0.85))
        #expect(ActivityEvent(symbol: "", tint: .white, title: "Mouse", detail: "Connected", pill: true).pillView?.trailing == .word("Connected"))
        #expect(HUDEvent(symbol: "", title: "Charging", level: 0.07, battery: true).pillView.trailing == .battery(7))
        #expect(HUDEvent(symbol: "", title: "Volume", level: 0.5).pillView.trailing == .level(0.5))
        // A pill stays as tall as the island; a card is taller.
        var g = IslandGeometry(notchWidth: 100, notchHeight: 36, expandedWidth: 460, style: .island)
        #expect(g.alert.height > 60)
        g.pillSide = 44
        #expect(g.alert == CGSize(width: 188, height: 36))
        #expect(g.hud == g.alert)
    }

    @Test("Shelf actions follow the files")
    func shelfActions() {
        #expect(FileShelf.actions(for: []) == [])
        #expect(FileShelf.actions(for: [.other]) == [.airDrop, .zip])
        #expect(FileShelf.actions(for: [.archive]) == [.airDrop, .unzip])
        #expect(FileShelf.actions(for: [.image]) == [.airDrop, .cutOut, .shrink, .makePDF, .copyText, .zip])
        #expect(FileShelf.actions(for: [.pdf]) == [.airDrop, .shrink, .copyText, .zip])
        #expect(FileShelf.actions(for: [.pdf, .pdf]).contains(.makePDF))
        #expect(FileShelf.actions(for: [.folder, .other]) == [.airDrop, .zip, .gather])
    }

    @Test("Rename keeps the extension and never replaces a file")
    func rename() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StitchyRename-\(UUID().uuidString)").standardizedFileURL
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for n in ["a.txt", "b.txt"] { try Data(n.utf8).write(to: dir.appendingPathComponent(n)) }
        let shelf = FileShelf()
        shelf.add([dir.appendingPathComponent("a.txt")])
        let id = shelf.items[0].id
        #expect(!shelf.rename(shelf.items[0], to: "b"))
        #expect(!shelf.rename(shelf.items[0], to: "../c"))
        #expect(!shelf.rename(shelf.items[0], to: "  "))
        #expect(try String(contentsOf: dir.appendingPathComponent("b.txt"), encoding: .utf8) == "b.txt")
        #expect(shelf.rename(shelf.items[0], to: "plan"))
        #expect(shelf.items[0].url.lastPathComponent == "plan.txt" && shelf.items[0].id == id && shelf.exists(shelf.items[0]))
    }

    @Test("Copies offer other forms of themselves")
    func forms() {
        func entry(_ s: String) -> ClipboardHistory.Entry { .init(content: .text(s), sourceApp: nil) }
        #expect(entry("#176BFF").forms.map(\.text) == ["#176BFF", "rgb(23, 107, 255)", "hsl(218, 100%, 55%)"])
        #expect(entry("one\n two").forms.last?.text == "one two")
        #expect(entry("https://apple.com").forms.isEmpty)
        #expect(entry("buy oat milk").measure == "3 words")
    }

    @Test("Pasted text picks its tool")
    func detect() {
        #expect(DevTool.detect("{\"a\": 1}") == .jsonFormat)
        #expect(DevTool.detect("{oops") == nil)
        #expect(DevTool.detect("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig") == .jwt)
        #expect(DevTool.detect("#34C759") == .color)
        #expect(DevTool.detect("1700000000") == .timestamp)
        #expect(DevTool.detect("a%20b") == .urlDecode)
        #expect(DevTool.detect("SGVsbG8gd29ybGQ=") == .base64Decode)
        #expect(DevTool.detect("hello") == nil)
        #expect(DevTool.detect("internationalize") == nil)
        #expect(Set(DevTool.families.flatMap(\.tools)) == Set(DevTool.allCases))
    }

    @Test("One bracket key opens and closes")
    func bracket() {
        #expect(Calculator.bracket(after: "") == "(")
        #expect(Calculator.bracket(after: "(2+3") == ")")
        #expect(Calculator.bracket(after: "(2+") == "(")
        #expect(Calculator.bracket(after: "(2)") == "(")
        #expect(Calculator.bracket(after: "((2)") == ")")
    }

    private func applied(_ c: MarkdownEdit.Change?, to text: String) -> String? {
        c.map { (text as NSString).replacingCharacters(in: $0.range, with: $0.text) }
    }

    @Test("Notes: lists, bold and ticks")
    func markdownEdits() {
        func at(_ i: Int, _ n: Int = 0) -> NSRange { NSRange(location: i, length: n) }
        #expect(applied(MarkdownEdit.toggle(MarkdownEdit.task, in: "milk", at: at(2)), to: "milk") == "- [ ] milk")
        #expect(applied(MarkdownEdit.toggle(MarkdownEdit.task, in: "- [x] milk", at: at(8)), to: "- [x] milk") == "milk")
        #expect(applied(MarkdownEdit.toggle(MarkdownEdit.bullet, in: "a\nb\nc", at: at(0, 3)), to: "a\nb\nc") == "- a\n- b\nc")
        #expect(applied(MarkdownEdit.toggle(MarkdownEdit.task, in: "", at: at(0)), to: "") == "- [ ] ")
        #expect(MarkdownEdit.toggle(MarkdownEdit.task, in: "milk", at: at(2)).cursor == at(8))

        #expect(applied(MarkdownEdit.newline(in: "- [x] a", at: at(7)), to: "- [x] a") == "- [x] a\n- [ ] ")
        #expect(applied(MarkdownEdit.newline(in: "9. a", at: at(4)), to: "9. a") == "9. a\n10. ")
        #expect(applied(MarkdownEdit.newline(in: "x\n- ", at: at(4)), to: "x\n- ") == "x\n")
        #expect(MarkdownEdit.newline(in: "plain", at: at(5)) == nil)
        #expect(MarkdownEdit.newline(in: "- a", at: at(0)) == nil)

        let bold = MarkdownEdit.wrap("**", in: "so good", at: at(3, 4))
        #expect(applied(bold, to: "so good") == "so **good**")
        #expect(applied(MarkdownEdit.wrap("**", in: "so **good**", at: bold.cursor), to: "so **good**") == "so good")

        #expect(applied(MarkdownEdit.tick(in: "t\n- [ ] a", at: 5), to: "t\n- [ ] a") == "t\n- [x] a")
        #expect(MarkdownEdit.tick(in: "- [ ] a", at: 6) == nil)
        #expect(MarkdownEdit.tick(in: "", at: 0) == nil)
    }

    @Test("Styling a note never changes its text")
    func styling() {
        let view = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let text = "Title 🎈\n- [x] done **bold** `code`\n> q\n```\n# not a heading\n```\n**"
        view.string = text
        view.restyle()
        #expect(view.string == text)
        let font = view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(font?.pointSize == 19)
    }
}
