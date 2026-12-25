// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Observation
import SwiftUI

enum IslandTab: String, CaseIterable, Identifiable, Sendable {
    case home, music, timer, weather, shelf, notes, calendar, tools, launcher, agents, storage, activity, extensions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .music: "Music"
        case .timer: "Timers"
        case .weather: "Weather"
        case .shelf: "Shelf"
        case .notes: "Notes"
        case .calendar: "Calendar"
        case .tools: "Tools"
        case .launcher: "Launcher"
        case .agents: "AI"
        case .storage: "Storage"
        case .activity: "Activity"
        case .extensions: "Extensions"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .music: "music.note"
        case .timer: "timer"
        case .weather: "cloud.sun.fill"
        case .shelf: "tray.full.fill"
        case .notes: "note.text"
        case .calendar: "calendar"
        case .tools: "wrench.and.screwdriver.fill"
        case .launcher: "magnifyingglass"
        case .agents: "sparkles"
        case .storage: "internaldrive.fill"
        case .activity: "bell.fill"
        case .extensions: "puzzlepiece.extension.fill"
        }
    }

    /// Height of the tab's content area. The island animates between these.
    var contentHeight: CGFloat {
        switch self {
        case .home: CGFloat(WidgetBoard.rows) * WidgetBoard.rowHeight + CGFloat(WidgetBoard.rows - 1) * WidgetBoard.gap
        case .music: 182
        case .timer: 176
        case .weather: 214
        case .shelf: 212
        case .notes: 212
        case .calendar: 168
        case .tools: 212
        case .launcher: 244   // search bar, two rows of icons (or ~3 results) and the key hints
        case .agents: 212
        case .storage: 222
        case .activity: 206
        case .extensions: 190
        }
    }
}

/// Geometry of the attached notch. All values in points.
///
/// The island hangs from the top edge of the display like a MacBook notch:
/// square top edge with small concave "shoulders" that blend into the
/// screen edge, and rounded bottom corners. Resting width/height come from
/// Settings; the height defaults to the menu bar height so it reads as a
/// real notch.
struct IslandGeometry: Equatable {
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var expandedWidth: CGFloat
    var style: IslandStyle = .notch
    /// Extra content height (enlarged lyrics).
    var extraHeight: CGFloat = 0
    /// The tabs beside the page title in the open island (hidden on the lock screen).
    var showsTabBar = true
    /// Width of the widest live-activity slot's content (measured by CompactIslandView),
    /// so a live island hugs what it shows instead of being a fixed long bar.
    var liveSlot: CGFloat = 20
    /// Width of the panel window on this display. Nothing may be wider: content outside the
    /// window still lays out but gets no clicks (Home's tab bar went dead on a 1204 pt screen).
    var maxWidth: CGFloat = IslandGeometry.panel.width
    /// Board cells Home's widgets cover (columns × rows, Minis make thirds and halves):
    /// the open Home island hugs them instead of showing empty board.
    var homeSpan = CGSize(width: CGFloat(WidgetBoard.columns), height: CGFloat(WidgetBoard.rows))
    /// Home is being edited: the whole board and the widget gallery show.
    var editingHome = false
    /// The alert or HUD showing is a slim pill (IslandPill), this much wider than the island on each side.
    var pillSide: CGFloat?

    static let headerHeight: CGFloat = 30
    /// The tab row, in the header beside the page title.
    static let tabBarHeight: CGFloat = 30
    static let headerSpacing: CGFloat = 10
    /// Concave shoulder radius where the island meets the top edge.
    static let shoulder: CGFloat = 8
    static let expandedShoulder: CGFloat = 14
    static let bottomPadding: CGFloat = 18
    /// Space between the island's sides and its page.
    static let pagePadding: CGFloat = 18

    /// The panel is a fixed transparent canvas big enough for the largest
    /// state plus its shadow; only the island itself receives mouse events.
    static let panel = CGSize(width: 1240, height: 800)
    /// The widget editor: the board, a little smaller, over the gallery.
    static let galleryHeight: CGFloat = 272
    static let editorGap: CGFloat = 14
    /// Home's widget board is wider than the other pages, like a long Dynamic Island.
    static let homeExtraWidth: CGFloat = 600
    static let lyricStrip: CGFloat = 22

    /// Notch style adds the concave shoulders; the floating island has none.
    private var sideInset: CGFloat { style == .notch ? Self.shoulder : 0 }
    var compact: CGSize { CGSize(width: notchWidth + 2 * sideInset, height: notchHeight) }
    var compactHover: CGSize { CGSize(width: compact.width + 12, height: notchHeight + 4) }
    /// Edge padding of the live slots (CompactIslandView).
    static let livePadding: CGFloat = 12
    /// Breathing room between a slot's content and the empty core.
    static let liveGap: CGFloat = 6
    /// The empty middle of a live island; slot content may tuck 10 pt into it on each side.
    var liveCore: CGFloat { notchWidth - 20 }
    /// Live activities sit on both sides of the core, like the Dynamic Island, each slot
    /// as wide as its content. Symmetric, so the core stays centred.
    var compactLive: CGSize {
        CGSize(width: liveCore + 2 * (sideInset + Self.livePadding + Self.liveGap + liveSlot), height: notchHeight)
    }
    /// The tall card. Under a real notch its content sits below the camera.
    var alert: CGSize { pill ?? CGSize(width: max(compact.width + 170, 360), height: style == .island ? Self.alertCard : notchHeight + 62) }
    static let alertCard: CGFloat = 76
    private var pill: CGSize? { pillSide.map { CGSize(width: compact.width + 2 * $0, height: notchHeight) } }
    var hud: CGSize { pill ?? compact }

    /// Notch style: the header sits just under the notch on every page, so the tab bar never
    /// jumps between rows (and never morphs across the camera) when switching pages.
    func expandedTopPadding(for tab: IslandTab) -> CGFloat {
        style == .notch ? notchHeight + 2 : max(6, (notchHeight - Self.headerHeight) / 2)
    }

    func expandedHeight(for tab: IslandTab) -> CGFloat {
        expandedTopPadding(for: tab) + Self.headerHeight + Self.headerSpacing + pageHeight(for: tab) + Self.bottomPadding
    }

    /// The page area's height: Home fits its widgets, the rest are fixed.
    func pageHeight(for tab: IslandTab) -> CGFloat {
        switch tab {
        case .home where editingHome: homeBoardHeight * editorScale + Self.editorGap + Self.galleryHeight
        case .home: WidgetBoard.span(homeSpan.height * CGFloat(WidgetSize.subRows), unit: WidgetBoard.unitHeight)
        case .music: tab.contentHeight + extraHeight
        default: tab.contentHeight
        }
    }

    /// Home's full board width; its cells keep this size however few columns are used.
    var homeBoardWidth: CGFloat { min(expandedWidth + Self.homeExtraWidth, maxWidth - 2 * Self.expandedShoulder - 24) }
    /// The whole board without the island's padding, at full size.
    var homeBoardInner: CGFloat { homeBoardWidth - 2 * Self.pagePadding }
    var homeBoardHeight: CGFloat { WidgetBoard.span(CGFloat(WidgetBoard.rows * WidgetSize.subRows), unit: WidgetBoard.unitHeight) }
    var homeColumnWidth: CGFloat { WidgetBoard.span(CGFloat(WidgetSize.subColumns), unit: homeUnitWidth) }
    /// How much smaller the board is drawn in the editor, so it fills the editor's width exactly.
    var editorScale: CGFloat { editingHome ? (contentWidth(for: .home) - 2 * Self.pagePadding) / homeBoardInner : 1 }
    /// Width of one board sub-cell (a third of a column).
    var homeUnitWidth: CGFloat {
        let n = CGFloat(WidgetBoard.columns * WidgetSize.subColumns)
        return (homeBoardWidth - 2 * Self.pagePadding - WidgetBoard.gap * (n - 1)) / n
    }

    func contentWidth(for tab: IslandTab) -> CGFloat {
        guard tab == .home else { return min(expandedWidth, maxWidth - 2 * Self.expandedShoulder - 24) }
        if editingHome { return max(homeBoardWidth * 0.8, min(expandedWidth, homeBoardWidth)) }
        // Never narrower than the other pages, so the header always fits.
        let used = WidgetBoard.span(homeSpan.width * CGFloat(WidgetSize.subColumns), unit: homeUnitWidth) + 2 * Self.pagePadding
        return min(max(used, min(expandedWidth, homeBoardWidth)), homeBoardWidth)
    }

    func expanded(for tab: IslandTab) -> CGSize {
        CGSize(width: contentWidth(for: tab) + 2 * Self.expandedShoulder, height: expandedHeight(for: tab))
    }

    enum Mode: Equatable { case compact, hover, live, liveLyrics, alert, hud, auth, expanded }

    /// Face ID-style card for Touch ID prompts and unlocking: a rounded square
    /// hanging from the top edge (notch) or floating (island).
    var authCard: CGSize {
        style == .island ? CGSize(width: 150, height: 150) : CGSize(width: 156, height: notchHeight + 118)
    }

    func size(_ mode: Mode, tab: IslandTab) -> CGSize {
        switch mode {
        case .compact: compact
        case .hover: compactHover
        case .live: compactLive
        case .liveLyrics: CGSize(width: max(compactLive.width, compact.width + 96), height: notchHeight + Self.lyricStrip)
        case .alert: alert
        case .hud: hud
        case .auth: authCard
        case .expanded: expanded(for: tab)
        }
    }

    func shoulder(_ mode: Mode) -> CGFloat {
        guard style == .notch else { return 0 }
        return mode == .expanded || mode == .auth ? Self.expandedShoulder : Self.shoulder
    }

    func bottomRadius(_ mode: Mode) -> CGFloat {
        switch mode {
        case .expanded: 42   // iOS 26 / 18 Pro Max-style continuous corners
        case .auth: style == .island ? 46 : 40
        case .alert where pillSide != nil: style == .island ? notchHeight / 2 : min(notchHeight * 0.42, 14)
        case .alert: style == .island ? Self.alertCard / 2 : 32
        case .liveLyrics: style == .island ? (notchHeight + Self.lyricStrip) / 2 : 18
        default: style == .island ? notchHeight / 2 : min(notchHeight * 0.42, 14)
        }
    }

    /// Notch: flat top. Island: fully rounded pill / card.
    func topRadius(_ mode: Mode) -> CGFloat {
        guard style == .island else { return 0 }
        return mode == .expanded ? 42 : mode == .auth ? 46 : bottomRadius(mode)
    }
}

/// UI state of the island: compact, showing a live alert or HUD, or expanded.
@MainActor @Observable
final class IslandModel {
    enum Source { case hover, click, drag, menu }

    private(set) var isExpanded = false
    private(set) var source: Source = .hover
    private(set) var tab: IslandTab = .home
    private(set) var alert: ActivityEvent?
    private(set) var hud: HUDEvent?
    /// Touch ID prompt or unlock in progress (shown as the Face ID-style card).
    private(set) var authCard: AuthCard?
    @ObservationIgnored private var authTask: Task<Void, Never>?
    var isHovering = false
    /// A trackpad gesture in progress: 0...1 pulling the closed island open, -1...0 pushing the open one shut.
    private(set) var pull: CGFloat = 0

    func setPull(_ value: CGFloat) {
        guard value != pull else { return }
        withAnimation(value == 0 ? .spring(response: 0.38, dampingFraction: 0.55) : .interactiveSpring(response: 0.18)) { pull = value }
    }
    var isFileDragActive = false
    var isDropTargeted = false
    /// Height of the menu bar on the island's screen; the default notch height.
    var menuBarHeight: CGFloat = 32
    /// The panel window's width on the current display (set by IslandWindowController).
    var panelWidth: CGFloat = IslandGeometry.panel.width
    /// The Mac is locked: only the lock-screen page may be shown.
    var isScreenLocked = false
    /// Music page shows the enlarged lyrics view.
    var lyricsExpanded = false
    /// Music page shows the Up Next queue.
    var queueExpanded = false
    /// Measured content widths of the live island's leading and trailing slots.
    private(set) var liveSlots: (leading: CGFloat, trailing: CGFloat) = (20, 20)
    /// Home shows the widget editor.
    var editingWidgets = false
    /// Cells Home's widgets cover; set by the board (see IslandGeometry.homeSpan).
    var homeSpan = CGSize(width: CGFloat(WidgetBoard.columns), height: CGFloat(WidgetBoard.rows))
    /// Incremented to ask the launcher to focus its search field.
    var focusSearchToken = 0
    /// Text sent by the "Translate with Stitchy" Service; Tools › Translate consumes it.
    var translateRequest: String?

    /// Set when a mouse-down pins a hover-opened island, so the same click's
    /// mouse-up on the header doesn't immediately close it again.
    @ObservationIgnored var clickJustPinned = false
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var onExpansionChange: ((Bool, Source) -> Void)?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var alertTask: Task<Void, Never>?
    @ObservationIgnored private var hudTask: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
    }

    var geometry: IslandGeometry {
        let auto: CGFloat = settings.style == .island ? 36 : max(menuBarHeight, 24)
        let h = settings.notchHeight > 0 ? settings.notchHeight : auto
        let w = settings.style == .island ? settings.islandWidth : settings.notchWidth
        return IslandGeometry(notchWidth: w, notchHeight: h, expandedWidth: settings.expandedWidth, style: settings.style,
                              extraHeight: lyricsExpanded || queueExpanded ? 150 : 0, showsTabBar: !isScreenLocked,
                              liveSlot: max(liveSlots.leading, liveSlots.trailing, 14), maxWidth: panelWidth,
                              homeSpan: homeSpan, editingHome: editingWidgets,
                              pillSide: alert != nil ? alert?.pillView?.side : hud?.pillView.side)
    }

    func mode(hasLiveActivity: Bool, lyricStrip: Bool = false) -> IslandGeometry.Mode {
        if isExpanded { return .expanded }
        if authCard != nil { return .auth }
        if alert != nil { return .alert }
        if hud != nil { return .hud }
        if hasLiveActivity { return lyricStrip ? .liveLyrics : .live }
        return isHovering ? .hover : .compact
    }

    func expand(_ source: Source, tab: IslandTab? = nil) {
        if let tab { select(tab, animated: isExpanded) }
        if isExpanded {
            // Upgrading a hover/drag expansion to a pinned one.
            if source == .click || source == .menu {
                islandLog.info("pin source=\(String(describing: source), privacy: .public)")
                self.source = source
                onExpansionChange?(true, source)
            }
            return
        }
        self.source = source
        islandLog.info("expand source=\(String(describing: source), privacy: .public) tab=\(self.tab.rawValue, privacy: .public)")
        alertTask?.cancel()
        hudTask?.cancel()
        withAnimation(settings.expandAnimation) {
            isExpanded = true
            alert = nil
            hud = nil
        }
        onExpansionChange?(true, source)
    }

    func collapse() {
        guard isExpanded else { return }
        islandLog.info("collapse")
        withAnimation(settings.collapseAnimation) {
            isExpanded = false
            isDropTargeted = false
            lyricsExpanded = false
            queueExpanded = false
            editingWidgets = false
        }
        onExpansionChange?(false, source)
    }

    /// After a drop the island behaves as if opened by hover, so it closes
    /// when the pointer leaves.
    func convertToHover() {
        if source == .drag { source = .hover }
    }

    /// Which way the next page comes from: 1 from the right, -1 from the left.
    private(set) var pageDirection: CGFloat = 1
    /// How far a two-finger swipe has pulled the open page sideways.
    private(set) var pageDrag: CGFloat = 0
    /// The pages in the order they're shown, for swiping between them.
    @ObservationIgnored var pageOrder: () -> [IslandTab] = { IslandTab.allCases }

    /// The page beside the open one, or nil at either end.
    func neighbour(_ step: Int) -> IslandTab? {
        let pages = pageOrder()
        guard step != 0, let i = pages.firstIndex(of: tab), pages.indices.contains(i + step) else { return nil }
        return pages[i + step]
    }

    /// A two-finger swipe: the page follows the fingers, then the next one takes over or it springs back.
    func swipePage(total: CGFloat, lastDelta: CGFloat, ended: Bool) {
        guard ended else {
            withAnimation(.interactiveSpring(response: 0.15)) {
                pageDrag = PageSwipe.offset(total, canMove: neighbour(total < 0 ? 1 : -1) != nil)
            }
            return
        }
        let next = neighbour(PageSwipe.step(total, lastDelta: lastDelta))
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { pageDrag = 0 }
        if let next { select(next) }
    }

    func select(_ tab: IslandTab, animated: Bool = true) {
        guard tab != self.tab else { return }
        let pages = pageOrder()
        pageDirection = (pages.firstIndex(of: tab) ?? 0) >= (pages.firstIndex(of: self.tab) ?? 0) ? 1 : -1
        if animated {
            withAnimation(settings.expandAnimation) { self.tab = tab; editingWidgets = false }
        } else {
            self.tab = tab
            editingWidgets = false
        }
    }

    /// Opens the launcher pinned, with its search field focused.
    func openLauncher() {
        expand(.menu, tab: .launcher)
        focusSearchToken += 1
    }

    /// Click on empty header space: closes a pinned island (click-to-toggle).
    func headerTapped() {
        if clickJustPinned {
            clickJustPinned = false
            return
        }
        collapse()
    }

    func handleCompactClick() {
        if let alert {
            if let onClick = alert.onClick { dismissAlert(); onClick() } else { expand(.click, tab: alert.tab) }
        } else if settings.clickToExpand {
            expand(.click)
        }
    }

    /// Shows a transient live alert while the island is compact.
    func present(_ event: ActivityEvent) {
        guard !isExpanded else { return }
        islandLog.info("alert \(event.title, privacy: .public)")
        alertTask?.cancel()
        withAnimation(settings.expandAnimation) { alert = event }
        let id = event.id
        alertTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(event.alertDuration))
            guard !Task.isCancelled else { return }
            self?.dismissAlert(id)
        }
    }

    func dismissAlert(_ id: UUID? = nil) {
        guard let alert, id == nil || alert.id == id else { return }
        withAnimation(settings.collapseAnimation) { self.alert = nil }
    }

    /// Shows a compact system indicator (volume, mute, output).
    /// Repeated changes update it in place and extend its lifetime.
    func showHUD(_ event: HUDEvent, hold: TimeInterval? = 1.6) {
        guard !isExpanded, alert == nil else { return }
        islandLog.info("hud \(event.title, privacy: .public) level=\(event.level ?? -1, privacy: .public)")
        hudTask?.cancel()
        if hud == nil || hud?.pillView.side != event.pillView.side {
            withAnimation(settings.expandAnimation) { hud = event }
        } else {
            hud = event
        }
        guard let hold else { return }  // held until replaced
        hudTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled, let self else { return }
            withAnimation(self.settings.collapseAnimation) { self.hud = nil }
        }
    }

    /// Touch ID: the card grows while macOS shows its prompt, then shows the
    /// result. Expanded pages (the private gate) draw their own glyph instead.
    func showAuth(_ phase: SystemAuth.Phase) {
        guard !isExpanded else { return }
        switch phase {
        case .scanning:
            presentAuth(AuthCard(kind: .touchID, phase: .scanning), hold: nil)
        case .success, .failed:
            guard authCard?.kind == .touchID else { return }   // a cancel never pops a new card
            presentAuth(AuthCard(kind: .touchID, phase: phase), hold: phase == .success ? 1.1 : 1.3)
        }
    }

    /// The Mac unlocked: a lock springs open in the card. macOS doesn't say
    /// whether Touch ID or the password was used, only that it unlocked.
    func showUnlocked() {
        guard !isExpanded else { return }
        presentAuth(AuthCard(kind: .unlock, phase: .scanning), hold: nil)
        authTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.presentAuth(AuthCard(kind: .unlock, phase: .success), hold: 1.15)
        }
    }

    private func presentAuth(_ card: AuthCard, hold: TimeInterval?) {
        if authCard?.kind != card.kind || hold == nil { authTask?.cancel() }
        withAnimation(authCard == nil ? .spring(response: 0.48, dampingFraction: 0.74) : .spring(response: 0.36, dampingFraction: 0.68)) {
            authCard = card
            alert = nil
            hud = nil
        }
        guard let hold else { return }
        authTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { self.authCard = nil }
        }
    }

    func setHovering(_ hovering: Bool) {
        guard hovering != isHovering else { return }
        withAnimation(settings.morphAnimation) { isHovering = hovering }
    }

    /// A live slot's content changed width (new activity, "9:59" to "10:00"):
    /// the island springs to hug it. Whole points, so sub-pixel text jitter never moves it.
    func setLiveSlot(leading: Bool, width: CGFloat) {
        let w = width.rounded(.up)
        guard w != (leading ? liveSlots.leading : liveSlots.trailing) else { return }
        withAnimation(settings.morphAnimation) {
            if leading { liveSlots.leading = w } else { liveSlots.trailing = w }
        }
    }
}

struct AuthCard: Equatable {
    enum Kind: Equatable { case touchID, unlock }
    var kind: Kind
    var phase: SystemAuth.Phase
}

/// A compact system indicator.
struct HUDEvent: Equatable {
    var symbol: String
    var tint: Color = .white
    var title: String
    /// 0...1 level bar, or nil to show the title.
    var level: Double?
    /// The level is a battery's: the title replaces the symbol and the bar becomes a battery (charging).
    var battery = false

    @MainActor var pillView: IslandPill {
        guard let level else { return IslandPill(symbol: symbol, tint: tint, trailing: .word(title)) }
        return battery ? IslandPill(symbol: symbol, label: title, tint: tint, trailing: .battery(Int((level * 100).rounded())))
            : IslandPill(symbol: symbol, tint: tint, trailing: .level(level))
    }
}
