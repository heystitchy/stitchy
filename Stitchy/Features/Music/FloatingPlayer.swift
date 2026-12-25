// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// What the floating player shows, shared by its window and its view.
@MainActor @Observable
final class FloatingPlayerState {
    var large: Bool
    /// The page open beside the player.
    var drawer: LockScreenState.Panel?
    /// The screen corner the player is parked near. It stays put there while the player changes size.
    var right = true
    var top = false
    /// Which way the last skip went, so covers slide the same way.
    var forward = true
    /// How far a two-finger swipe has pulled the cover.
    var pull: CGFloat = 0
    @ObservationIgnored var drag: (_ ended: Bool) -> Void = { _ in }
    @ObservationIgnored var resize: (Bool, LockScreenState.Panel?) -> Void = { _, _ in }

    init(large: Bool = false, drawer: LockScreenState.Panel? = nil) { (self.large, self.drawer) = (large, drawer) }
}

/// The player moves inside one window that never changes size: resizing a window mid-animation makes its content jump.
/// Mini sits in the middle; Player unfolds up or down from it, and pages unfold left or right. The rest is clear.
enum FloatingPlayerLayout {
    static let mini = CGSize(width: 324, height: 84), player = CGSize(width: 324, height: 486)
    static let drawer: CGFloat = 280
    /// Clear space in the window around the player, for its shadow.
    static let margin: CGFloat = 28
    static let window = CGSize(width: player.width + 2 * (drawer + margin), height: 2 * (player.height + margin) - mini.height)

    static func size(large: Bool, drawer: Bool) -> CGSize {
        large ? CGSize(width: player.width + (drawer ? self.drawer : 0), height: player.height) : mini
    }

    /// Where the player is in its window, y up. `right` and `top` are the edges that stay put.
    static func card(large: Bool, drawer: Bool, right: Bool, top: Bool) -> CGRect {
        let size = size(large: large, drawer: drawer)
        let x = (window.width - player.width) / 2, y = (window.height - mini.height) / 2
        return CGRect(x: drawer && right ? x - self.drawer : x, y: top ? y + mini.height - size.height : y, width: size.width, height: size.height)
    }

    /// How far to move a card so all of it is on screen.
    static func nudge(_ card: CGRect, into screen: CGRect) -> CGSize {
        CGSize(width: max(min(card.minX, screen.maxX - card.width), screen.minX) - card.minX,
               height: max(min(card.minY, screen.maxY - card.height), screen.minY) - card.minY)
    }
}

/// Floating Player: a small always-on-top music window you can drag anywhere.
/// Mini is a strip; Player is the cover with controls, and lyrics, the queue or the artist unfold beside it.
@MainActor
final class FloatingPlayerController {
    private(set) var panel: FloatingPlayerPanel?
    private let services: AppServices
    let state = FloatingPlayerState(large: UserDefaults.standard.bool(forKey: "floatingPlayerLarge"))
    /// Where the pointer holds the window while dragging it.
    private var grip: CGPoint?
    private var monitors: [Any] = []

    init(services: AppServices) { self.services = services }

    var isOpen: Bool { panel?.isVisible == true }

    func toggle() { isOpen ? close() : open() }

    func open() {
        if panel == nil {
            let p = FloatingPlayerPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                                        backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isMovableByWindowBackground = false   // the view moves it, so drags on the bars stay theirs
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false   // drawn by the view: a window shadow lags behind while the player changes shape
            p.hidesOnDeactivate = false
            p.acceptsMouseMovedEvents = true
            p.isReleasedWhenClosed = false
            p.onSwipe = { [weak self] in self?.swipe(total: $0, last: $1, ended: $2) }
            state.drag = { [weak self] in self?.drag(ended: $0) }
            state.resize = { [weak self] in self?.resize(large: $0, drawer: $1) }
            let host = NSHostingController(rootView: AnyView(FloatingPlayerView(state: state) { [weak self] in self?.close() }
                .stitchyEnvironment(services)))
            host.sizingOptions = []
            p.contentViewController = host
            p.setContentSize(FloatingPlayerLayout.window)
            if let screen = NSScreen.main?.visibleFrame { (state.right, state.top) = (true, false); place(p, at: CGPoint(x: screen.maxX - 24 - FloatingPlayerLayout.mini.width, y: screen.minY + 24)) }
            if let saved = UserDefaults.standard.string(forKey: Self.place) {
                let origin = NSPointFromString(saved)
                let card = CGRect(origin: origin, size: FloatingPlayerLayout.mini)
                if let screen = NSScreen.screens.first(where: { $0.frame.intersects(card) })?.visibleFrame {
                    state.top = card.midY > screen.midY
                    place(p, at: origin)
                    let nudge = FloatingPlayerLayout.nudge(self.card(in: p), into: screen)
                    p.setFrameOrigin(CGPoint(x: p.frame.minX + nudge.width, y: p.frame.minY + nudge.height))
                }
            }
            panel = p
        }
        panel?.orderFrontRegardless()
        follow(NSEvent.mouseLocation)
        guard monitors.isEmpty else { return }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in MainActor.assumeIsolated { self?.follow(NSEvent.mouseLocation) } },
                    NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
                        MainActor.assumeIsolated { self?.follow(NSEvent.mouseLocation) }
                        return event
                    }].compactMap { $0 }
    }

    /// The window is larger than the player, so it takes the mouse only while the pointer is on the player.
    func follow(_ mouse: CGPoint) {
        guard let panel, grip == nil else { return }
        let ignores = !card(in: panel).contains(mouse)
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    func close() {
        if state.drawer != nil { resize(large: state.large, drawer: nil) }
        panel?.orderOut(nil)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private static let place = "floatingPlayerPlace"

    /// Puts the mini player's bottom-left corner at `origin`; every size is laid out around it.
    private func place(_ panel: NSPanel, at origin: CGPoint) {
        let mini = FloatingPlayerLayout.card(large: false, drawer: false, right: false, top: false)
        panel.setFrameOrigin(CGPoint(x: origin.x - mini.minX, y: origin.y - mini.minY))
    }

    /// The visible player on screen.
    private func card(in panel: NSPanel, large: Bool? = nil, drawer: Bool? = nil) -> CGRect {
        FloatingPlayerLayout.card(large: large ?? state.large, drawer: drawer ?? (state.drawer != nil), right: state.right, top: state.top)
            .offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
    }

    private func savePlace(windowOrigin: CGPoint) {
        let mini = FloatingPlayerLayout.card(large: false, drawer: false, right: false, top: false)
        UserDefaults.standard.set(NSStringFromPoint(CGPoint(x: windowOrigin.x + mini.minX, y: windowOrigin.y + mini.minY)), forKey: Self.place)
    }

    private func drag(ended: Bool) {
        guard let panel else { return }
        guard !ended else { grip = nil; savePlace(windowOrigin: panel.frame.origin); return }
        let mouse = NSEvent.mouseLocation
        let held = grip ?? CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        grip = held
        panel.setFrameOrigin(CGPoint(x: mouse.x - held.x, y: mouse.y - held.y))
    }

    /// The player changes shape inside its window. The window itself only slides, when the new shape would leave the screen.
    private func resize(large: Bool, drawer: LockScreenState.Panel?) {
        guard let panel else { return }
        let now = card(in: panel), middle = CGPoint(x: now.midX, y: now.midY)
        guard let screen = (NSScreen.screens.first { $0.frame.contains(middle) } ?? panel.screen ?? .main)?.visibleFrame else { return }
        // Neither changes what is on screen now: a closed page has no side, and Mini is the same for both edges.
        if state.drawer == nil { state.right = now.midX > screen.midX }
        if !state.large { state.top = now.midY > screen.midY }
        let nudge = FloatingPlayerLayout.nudge(card(in: panel, large: large, drawer: drawer != nil), into: screen)
        let origin = CGPoint(x: panel.frame.minX + nudge.width, y: panel.frame.minY + nudge.height)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if nudge != .zero {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = still ? 0 : 0.35
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(CGRect(origin: origin, size: panel.frame.size), display: true)
            }
        }
        withAnimation(still ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.88)) {
            (state.large, state.drawer) = (large, drawer)
        }
        follow(NSEvent.mouseLocation)
        savePlace(windowOrigin: origin)
        UserDefaults.standard.set(large, forKey: "floatingPlayerLarge")
    }

    /// Two fingers sideways: the cover follows, then the next song takes over or it springs back.
    private func swipe(total: CGFloat, last: CGFloat, ended: Bool) {
        let music = services.nowPlaying
        let canSkip = music.track != nil && music.controlsEnabled
        guard ended else { state.pull = PageSwipe.offset(total, canMove: canSkip) * 0.5; return }
        let step = canSkip ? PageSwipe.step(total, lastDelta: last) : 0
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { state.pull = 0 }
        guard step != 0 else { return }
        state.forward = step > 0
        if step > 0 { music.next() } else { music.previous() }
    }
}

/// Reports two-finger sideways swipes; everything else scrolls as usual.
final class FloatingPlayerPanel: NSPanel {
    var onSwipe: (CGFloat, CGFloat, Bool) -> Void = { _, _, _ in }
    private var x: CGFloat = 0, y: CGFloat = 0, last: CGFloat = 0
    private var sideways: Bool?

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .scrollWheel, event.hasPreciseScrollingDeltas else { return super.sendEvent(event) }
        if !event.momentumPhase.isEmpty { if sideways != true { super.sendEvent(event) }; return }
        if event.phase.contains(.began) { (x, y, last, sideways) = (0, 0, 0, nil) }
        let right = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        x += right
        y += event.scrollingDeltaY
        if sideways == nil, abs(x) + abs(y) > 8 { sideways = abs(x) > abs(y) * 1.5 }
        guard sideways == true else { return super.sendEvent(event) }
        let ended = event.phase.contains(.ended) || event.phase.contains(.cancelled)
        if !ended { last = right }
        onSwipe(x, last, ended)
    }
}

struct FloatingPlayerView: View {
    let state: FloatingPlayerState
    var onClose: () -> Void
    @Environment(NowPlayingService.self) private var music
    @Environment(LyricsService.self) private var lyrics
    @Environment(QueueService.self) private var queue
    @Environment(AppVolumeMixer.self) private var mixer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var large: Bool { state.large }

    var body: some View {
        let size = FloatingPlayerLayout.size(large: large, drawer: state.drawer != nil)
        let own = FloatingPlayerLayout.size(large: large, drawer: false)
        let shape = RoundedRectangle(cornerRadius: large ? 30 : 24, style: .continuous)
        let side: Alignment = state.right ? .trailing : .leading
        let card = FloatingPlayerLayout.card(large: large, drawer: state.drawer != nil, right: state.right, top: state.top)
        ZStack(alignment: side) {
            // Pages wait at their place beside the player; the growing edge uncovers them.
            if let drawer = state.drawer {
                page(drawer).offset(x: state.right ? -own.width : own.width).transition(.opacity)
            }
            ZStack(alignment: .topLeading) {
                cover
                if large { player.transition(.opacity) } else { mini.transition(.opacity) }
            }
            .frame(width: own.width, height: own.height, alignment: .topLeading)
            .overlay(alignment: .topLeading) { if hovering { chrome.transition(.opacity) } }
        }
        .frame(width: size.width, height: size.height, alignment: side)
        .background(alignment: side) { backdrop }
        .clipShape(shape)
        .overlay(SpecularRim(shape: shape))
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { _ in state.drag(false) }.onEnded { _ in state.drag(true) })
        .onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } }
        .foregroundStyle(.white)
        .background(shape.fill(.black.opacity(0.5)).blur(radius: 12).offset(y: 7))
        .position(x: card.midX, y: FloatingPlayerLayout.window.height - card.midY)   // y up to y down
        .frame(width: FloatingPlayerLayout.window.width, height: FloatingPlayerLayout.window.height)
        .environment(\.colorScheme, .dark)
        .task(id: music.track?.id) { if !SnapshotRenderer.isRendering { await music.refreshExtras() } }
    }

    // MARK: Cover and colour

    /// The cover fills its edge of the player and melts into its own colours: down in Player, sideways in Mini.
    private var cover: some View {
        let side = large ? FloatingPlayerLayout.player.width : FloatingPlayerLayout.mini.height
        return ZStack {
            ArtworkView(image: music.artwork, size: side, radius: 0)
                .id(music.artwork.map { ObjectIdentifier($0) })
                .transition(reduceMotion ? .opacity : .push(from: state.forward ? .trailing : .leading))
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.9), value: music.artwork.map { ObjectIdentifier($0) })
        .frame(width: side, height: side)
        .clipped()
        .offset(x: state.pull)
        .saturation(music.isPlaying ? 1 : 0.65)
        .brightness(music.isPlaying ? 0 : -0.06)
        .animation(.easeInOut(duration: 0.35), value: music.isPlaying)
        .mask(LinearGradient(stops: [.init(color: .black, location: large ? 0.5 : 0.62), .init(color: .clear, location: 1)],
                             startPoint: large ? .top : .leading, endPoint: large ? .bottom : .trailing))
        .accessibilityHidden(true)
    }

    private var tint: Color {
        guard let c = NSColor(music.accent).usingColorSpace(.sRGB) else { return Color(white: 0.16) }
        return Color(hue: c.hueComponent, saturation: min(c.saturationComponent, 0.7), brightness: 0.28)
    }

    /// Always drawn at full size, so its colours stay still while the player opens and closes over them.
    private var backdrop: some View {
        let full = FloatingPlayerLayout.size(large: true, drawer: true)
        return ZStack {
            tint
            if let art = music.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: full.width, height: full.height).clipped()
                    .blur(radius: 45, opaque: true).opacity(0.4)
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.42)], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: full.width, height: full.height)
        .animation(.easeInOut(duration: 0.6), value: music.track?.id)
    }

    // MARK: Sizes

    private var mini: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 7) {
                VStack(alignment: .leading, spacing: 1) {
                    title(14)
                    Text(artist).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                FloatingScrubber(height: 4, showsTimes: false)
            }
            HStack(spacing: 0) {
                glyph("backward.fill", 14, box: 32, help: "Previous") { skip(false) }
                playPause(23, box: 38)
                glyph("forward.fill", 14, box: 32, help: "Next") { skip(true) }
            }
            .disabled(!canControl)
        }
        .padding(.leading, FloatingPlayerLayout.mini.height + 4)
        .padding(.trailing, 10)
        .frame(width: FloatingPlayerLayout.mini.width, height: FloatingPlayerLayout.mini.height)
    }

    private var player: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    title(20)
                    Button { open(.artist) } label: {
                        HStack(spacing: 3) {
                            Text(artist).font(.system(size: 15, weight: .medium)).lineLimit(1)
                            if hasArtist { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).opacity(0.6) }
                        }
                        .foregroundStyle(.white.opacity(0.7))
                    }
                    .buttonStyle(PressableStyle()).disabled(!hasArtist).help("About the artist")
                }
                Spacer(minLength: 0)
                if music.isPlaying { EqualizerView(color: .white, animating: true).frame(width: 16, height: 12).padding(.bottom, 4) }
            }
            .shadow(color: .black.opacity(0.3), radius: 6)
            FloatingScrubber(height: 6, showsTimes: true)
            HStack(spacing: 26) {
                glyph("backward.fill", 24, box: 52, help: "Previous") { skip(false) }
                playPause(38, box: 56)
                glyph("forward.fill", 24, box: 52, help: "Next") { skip(true) }
            }
            .disabled(!canControl)
            HStack(spacing: 9) {
                Image(systemName: "speaker.fill")
                ThinBar(value: music.volume ?? 0) { music.setVolume($0) }.disabled(music.volume == nil)
                Image(systemName: "speaker.wave.3.fill")
            }
            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            .opacity(music.volume == nil ? 0.4 : 1)
            HStack(spacing: 4) {
                tab(.lyrics, "quote.bubble", help: "Lyrics")
                Spacer(minLength: 0)
                outputs
                Spacer(minLength: 0)
                tab(.queue, "list.bullet", help: "Playing Next")
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
    }

    /// Close and size, over the cover while the pointer is on the player.
    private var chrome: some View {
        HStack(spacing: 6) {
            chromeButton("xmark", help: "Close Floating Player", action: onClose)
            if large { Spacer() }
            chromeButton(large ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", help: large ? "Mini size" : "Player size") {
                state.resize(!large, nil)
            }
        }
        .padding(large ? 12 : 0)
        .frame(width: large ? nil : FloatingPlayerLayout.mini.height, height: large ? nil : FloatingPlayerLayout.mini.height)
        .background { if !large { Color.black.opacity(0.35).mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .leading, endPoint: .trailing)) } }
    }

    // MARK: Beside the player

    private func page(_ drawer: LockScreenState.Panel) -> some View {
        let size = CGSize(width: FloatingPlayerLayout.drawer, height: FloatingPlayerLayout.player.height)
        return Group {
            switch drawer {
            case .lyrics: LockScreenLyrics(size: size, inset: 20)
            case .queue: LockScreenQueue(size: size, inset: 20)
            case .artist: LockScreenArtist(size: size, inset: 20)
            }
        }
        .id(drawer).transition(.opacity)
        .background(.black.opacity(0.2))
        .task(id: "\(drawer)\(music.track?.id ?? "")") {
            guard !SnapshotRenderer.isRendering, let t = music.track else { return }
            if drawer == .lyrics { await lyrics.load(title: t.title, artist: t.artist, album: t.album, duration: t.duration, embedded: music.embeddedLyrics) }
            if drawer == .queue { await queue.refresh(player: music.player, shuffle: music.shuffle) }
        }
    }

    private func open(_ drawer: LockScreenState.Panel) { state.resize(true, state.drawer == drawer ? nil : drawer) }

    private func tab(_ drawer: LockScreenState.Panel, _ symbol: String, help: String) -> some View {
        let on = state.drawer == drawer
        return Button { open(drawer) } label: {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(on ? 1 : 0.65))
                .frame(width: 34, height: 28).background(Capsule().fill(.white.opacity(on ? 0.2 : 0))).contentShape(Capsule())
        }
        .buttonStyle(PressableStyle()).help(help).accessibilityLabel(help).accessibilityAddTraits(on ? .isSelected : [])
        .disabled(music.track == nil)
    }

    /// Where the Mac plays sound; pick another speaker.
    @ViewBuilder private var outputs: some View {
        let label = HStack(spacing: 5) {
            Image(systemName: "hifispeaker.fill").font(.system(size: 10))
            Text(mixer.outputs.first { $0.id == mixer.currentOutput }?.name ?? "Sound Output").font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
        }
        if SnapshotRenderer.isRendering {
            label.foregroundStyle(.white.opacity(0.65))
        } else {
            Menu {
                ForEach(mixer.outputs) { output in
                    Toggle(output.name, isOn: Binding(get: { output.id == mixer.currentOutput }, set: { _ in mixer.selectOutput(output) }))
                }
            } label: { label }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .foregroundStyle(.white.opacity(0.65))
                .help("Sound output")
                .task { mixer.refreshOutputs() }
        }
    }

    // MARK: Pieces

    private var canControl: Bool { music.track != nil && music.controlsEnabled }
    private var hasArtist: Bool { !(music.track?.artist.isEmpty ?? true) }
    private var artist: String { music.track.map { $0.artist.isEmpty ? $0.album : $0.artist } ?? "Play something in Music or Spotify" }

    private func skip(_ forward: Bool) {
        state.forward = forward
        if forward { music.next() } else { music.previous() }
    }

    private func title(_ size: CGFloat) -> some View {
        Text(music.track?.title ?? "Nothing Playing").font(.system(size: size, weight: .bold)).lineLimit(1)
            .contentTransition(.opacity).animation(.easeInOut(duration: 0.3), value: music.track?.id)
    }

    private func playPause(_ size: CGFloat, box: CGFloat) -> some View {
        glyph(music.isPlaying ? "pause.fill" : "play.fill", size, box: box, help: music.isPlaying ? "Pause" : "Play") { music.playPause() }
            .contentTransition(.symbolEffect(.replace))
    }

    private func glyph(_ symbol: String, _ size: CGFloat, box: CGFloat, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: box, height: box * 0.9).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle()).help(help).accessibilityLabel(help)
    }

    private func chromeButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: 26, height: 26)
                .background(Circle().fill(.black.opacity(0.45))).contentShape(Circle())
        }
        .buttonStyle(PressableStyle()).help(help).accessibilityLabel(help)
    }
}

/// Progress you can drag to seek; it thickens under the pointer.
private struct FloatingScrubber: View {
    let height: CGFloat
    let showsTimes: Bool
    @Environment(NowPlayingService.self) private var music
    @State private var drag: Double?
    @State private var hovering = false

    var body: some View {
        let duration = music.track?.duration ?? 0
        TimelineView(.periodic(from: .timelineAnchor, by: music.isPlaying && drag == nil ? 0.5 : 3600)) { context in
            let elapsed = drag ?? music.elapsed(at: context.date) ?? 0
            VStack(spacing: 4) {
                GeometryReader { g in
                    let f = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
                    Capsule().fill(.white.opacity(0.22))
                        .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: g.size.width * f) }
                        .clipShape(Capsule())
                        .frame(height: hovering || drag != nil ? height * 1.6 : height)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                guard duration > 0, music.controlsEnabled else { return }
                                drag = min(max(v.location.x / g.size.width, 0), 1) * duration
                            }
                            .onEnded { _ in if let d = drag { music.seek(to: d) }; drag = nil })
                }
                .frame(height: height * 2)
                .onHover { hovering = $0 }
                .animation(Interaction.spring, value: hovering)
                if showsTimes {
                    HStack {
                        Text(elapsed.clockStringFloor)
                        Spacer()
                        Text(duration > 0 ? "-" + max(duration - elapsed, 0).clockString : "")
                    }
                    .font(DS.numerals(11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .accessibilityElement().accessibilityLabel("Playback position")
    }
}
