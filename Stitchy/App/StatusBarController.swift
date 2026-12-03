// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The menu bar presence: Open, Show/Hide Island, Settings, Quit.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let isIslandVisible: () -> Bool
    private let onOpen: () -> Void
    private let onToggleIsland: () -> Void
    private let onSettings: () -> Void
    private let toggleItem = NSMenuItem(title: "Hide Island", action: #selector(toggleIsland), keyEquivalent: "")

    init(
        isIslandVisible: @escaping () -> Bool,
        onOpen: @escaping () -> Void,
        onToggleIsland: @escaping () -> Void,
        onSettings: @escaping () -> Void
    ) {
        self.isIslandVisible = isIslandVisible
        self.onOpen = onOpen
        self.onToggleIsland = onToggleIsland
        self.onSettings = onSettings
        super.init()

        item.button?.image = Self.markImage()
        item.button?.toolTip = "Stitchy"

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(makeItem("Open Stitchy", #selector(open)))
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(makeItem("Settings…", #selector(settings), key: ","))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Stitchy", #selector(quit), key: "q"))
        item.menu = menu
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.target = self
        return menuItem
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        toggleItem.title = isIslandVisible() ? "Hide Island" : "Show Island"
    }

    @objc private func open() { onOpen() }
    @objc private func toggleIsland() { onToggleIsland() }
    @objc private func settings() { onSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    /// The Stitchy mark without its tile (island, eye holes, snow cap) as a
    /// template image, drawn from the same shapes as docs/logo/stitchy-mark-mono.svg.
    static func markImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 24, height: 14), flipped: true) { _ in
            let s: CGFloat = 0.048
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x - 50) * s, y: (y - 26) * s + 0.9) }
            let snow = NSBezierPath()
            snow.move(to: p(70, 132))
            let curves: [[CGFloat]] = [
                [62, 104, 84, 82, 112, 76], [122, 62, 142, 58, 158, 64], [170, 44, 200, 38, 222, 50],
                [238, 40, 256, 44, 266, 54], [280, 32, 318, 26, 340, 40], [356, 34, 374, 40, 382, 52],
                [396, 44, 414, 48, 420, 60], [438, 50, 462, 54, 470, 70], [498, 70, 530, 96, 530, 132],
                [516, 117, 494, 113, 460, 113], [438, 113], [437, 126, 431, 133, 424, 113], [340, 113],
                [338, 141, 318, 141, 316, 113], [248, 113], [247, 121, 241, 123, 238, 113], [200, 113],
                [110, 113, 86, 117, 70, 132],
            ]
            for c in curves {
                if c.count == 2 { snow.line(to: p(c[0], c[1])) }
                else { snow.curve(to: p(c[4], c[5]), controlPoint1: p(c[0], c[1]), controlPoint2: p(c[2], c[3])) }
            }
            snow.close()

            let island = NSBezierPath(roundedRect: NSRect(origin: p(50, 96), size: NSSize(width: 500 * s, height: 184 * s)),
                                      xRadius: 92 * s, yRadius: 92 * s)
            for cx: CGFloat in [214, 386] {
                island.append(NSBezierPath(ovalIn: NSRect(origin: p(cx - 30, 144), size: NSSize(width: 60 * s, height: 100 * s))))
            }
            island.windingRule = .evenOdd
            NSColor.black.setFill()
            island.fill()
            // A thin gap separates the snow from the island.
            NSGraphicsContext.current?.compositingOperation = .clear
            snow.lineWidth = 16 * s
            snow.stroke()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            snow.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Stitchy"
        return image
    }
}
