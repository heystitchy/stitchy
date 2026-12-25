// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The expanded island: a tab header and one feature page.
struct ExpandedIslandView: View {
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(ExtensionStore.self) private var extensions

    var body: some View {
        let geometry = model.geometry
        VStack(spacing: IslandGeometry.headerSpacing) {
            IslandHeader(showsTabs: geometry.showsTabBar)
                .frame(height: IslandGeometry.headerHeight)
                .zIndex(1)   // the More dropdown hangs over the page
            page
                .id(currentTab)
                // Doesn't run on opening: the page arrives with the island around it. A page whose
                // outermost view sets its own transition replaces this one.
                .transition(PageMove.transition)
                .offset(x: model.pageDrag)
                .opacity(1 - min(abs(model.pageDrag) / 260, 0.5))
                .environment(\.cascades, appeared)
                .frame(maxWidth: .infinity)
                // Lyrics / Up Next grow the island; the page must grow with it or the bottom stays empty.
                .frame(height: geometry.pageHeight(for: currentTab), alignment: .top)
        }
        .padding(.top, geometry.expandedTopPadding(for: currentTab))
        .padding(.horizontal, IslandGeometry.pagePadding)
        .padding(.bottom, IslandGeometry.bottomPadding)
        .frame(width: geometry.contentWidth(for: currentTab), alignment: .top)
        .foregroundStyle(.white)
        .onAppear {
            // Next run-loop turn, so only pages you switch to move in.
            Task { @MainActor in appeared = model.isExpanded }
        }
        // Pre-built while hovering: page moves wait until the island actually opens.
        .onChange(of: model.isExpanded) { _, open in appeared = open }
    }

    @State private var appeared = false

    private var visibleTabs: [IslandTab] {
        IslandTab.visible(settings: settings, hasExtensions: extensions.extensions.contains(where: \.enabled))
    }

    private var currentTab: IslandTab {
        if model.isScreenLocked { return .music }
        return visibleTabs.contains(model.tab) ? model.tab : .home
    }

    @ViewBuilder private var page: some View {
        if model.isScreenLocked {
            LockScreenPage()
        } else {
            unlockedPage
        }
    }

    @ViewBuilder private var unlockedPage: some View {
        switch currentTab {
        case .home: WidgetBoard()
        case .music: MusicView()
        case .timer: TimersView()
        case .weather: WeatherView()
        case .shelf: ShelfView()
        case .notes: PrivateGate { NotesView() }
        case .calendar: CalendarView()
        case .launcher: LauncherView()
        case .tools: ToolsView()
        case .agents: AgentsView()
        case .storage: StorageView()
        case .activity: ActivityView()
        case .extensions: ExtensionsTabView()
        }
    }
}

/// Top row inside the open island: page icons, battery and Settings.
struct IslandHeader: View {
    var showsTabs = true
    @Environment(IslandModel.self) private var model
    @Environment(BatteryMonitor.self) private var battery
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 0) {
            if showsTabs { IslandTabBar() }
            // Empty header space toggles the island closed (click-to-toggle).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.headerTapped() }
            // Right-hand controls: bare icons like the tabs, no capsule behind them.
            HStack(spacing: 6) {
            // A live call's controls, on every page.
            if settings.meetingControlsEnabled, !model.isScreenLocked { MeetingButtons() }
            if settings.batteryEnabled, battery.snapshot.hasBattery {
                BatteryGauge(percent: battery.snapshot.percent, charging: battery.snapshot.isCharging)
                .fixedSize()
                .padding(.horizontal, 6)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Battery \(battery.snapshot.percent) percent, \(battery.snapshot.statusText)")
            }
            if model.tab == .home, !model.isScreenLocked {
                if model.editingWidgets {
                    Button { withAnimation(settings.morphAnimation) { model.editingWidgets = false } } label: {
                        Text("Done").font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                            .padding(.horizontal, 13).frame(height: 28)
                            .background(Capsule().fill(Color.accent)).contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                } else {
                    HeaderIcon(symbol: "square.grid.2x2", help: "Edit Widgets") {
                        withAnimation(settings.morphAnimation) { model.editingWidgets = true }
                    }
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            if !model.isScreenLocked {
                HeaderIcon(symbol: "gearshape.fill", help: "Stitchy Settings") {
                    model.collapse()
                    model.openSettings()
                }
            }
            }
            .frame(height: IslandGeometry.tabBarHeight)
        }
        .animation(.easeOut(duration: 0.18), value: model.tab)
    }
}

/// The page icons: a few soft grey circles, the open one brighter; the other pages sit in a "More" circle.
struct IslandTabBar: View {
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(ActivityFeed.self) private var feed
    @Environment(ExtensionStore.self) private var extensions
    @Namespace private var selection
    @State private var shown = false
    @State private var moreOpen = false

    var body: some View {
        let all = IslandTab.visible(settings: settings, hasExtensions: extensions.extensions.contains(where: \.enabled))
        // Four pinned pages; an open page from the More menu shows beside them until you leave it.
        let inBar = all.filter { IslandTab.pinned.contains($0) || $0 == model.tab }
        let more = all.filter { !inBar.contains($0) }
        HStack(spacing: 7) {
            ForEach(inBar) { tab in
                TabButton(tab: tab, isSelected: model.tab == tab, badge: tab == .activity && feed.unread > 0, namespace: selection) {
                    model.select(tab)
                }
            }
            if !more.isEmpty {
                Button { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { moreOpen.toggle() } } label: {
                    // Bare dots, no circle: it's a menu, not a page.
                    Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(moreOpen ? 1 : 0.6))
                        .rotationEffect(.degrees(moreOpen ? 90 : 0))
                        .frame(width: 24, height: 28).contentShape(Rectangle())
                        .overlay(alignment: .topTrailing) {
                            if more.contains(.activity), feed.unread > 0 { Circle().fill(.red).frame(width: 6, height: 6) }
                        }
                }
                .buttonStyle(.plainHit)
                .help("More pages").accessibilityLabel("More pages")
                .overlay(alignment: .topLeading) {
                    if moreOpen {
                        MoreMenu(tabs: more, current: model.tab, unread: feed.unread > 0) { tab in
                            withAnimation(.spring(duration: 0.3, bounce: 0.2)) { moreOpen = false }
                            model.select(tab)
                        }
                        .fixedSize()
                        .offset(x: -6, y: 34)
                        .transition(.asymmetric(
                            insertion: .modifier(active: MenuBloom(progress: 0), identity: MenuBloom(progress: 1)),
                            removal: .modifier(active: MenuBloom(progress: 0), identity: MenuBloom(progress: 1))
                                .animation(.easeIn(duration: 0.14))))
                    }
                }
            }
        }
        .frame(height: IslandGeometry.tabBarHeight)
        .animation(.spring(duration: 0.38, bounce: 0.22), value: model.tab)
        .onAppear { shown = model.isExpanded }
        .onChange(of: model.isExpanded) { _, open in shown = open; if !open { moreOpen = false } }
        .onChange(of: model.tab) { _, _ in moreOpen = false }
    }
}

/// The More pages dropdown: a dark rounded panel whose rows drop in one after another.
/// An Apple-style menu on Liquid Glass: icon, title and a check on the open page; the
/// blue highlight glides from row to row under the pointer.
private struct MoreMenu: View {
    let tabs: [IslandTab]
    let current: IslandTab
    let unread: Bool
    let pick: (IslandTab) -> Void
    @State private var appeared = false
    @State private var hovered: IslandTab?
    @Namespace private var highlight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element) { i, tab in
                Button { pick(tab) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                            .opacity(tab == current ? 1 : 0).frame(width: 12)
                        Image(systemName: tab.symbol).symbolVariant(.fill).font(.system(size: 12, weight: .medium)).frame(width: 16)
                        Text(tab.title).font(.system(size: 13))
                        Spacer(minLength: 16)
                        if tab == .activity, unread { Circle().fill(.red).frame(width: 6, height: 6) }
                    }
                    .foregroundStyle(.white.opacity(hovered == tab ? 1 : 0.88))
                    .padding(.horizontal, 8).frame(width: 196, height: 26)
                    .background {
                        if hovered == tab {
                            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.18))
                                .matchedGeometryEffect(id: "highlight", in: highlight)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plainHit)
                .onHover { on in withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) { hovered = on ? tab : (hovered == tab ? nil : hovered) } }
                // Rows drop in one after another as the menu unfolds.
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : -6)
                .animation(.spring(response: 0.34, dampingFraction: 0.78).delay(0.03 + Double(i) * 0.022), value: appeared)
            }
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.35)))
        .modifier(GlassPanel(radius: 12))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
        .onAppear { appeared = true }
    }
}

/// The menu unfolding from the dots: from a small, soft, faded speck to full size, with a springy overshoot.
private struct MenuBloom: ViewModifier {
    let progress: Double
    func body(content: Content) -> some View {
        content
            .scaleEffect(0.4 + 0.6 * progress, anchor: .topLeading)
            .opacity(progress)
            .blur(radius: (1 - progress) * 6)
    }
}

/// A drawn battery: percentage, then a rounded outline filled to the level; green while
/// charging (with a bolt), red when low, white otherwise.
struct BatteryGauge: View {
    let percent: Int
    let charging: Bool

    private var fill: Color { charging ? .green : percent <= 20 ? .red : .white }

    var body: some View {
        HStack(spacing: 6) {
            Text("\(percent)%")
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .contentTransition(.numericText(value: Double(percent)))
            HStack(spacing: 1.5) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 1.2)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(fill)
                        .frame(width: max(2.5, 20 * CGFloat(min(max(percent, 0), 100)) / 100))
                        .padding(2.5)
                }
                .frame(width: 27, height: 13)
                .overlay {
                    if charging {
                        Image(systemName: "bolt.fill").font(.system(size: 8, weight: .black)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 1)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Capsule().fill(.white.opacity(0.4)).frame(width: 1.8, height: 4.5)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: percent)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: charging)
    }
}

extension IslandTab {
    /// Always in the header; the rest are under More.
    static let pinned: [IslandTab] = [.home, .launcher, .shelf, .timer]

    /// Tabs shown for the current settings.
    @MainActor static func visible(settings: AppSettings, hasExtensions: Bool) -> [IslandTab] {
        allCases.filter { tab in
            switch tab {
            case .home, .activity, .calendar, .weather, .agents, .storage: true
            case .music: settings.musicEnabled
            case .timer: settings.timerEnabled
            case .shelf: settings.shelfEnabled || settings.clipboardEnabled
            case .notes: settings.notesEnabled
            case .launcher: settings.launcherEnabled
            case .tools: settings.toolsEnabled
            case .extensions: hasExtensions
            }
        }
    }
}

/// The island's surface: solid black, or Dynamic Glass (black at the top
/// melting into frosted glass below; `fullGlass` frosts the whole surface).
struct IslandSurface: View {
    let glass: Bool
    var fullGlass = false
    var cornerRadius: CGFloat = 0

    var body: some View {
        if glass, fullGlass, !SnapshotRenderer.isRendering, #available(macOS 26, *) {
            // Liquid Glass: black where it meets the notch, melting into real glass toward the bottom.
            // The glass gets the island's corner radius so it bends light along the real edge (the "liquid" lensing).
            LiquidGlassView(cornerRadius: cornerRadius)
                // About three-quarters black, thinning out so the bottom quarter is clear glass with its lensing and highlights.
                .overlay(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5),
                                                .init(color: .black.opacity(0.7), location: 0.65), .init(color: .black.opacity(0.25), location: 0.8),
                                                .init(color: .clear, location: 1)],
                                        startPoint: .top, endPoint: .bottom))
                // A lit rim along the sides and bottom, brightest at the bottom where the light catches.
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.clear, .white.opacity(0.12), .white.opacity(0.45)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: 1)
                    .blendMode(.plusLighter))
        } else if glass, !SnapshotRenderer.isRendering {
            ZStack {
                BehindWindowBlur()
                LinearGradient(stops: fullGlass
                               ? [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.55), location: 1)]
                               // Solid where it meets the notch, clearing toward the bottom so the wallpaper glows through.
                               // Solid only for the notch band, so the header's glass has the blurred
                               // wallpaper behind it to bend and catch light from.
                               : [.init(color: .black, location: 0), .init(color: .black, location: 0.07),
                                  .init(color: .black.opacity(0.55), location: 0.22), .init(color: .black.opacity(0.3), location: 0.6),
                                  .init(color: .black.opacity(0.18), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        } else {
            Color.black
        }
    }
}

/// Apple's Liquid Glass over whatever is behind the window: clear style, so the wallpaper bends through.
@available(macOS 26, *)
struct LiquidGlassView: NSViewRepresentable {
    var cornerRadius: CGFloat
    func makeNSView(context: Context) -> NSGlassEffectView {
        let v = NSGlassEffectView()
        v.style = .clear
        v.appearance = NSAppearance(named: .darkAqua)
        v.cornerRadius = cornerRadius
        return v
    }
    func updateNSView(_ nsView: NSGlassEffectView, context: Context) { nsView.cornerRadius = cornerRadius }
}

/// Frosted blur of whatever is behind the window (the desktop and other apps).
struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// A bare header action, drawn like the tab icons.
/// One header button: a white icon in a soft grey circle; the open page's circle is brighter.
private struct TabCircle: View {
    let symbol: String
    let selected: Bool
    let hovering: Bool
    var bounces = 0

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .symbolVariant(.fill)
            .symbolEffect(.bounce, value: bounces)
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
            .frame(width: 28, height: 28)
            .background(Circle().fill(.white.opacity(selected ? 0.24 : hovering ? 0.16 : 0.1)))
            .scaleEffect(hovering ? 1.08 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: hovering)
            .animation(.spring(duration: 0.3, bounce: 0.35), value: selected)
            .contentShape(Circle())
    }
}

private struct HeaderIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            TabCircle(symbol: symbol, selected: false, hovering: hovering)
        }
        .buttonStyle(.plainHit)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct TabButton: View {
    let tab: IslandTab
    let isSelected: Bool
    let badge: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false
    @State private var bounces = 0

    var body: some View {
        Button(action: action) {
            TabCircle(symbol: tab.symbol, selected: isSelected, hovering: hovering, bounces: bounces)
                .overlay(alignment: .topTrailing) {
                    if badge { Circle().fill(.red).frame(width: 6, height: 6) }
                }
        }
        .buttonStyle(.plainHit)
        .onHover { hovering = $0 }
        .onChange(of: isSelected) { _, selected in if selected { bounces += 1 } }
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Page switchers ("Timers · Stopwatch · Focus"): plain words, the chosen one bright
/// with a short blue bar under it that slides between options. Same language as the tab icons.
struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 14) {
            ForEach(options, id: \.0) { value, title in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = value }
                } label: {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(height: 22)
                        .foregroundStyle(.white.opacity(selection == value ? 1 : 0.45))
                        .overlay(alignment: .bottom) {
                            if selection == value {
                                Capsule().fill(Color.accent).frame(width: 14, height: 2.5)
                                    .shadow(color: Color.accent, radius: 3)
                                    .matchedGeometryEffect(id: "segment", in: ns)
                                    .offset(y: 3)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plainHit)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
    }
}

struct PrivateGate<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(PrivateLock.self) private var lock
    @State private var result: SystemAuth.Phase?

    var body: some View {
        if lock.isLocked || result == .success {
            VStack(spacing: 10) {
                TouchIDGlyph(phase: lock.isUnlocking ? .scanning : result, size: 40)
                    .frame(width: 64, height: 64)
                Text(lock.isUnlocking ? (SystemAuth.hasTouchID ? "Touch the sensor" : "Enter your password") : "Private")
                    .font(.system(size: 14, weight: .semibold))
                    .contentTransition(.opacity)
                if !lock.isUnlocking {
                    PillButton(title: "Unlock", symbol: SystemAuth.hasTouchID ? "touchid" : "lock.open.fill",
                               tint: .white, prominent: true) {
                        Task { await unlock() }
                    }
                }
                if let error = lock.lastError, !lock.isUnlocking {
                    Text(error).font(.system(size: 10)).foregroundStyle(.red.opacity(0.85)).lineLimit(2).multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Interaction.spring, value: lock.isUnlocking)
        } else {
            content
        }
    }

    private func unlock() async {
        result = nil
        await lock.unlock()
        result = lock.isLocked ? .failed : .success
        // Let the check mark land before revealing the content.
        if result == .success { try? await Task.sleep(for: .milliseconds(550)) }
        withAnimation(Interaction.spring) { result = nil }
    }
}

/// What the island may show while the Mac is locked: Now Playing (with
/// lyrics) and the time. No notes, clipboard, files, launcher or settings.
struct LockScreenPage: View {
    @Environment(NowPlayingService.self) private var music

    var body: some View {
        if music.track != nil {
            LockScreenNowPlaying()
        } else {
            clock
        }
    }

    private var clock: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 4) {
                Image(systemName: "lock.fill").foregroundStyle(Color.secondaryText)
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                Text("Unlock to use Stitchy").font(.system(size: 11)).foregroundStyle(Color.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Animated Touch ID glyph: rings ripple out from the fingerprint and a
/// highlight sweeps up it while macOS asks for Touch ID, then it morphs to
/// a check or a cross. macOS reports no sensor events, so "scanning" covers
/// the whole system prompt.
struct TouchIDGlyph: View {
    let phase: SystemAuth.Phase?
    var size: CGFloat = 40
    @State private var animate = false
    @State private var shake: CGFloat = 0

    /// Apple's Touch ID symbol (it may only stand for Touch ID, which is what this is);
    /// a lock on Macs without a Touch ID sensor.
    private static var idleSymbol: String { SystemAuth.hasTouchID ? "touchid" : "lock.fill" }

    private var look: (symbol: String, tint: Color) {
        switch phase {
        case .success: ("checkmark.circle.fill", .green)
        case .failed: ("xmark.circle.fill", .red)
        default: (Self.idleSymbol, .white.opacity(phase == .scanning ? 0.35 : 0.85))
        }
    }

    var body: some View {
        let scanning = phase == .scanning
        ZStack {
            if scanning {
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .stroke(Color.accent.opacity(0.45), lineWidth: 1.5)
                        .scaleEffect(animate ? 1.5 : 0.8)
                        .opacity(animate ? 0 : 0.9)
                        .animation(.easeOut(duration: 1.5).repeatForever(autoreverses: false).delay(Double(i) * 0.75), value: animate)
                }
            }
            // Green ring that draws itself around the check.
            Circle()
                .trim(from: 0, to: phase == .success ? 1 : 0)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: size * 1.38, height: size * 1.38)
                .opacity(phase == .success ? 1 : 0)
                .animation(.easeOut(duration: 0.5), value: phase)

            Image(systemName: look.symbol)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(look.tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: phase == .success)
                .overlay {
                    if scanning {
                        // The fingerprint fills from the bottom up, like a finger being read.
                        Image(systemName: Self.idleSymbol)
                            .font(.system(size: size, weight: .regular))
                            .foregroundStyle(Color.accent)
                            .mask(alignment: .bottom) {
                                Rectangle().frame(height: animate ? size * 1.2 : 0)
                                    .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: animate)
                            }
                            .allowsHitTesting(false)
                    }
                }
                .scaleEffect(scanning ? (animate ? 1.04 : 0.98) : phase == .success ? 1.06 : 1)
                .animation(scanning ? .easeInOut(duration: 1.1).repeatForever(autoreverses: true) : .spring(response: 0.4, dampingFraction: 0.6), value: animate)
                .offset(x: shake)
        }
        .frame(width: size * 1.6, height: size * 1.6)
        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: phase)
        .onAppear { animate = true }
        .onChange(of: phase) { _, new in
            guard new == .failed else { return }
            // A quick side-to-side shake, like a rejected password.
            withAnimation(.spring(response: 0.08, dampingFraction: 0.2)) { shake = 9 }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(90))
                withAnimation(.spring(response: 0.35, dampingFraction: 0.3)) { shake = 0 }
            }
        }
        .accessibilityLabel(phase == .scanning ? "Waiting for Touch ID" : phase == .success ? "Unlocked" : phase == .failed ? "Not unlocked" : "Touch ID")
    }
}

/// Lock screen Now Playing: the cover's colours fill the background, a big
/// clock sits behind the cover's subject (depth, via Vision), synced lyrics
/// and Up Next beside it. Read-only data; controls only play/skip.
struct LockScreenNowPlaying: View {
    @Environment(NowPlayingService.self) private var music
    @Environment(LyricsService.self) private var lyrics
    @Environment(QueueService.self) private var queue
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack {
            backdrop
            HStack(alignment: .top, spacing: DS.Space.m) {
                DepthArtwork(image: music.artwork, size: 136)
                VStack(alignment: .leading, spacing: 0) {
                    Text(music.track?.title ?? "").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(music.track.map { $0.artist.isEmpty ? $0.album : $0.artist } ?? "")
                        .font(DS.body).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    lyricLines.padding(.top, DS.Space.s)
                    Spacer(minLength: 4)
                    upNext
                    transport.padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(DS.Space.s)
        }
        .foregroundStyle(.white)
        .task(id: music.track?.id) {
            if settings.lyricsEnabled, let t = music.track {
                await lyrics.load(title: t.title, artist: t.artist, album: t.album, duration: t.duration, embedded: music.embeddedLyrics)
            }
            await queue.refresh(player: music.player, shuffle: music.shuffle)
        }
    }

    /// The cover, blurred and darkened, fills the page.
    private var backdrop: some View {
        GeometryReader { geo in
            Group {
                if let art = music.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 36).saturation(1.3)
                        .overlay(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                } else {
                    music.accent.opacity(0.25)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous))
        }
    }

    /// Current line large, next line dimmed; updates with playback.
    private var lyricLines: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: music.isPlaying ? 0.25 : 3600)) { context in
            let (current, next) = Self.lines(lyrics.state, at: music.elapsed(at: context.date))
            VStack(alignment: .leading, spacing: 2) {
                Text(current ?? "♪").font(.system(size: 13, weight: .bold)).lineLimit(2)
                    .id(current).transition(.push(from: .bottom).combined(with: .opacity))
                if let next { Text(next).font(DS.caption).foregroundStyle(.white.opacity(0.5)).lineLimit(1) }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.9), value: current)
        }
    }

    nonisolated static func lines(_ state: LyricsService.State, at time: TimeInterval?) -> (String?, String?) {
        guard case .synced(let lines) = state, let time, let i = LyricsService.index(in: lines, at: time + 0.2) else { return (nil, nil) }
        let next = lines[(i + 1)...].first { !$0.text.isEmpty }?.text
        return (lines[i].text.isEmpty ? nil : lines[i].text, next)
    }

    @ViewBuilder private var upNext: some View {
        if let item = queue.items.first {
            HStack(spacing: 4) {
                Text("UP NEXT").font(DS.label).tracking(0.8).foregroundStyle(.white.opacity(0.5))
                Text("\(item.title) · \(item.artist)").font(DS.caption).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
        }
    }

    private var transport: some View {
        HStack(spacing: DS.Space.m) {
            button("backward.fill", 12) { music.previous() }
            button(music.isPlaying ? "pause.fill" : "play.fill", 15) { music.playPause() }
            button("forward.fill", 12) { music.next() }
        }
        .disabled(!music.controlsEnabled)
    }

    private func button(_ symbol: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .bold)).frame(width: 26, height: 22)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Cover art with a big clock behind its subject. Vision finds the subject
/// once per cover (on this Mac); without one, the clock just sits on top.
struct DepthArtwork: View {
    let image: NSImage?
    let size: CGFloat
    @State private var cutout: NSImage?

    /// "4:04" or "16:04" by the user's locale, without AM/PM or a leading zero.
    static func clock(_ date: Date, locale: Locale = .current) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("jmm")
        f.amSymbol = ""
        f.pmSymbol = ""
        return f.string(from: date).trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ArtworkView(image: image, size: size, radius: size * 0.12)
            TimelineView(.everyMinute) { context in
                Text(Self.clock(context.date))
                    .font(DS.numerals(size * 0.3, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 6)
                    .padding(.top, size * 0.06)
            }
            if let cutout {
                Image(nsImage: cutout).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
        .task(id: image.map { ObjectIdentifier($0) }) {
            cutout = nil
            guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let result = await Task.detached(priority: .utility) { (try? CaptureService.subjectCutout(cg)).map(UncheckedBox.init) }.value
            withAnimation(.easeOut(duration: 0.4)) { cutout = result.map { NSImage(cgImage: $0.value, size: .zero) } }
        }
    }
}
