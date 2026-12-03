// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Native settings window: a sidebar of panes (NavigationSplitView), each
/// page a SwiftUI grouped Form.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let services: AppServices

    init(services: AppServices) {
        self.services = services
        let host = NSHostingController(rootView: SettingsRootView().stitchyEnvironment(services))
        // Fixed sizing: automatic sizing recomputed the Form's size on every
        // display cycle (measured ~5 % CPU while the island animated).
        host.sizingOptions = []

        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbar = NSToolbar(identifier: "StitchySettings")
        window.toolbarStyle = .unified
        window.title = "Stitchy Settings"
        window.setContentSize(NSSize(width: 820, height: 620))
        window.contentMinSize = NSSize(width: 720, height: 480)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        if !window.setFrameUsingName("StitchySettings") { window.center() }
        window.setFrameAutosaveName("StitchySettings")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
