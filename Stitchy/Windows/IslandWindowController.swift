// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Positions the island panel and turns raw pointer events into island
/// behaviour: hover-to-expand, collapse-on-exit, click-outside, Escape and
/// file-drag detection.
///
/// Why event monitors instead of tracking areas: the panel is a fixed,
/// mostly transparent canvas. It ignores mouse events everywhere except the
/// island's current shape (so it never blocks the menu bar or windows
/// below), and a window that ignores mouse events gets no tracking events.
/// Global + local `NSEvent` monitors for moves/clicks/drags need no special
/// permission and are fully event-driven (no polling).
@MainActor
final class IslandWindowController: NSObject {
    private let services: AppServices
    private let dropCatcher = DropCatcher()
    private let panel: IslandPanel
    private var model: IslandModel { services.island }
    private var settings: AppSettings { services.settings }

    private var monitors: [Any] = []
    private var hoverTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private var isDragging = false
    /// Recent horizontal drag direction changes, for shake-to-open.
    private var shakeTurns: [TimeInterval] = []
    private var lastDragX: CGFloat?
    private var lastDragDirection: CGFloat = 0
    private(set) var isVisible = false
    /// Hidden because the frontmost app is in full screen (setting).
    private var hiddenForFullScreen = false
    /// Hidden while Glance owns the lock screen and plays its unlock animation.
    private var yieldingToGlance = false
    private let lockObserver = ScreenLockObserver()
    private lazy var lockArt = LockScreenArtController(services: services)

    /// Extra slack around the island so tiny pointer jitter at the edge
    /// doesn't flicker between states (Settings › Hover sensitivity).
    private var hoverMargin: CGFloat { settings.hoverMargin }
    private let exitDelay: Duration = .milliseconds(260)

    /// Trackpad pull / push in progress (see handlePull).
    private var pullTotal: CGFloat = 0
    private var pushArmed = false
    private var swipe = Swipe()

    init(services: AppServices) {
        self.services = services
        panel = IslandPanel(size: IslandGeometry.panel)
        super.init()

        let root = IslandRootView().stitchyEnvironment(services)
        let host = IslandHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host

        dropCatcher.onTargeted = { [weak self] on in self?.model.isDropTargeted = on }
        dropCatcher.onDrop = { [weak self] urls in
            guard let self, self.settings.shelfEnabled, !self.model.isScreenLocked else { return false }
            let added = self.services.shelf.add(urls)
            if self.model.isExpanded { self.model.select(.shelf); self.model.convertToHover() }
            else { self.model.expand(.hover, tab: .shelf) }
            return added > 0
        }
        lockObserver.onChange = { [weak self] locked in self?.screenLockChanged(locked) }
        model.onExpansionChange = { [weak self] expanded, source in
            self?.expansionChanged(expanded, source: source)
        }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(reposition), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.screensDidWakeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(spaceChanged),
                                                            name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        observeContinuously { [weak self] in
            guard let self else { return }
            _ = (self.settings.topGap, self.settings.horizontalOffset, self.settings.display, self.settings.hideInFullScreen, self.settings.style)
            self.reposition()
            self.updateFullScreenVisibility()
        }
    }

    // MARK: Visibility

    func show() {
        guard !isVisible else { return }
        isVisible = true
        reposition()
        panel.orderFrontRegardless()
        installMonitors()
        if settings.lockScreenIsland { LockScreenPresenter.shared?.attach(panel) }
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--preview-lockscreen") {
            let lyrics = args.indices.contains(i + 1) && args[i + 1] == "lyrics"
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))   // let Now Playing load the track and cover
                self?.lockArt.previewOnDesktop(lyrics: lyrics)
            }
        }
        if args.contains("--bench-expand") { Task { await ExpandBench.run(model: model, view: panel.contentView!) } }
    }

    /// Locked: collapse, keep the island visible (lock-screen space), and let
    /// it show only the lock-screen page. Unlocked: everything comes back.
    private func screenLockChanged(_ locked: Bool) {
        islandLog.info("screen \(locked ? "locked" : "unlocked", privacy: .public)")
        model.collapse()
        model.isScreenLocked = locked
        if locked, isVisible, settings.yieldToGlance, Glance.isRunning {
            // Glance draws its own notch here (and retries on hover): one island, not two.
            islandLog.info("lockscreen: yielding to Glance")
            yieldingToGlance = true
            setInteractive(false)
            panel.orderOut(nil)
        } else if locked, settings.lockScreenIsland, isVisible {
            hiddenForFullScreen = false
            panel.orderFrontRegardless()
        }
        lockArt.update(locked: locked)
        guard !locked, isVisible else { return }
        if yieldingToGlance { returnAfterGlance() } else { model.showUnlocked() }
    }

    /// Glance plays its unlock animation in its notch; Stitchy skips its own unlock
    /// card and comes back once Glance's notch has left the screen (at most ~6 s).
    private func returnAfterGlance() {
        Task { [weak self] in
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(150))
                if !Glance.notchOnScreen() { break }
            }
            guard let self, self.yieldingToGlance, !self.model.isScreenLocked else { return }
            islandLog.info("lockscreen: Glance done, island back")
            self.yieldingToGlance = false
            self.updateFullScreenVisibility()
        }
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        model.collapse()
        removeMonitors()
        panel.orderOut(nil)
    }

    /// Pins the panel's top edge to the top of the display (NSScreen.frame,
    /// not visibleFrame), horizontally centred.
    @objc private func reposition() {
        guard let screen = ScreenLocator.screen(for: settings.display) else { return }
        let full = screen.frame
        // Never wider than the display, or the clamp below shifts the panel off the notch.
        let size = CGSize(width: min(IslandGeometry.panel.width, full.width), height: IslandGeometry.panel.height)
        if model.panelWidth != size.width { model.panelWidth = size.width }
        var x = full.midX - size.width / 2 + settings.horizontalOffset
        x = min(max(x, full.minX), full.maxX - size.width)
        let frame = NSRect(
            x: x.rounded(),
            // The floating island sits just below the menu bar line; the notch
            // hangs from the very top.
            y: (full.maxY - settings.topGap - (settings.style == .island ? islandFloat(screen) : 0) - size.height).rounded(),
            width: size.width, height: size.height
        )
        // The default notch height matches this display's menu bar.
        let menuBar = full.maxY - screen.visibleFrame.maxY
        model.menuBarHeight = menuBar > 0 ? menuBar : max(NSStatusBar.system.thickness, 24)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// Island style: float 6 pt below the top edge, like the iPhone island.
    private func islandFloat(_ screen: NSScreen) -> CGFloat { 6 }

    @objc private func spaceChanged() {
        updateFullScreenVisibility()
        // Space-switch animations settle a moment later; check once more.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.updateFullScreenVisibility()
        }
    }

    /// Hides the island while the frontmost app covers the whole display
    /// (full screen), if enabled. Uses window bounds from CGWindowList,
    /// which needs no Screen Recording permission.
    private func updateFullScreenVisibility() {
        guard isVisible, !yieldingToGlance else { return }
        let hide = settings.hideInFullScreen && frontmostIsFullScreen()
        if hide != hiddenForFullScreen {
            hiddenForFullScreen = hide
            if hide {
                model.collapse()
                setInteractive(false)
                panel.orderOut(nil)
            }
        }
        if !hide { panel.orderFrontRegardless() }
    }

    private func frontmostIsFullScreen() -> Bool {
        guard let screen, let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != "com.apple.loginwindow",
              case let pid = front.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let target = CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY,
                            width: screen.frame.width, height: screen.frame.height)
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b) else { return false }
            return rect.integral == target.integral
        }
    }

    // MARK: Geometry

    private var screen: NSScreen? { panel.screen ?? ScreenLocator.screen(for: settings.display) }

    /// The island's target shape in screen coordinates (bottom-left origin).
    private var islandRect: NSRect {
        let mode = services.islandMode
        var size = services.islandSize(mode)
        size.width += 2 * services.bubbleExtent   // bubbles beside the island are clickable too
        let frame = panel.frame
        return NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height)
    }

    /// Where the pointer counts as "on the island". Extends up to the top
    /// edge of the display so slamming the cursor to the top centre works.
    private var hitRect: NSRect {
        var r = islandRect.insetBy(dx: -hoverMargin, dy: -hoverMargin)
        if let top = screen?.frame.maxY, r.maxY < top { r.size.height = top - r.minY }
        return r
    }

    /// Generous "magnet" zone used while dragging files.
    private var dropZone: NSRect {
        model.isExpanded ? hitRect.insetBy(dx: -24, dy: -24) : hitRect.insetBy(dx: -90, dy: -50)
    }

    // MARK: Event monitors

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        let global: [(NSEvent.EventTypeMask, (NSEvent.EventType) -> Void)] = [
            ([.mouseMoved], { [weak self] _ in self?.pointerMoved() }),
            ([.leftMouseDragged], { [weak self] _ in self?.dragMoved() }),
            ([.leftMouseDown, .rightMouseDown], { [weak self] _ in self?.clickedOutside() }),
            ([.leftMouseUp], { [weak self] _ in self?.dragEnded() }),
        ]
        for (mask, handler) in global {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { event in
                let type = event.type
                MainActor.assumeIsolated { handler(type) }
            }) { monitors.append(m) }
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp, .keyDown], handler: { [weak self] event in
            guard let self else { return event }
            // keyCode raises an exception on non-key events, so read it only for keys.
            let type = event.type, keyCode = type == .keyDown ? event.keyCode : 0
            let consumed = MainActor.assumeIsolated { self.handleLocal(type, keyCode: keyCode) }
            return consumed ? nil : event
        }) { monitors.append(m) }
        // Trackpad: pull down on the island to open it, push up on the open island's header to close it.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel], handler: { [weak self] event in
            guard let self, event.hasPreciseScrollingDeltas else { return event }
            // Fingers moving down is positive, whatever the scroll direction setting.
            let down = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
            let began = event.phase.contains(.began), ended = event.phase.contains(.ended) || event.phase.contains(.cancelled)
            let momentum = !event.momentumPhase.isEmpty
            let fromTop = event.window.map { $0.frame.height - event.locationInWindow.y } ?? .infinity
            let right = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            let consumed = MainActor.assumeIsolated {
                guard event.window === self.panel else { return false }
                if self.handleSwipe(right: right, down: down, began: began, ended: ended, momentum: momentum, fromTop: fromTop) { return true }
                return self.handlePull(down: down, began: began, ended: ended, momentum: momentum, fromTop: fromTop)
            }
            return consumed ? nil : event
        }) { monitors.append(m) }
    }

    /// A sideways two-finger gesture. It has to travel a little before it counts as sideways or up and down.
    private struct Swipe {
        var x: CGFloat = 0, y: CGFloat = 0, last: CGFloat = 0
        var allowed = false
        var sideways: Bool?
    }

    /// Two fingers sideways move between pages. Returns true when consumed.
    private func handleSwipe(right: CGFloat, down: CGFloat, began: Bool, ended: Bool, momentum: Bool, fromTop: CGFloat) -> Bool {
        if momentum { return swipe.sideways == true }   // the coast after a swipe must not scroll the new page
        if began {
            // Pages with their own sideways rows keep them; the header swipes on every page.
            let header = fromTop < model.geometry.notchHeight + 44
            let ownsRows: Set<IslandTab> = [.shelf, .agents, .activity]
            swipe = Swipe()
            swipe.allowed = model.isExpanded && !model.isScreenLocked && !model.editingWidgets && (header || !ownsRows.contains(model.tab))
        }
        guard swipe.allowed else { return false }
        swipe.x += right
        swipe.y += down
        if swipe.sideways == nil, abs(swipe.x) + abs(swipe.y) > 8 { swipe.sideways = abs(swipe.x) > abs(swipe.y) * 1.5 }
        guard swipe.sideways == true else { return false }
        if !ended { swipe.last = right }
        model.swipePage(total: swipe.x, lastDelta: swipe.last, ended: ended)
        return true
    }

    /// One trackpad gesture over the island. Returns true when consumed.
    private func handlePull(down: CGFloat, began: Bool, ended: Bool, momentum: Bool, fromTop: CGFloat) -> Bool {
        let threshold: CGFloat = 44
        if model.isExpanded {
            // Only a push that starts on the header closes it: scrolling a page below stays a scroll.
            if began { pullTotal = 0; pushArmed = fromTop < model.geometry.notchHeight + 44 }
            guard pushArmed, !momentum else { return false }
            pullTotal = min(0, pullTotal + down)
            if pullTotal < -threshold {
                pushArmed = false
                model.setPull(0)
                model.collapse()
            } else {
                // The open island gives under the push and springs back if let go early.
                model.setPull(ended ? 0 : pullTotal / threshold)
            }
            return true
        }
        guard !momentum else { return true }
        if began { pullTotal = 0 }
        pullTotal = max(0, pullTotal + down)
        if pullTotal > threshold {
            pullTotal = 0
            model.setPull(0)
            model.expand(.click)
        } else {
            // The island stretches with the finger and springs back if let go early.
            model.setPull(ended ? 0 : pullTotal / threshold)
        }
        return true
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    /// Returns true when the event was consumed.
    private func handleLocal(_ type: NSEvent.EventType, keyCode: UInt16) -> Bool {
        switch type {
        case .mouseMoved: pointerMoved()
        case .leftMouseDragged: dragMoved()
        case .leftMouseDown:
            dragBaseline = NSPasteboard(name: .drag).changeCount
            // Interacting with a hover-opened island pins it open.
            model.clickJustPinned = false
            if model.isExpanded, model.source == .hover || model.source == .drag,
               hitRect.contains(NSEvent.mouseLocation) {
                model.clickJustPinned = true
                model.expand(.click)
            }
        case .leftMouseUp: dragEnded()
        case .keyDown where keyCode == 53 && model.isExpanded: // Escape
            model.collapse()
            return true
        default: break
        }
        return false
    }

    // MARK: Pointer behaviour

    private func setInteractive(_ interactive: Bool) {
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    private func pointerMoved() {
        guard !hiddenForFullScreen, !yieldingToGlance else { return }
        let inside = hitRect.contains(NSEvent.mouseLocation)
        setInteractive(inside)
        guard inside != model.isHovering else { return }
        model.setHovering(inside)
        islandLog.info("hover \(inside, privacy: .public) island=\(NSStringFromRect(self.islandRect), privacy: .public)")
        inside ? pointerEntered() : pointerExited()
    }

    private func pointerEntered() {
        collapseTask?.cancel()
        guard !model.isExpanded, settings.hoverToExpand else { return }
        hoverTask?.cancel()
        hoverTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(self.settings.hoverDelay))
            guard !Task.isCancelled, self.model.isHovering, !self.model.isExpanded else { return }
            self.model.expand(.hover)
            Haptics.tap(self.settings.haptics)
        }
    }

    private func pointerExited() {
        hoverTask?.cancel()
        guard model.isExpanded, model.source == .hover || model.source == .drag, settings.collapseOnExit else { return }
        scheduleCollapse()
    }

    private func scheduleCollapse() {
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.exitDelay)
            guard !Task.isCancelled, !self.model.isHovering, !self.isDragging else { return }
            self.model.collapse()
        }
    }

    private func clickedOutside() {
        // Global monitor: the click landed outside our panel.
        dragBaseline = NSPasteboard(name: .drag).changeCount
        if settings.shelfEnabled, !model.isScreenLocked, !hiddenForFullScreen, !yieldingToGlance { dropCatcher.show(over: dropZone) }
        if model.isExpanded { model.collapse() }
    }

    // MARK: File drags

    /// A drag session in any app writes to the shared drag pasteboard, so a
    /// changed changeCount during a mouse drag means "something is being
    /// dragged". The drop target itself filters for file URLs. No
    /// pasteboard *contents* are read here.
    private func dragMoved() {
        guard !hiddenForFullScreen, !yieldingToGlance, !model.isScreenLocked else { return }
        if !isDragging {
            guard NSPasteboard(name: .drag).changeCount != dragBaseline else { return }
            isDragging = true
            model.isFileDragActive = true
            islandLog.info("drag started")
        }
        guard settings.shelfEnabled else { return }
        let point = NSEvent.mouseLocation
        if settings.shakeToShelf, !model.isExpanded, detectShake(point.x) {
            model.expand(.drag, tab: .shelf)
            Haptics.tap(settings.haptics)
        }
        dropCatcher.move(to: dropZone)
        if dropZone.contains(point) {
            collapseTask?.cancel()
            setInteractive(true)
            if !model.isExpanded {
                model.expand(.drag, tab: .shelf)
                Haptics.tap(settings.haptics)
            }
        } else if model.isExpanded, model.source == .drag {
            setInteractive(false)
            scheduleCollapse()
        }
    }

    /// Shake = three quick left-right reversals of at least 25 pt within 0.7 s.
    private func detectShake(_ x: CGFloat) -> Bool {
        defer { lastDragX = x }
        guard let last = lastDragX else { return false }
        let dx = x - last
        guard abs(dx) > 4 else { return false }
        let direction: CGFloat = dx > 0 ? 1 : -1
        let now = ProcessInfo.processInfo.systemUptime
        if lastDragDirection != 0, direction != lastDragDirection, abs(dx) > 0 {
            shakeTurns.append(now)
        }
        lastDragDirection = direction
        shakeTurns.removeAll { now - $0 > 0.7 }
        if shakeTurns.count >= 3 {
            shakeTurns.removeAll()
            return true
        }
        return false
    }

    private func dragEnded() {
        if isDragging {
            Task { [weak self] in try? await Task.sleep(for: .milliseconds(600)); self?.dropCatcher.hide() }
        } else {
            dropCatcher.hide()
        }
        lastDragX = nil
        shakeTurns.removeAll()
        lastDragDirection = 0
        guard isDragging else { return }
        isDragging = false
        model.isFileDragActive = false
        dragBaseline = NSPasteboard(name: .drag).changeCount
        let point = NSEvent.mouseLocation
        let inside = hitRect.contains(point)
        model.setHovering(inside)
        setInteractive(inside)
        if model.isExpanded, model.source == .drag { scheduleCollapse() }
    }

    // MARK: Focus

    private func expansionChanged(_ expanded: Bool, source: IslandModel.Source) {
        if expanded {
            collapseTask?.cancel()
            if source == .click || source == .menu {
                panel.allowsKey = true
                panel.makeKey()
            }
        } else {
            hoverTask?.cancel()
            relinquishKey()
        }
        pointerMoved()
    }

    /// Re-ordering the panel without key status hands keyboard focus back to
    /// whatever app the user was in.
    private func relinquishKey() {
        guard panel.allowsKey else { return }
        panel.allowsKey = false
        if panel.isKeyWindow, isVisible {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }
}

/// Dev aid (`--bench-expand`): opens and closes the island a few times and
/// prints the longest frame gap of each opening to stdout. Never used in a normal launch.
@MainActor
enum ExpandBench {
    final class Ticker: NSObject {
        var last: CFTimeInterval = 0
        var worst: CFTimeInterval = 0
        var frames = 0
        var start: CFTimeInterval = 0
        var gaps: [String] = []
        @objc func tick(_ link: CADisplayLink) {
            let now = link.timestamp
            if last > 0 {
                let gap = now - last
                worst = max(worst, gap); frames += 1
                if gap > 0.025 { gaps.append(String(format: "%.0fms@%.0f", gap * 1000, (last - start) * 1000)) }
            }
            last = now
        }
    }

    static func run(model: IslandModel, view: NSView) async {
        try? await Task.sleep(for: .seconds(3))
        let ticker = Ticker()
        let link = view.displayLink(target: ticker, selector: #selector(Ticker.tick(_:)))
        link.add(to: .main, forMode: .common)
        for tab in [IslandTab.home, .music, .home, .calendar, .home, .notes, .home, .notes, .notes] {
            model.select(tab, animated: false)
            model.setHovering(true)   // a real pointer rests on the island before it opens
            try? await Task.sleep(for: .milliseconds(300))
            ticker.last = 0; ticker.worst = 0; ticker.frames = 0; ticker.gaps = []; ticker.start = CACurrentMediaTime()
            model.expand(.menu)
            try? await Task.sleep(for: .milliseconds(900))
            print(String(format: "bench open %@: worst %.1f ms, %d frames, gaps %@", tab.rawValue, ticker.worst * 1000, ticker.frames, ticker.gaps.joined(separator: " ")))
            ticker.last = 0; ticker.worst = 0; ticker.frames = 0; ticker.gaps = []; ticker.start = CACurrentMediaTime()
            model.collapse()
            model.setHovering(false)
            try? await Task.sleep(for: .milliseconds(700))
            print(String(format: "bench close: worst %.1f ms, gaps %@", ticker.worst * 1000, ticker.gaps.joined(separator: " ")))
        }
        link.invalidate()
        print("bench done")
        fflush(stdout)
    }
}
