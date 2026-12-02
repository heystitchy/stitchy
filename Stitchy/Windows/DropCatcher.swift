// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// An invisible window over the island's drop area that receives file drags.
///
/// macOS decides which windows can take a drag when the drag begins, and the
/// island panel ignores the mouse outside the island (so the menu bar keeps
/// working). Making it interactive once a drag is noticed is too late. So this
/// window is shown on every mouse-down, before any drag can start, and hidden
/// on mouse-up; while the button is held it can't intercept clicks.
@MainActor
final class DropCatcher {
    private let panel: NSPanel
    private let view = DropCatcherView()

    var onTargeted: ((Bool) -> Void)? { get { view.onTargeted } set { view.onTargeted = newValue } }
    var onDrop: (([URL]) -> Bool)? { get { view.onDrop } set { view.onDrop = newValue } }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        view.registerForDraggedTypes([.fileURL])
    }

    func show(over frame: NSRect) {
        panel.setFrame(frame, display: false)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func move(to frame: NSRect) {
        if panel.isVisible, panel.frame != frame { panel.setFrame(frame, display: false) }
    }

    func hide() { if panel.isVisible { panel.orderOut(nil) } }
}

private final class DropCatcherView: NSView {
    var onTargeted: ((Bool) -> Void)?
    var onDrop: (([URL]) -> Bool)?

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(sender).isEmpty else { return [] }
        islandLog.info("drop catcher: file drag entered")
        onTargeted?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(sender).isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onTargeted?(false) }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onTargeted?(false)
        let urls = fileURLs(sender)
        islandLog.info("drop catcher: dropped \(urls.count, privacy: .public) file(s)")
        return onDrop?(urls) ?? false
    }
}
