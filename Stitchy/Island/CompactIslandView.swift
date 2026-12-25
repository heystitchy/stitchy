// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Live activity in the compact notch: the top activity's glyph on the left
/// of the notch, its value on the right, and a small hint of the next one.
struct CompactIslandView: View {
    let activities: [IslandActivity]
    let notchWidth: CGFloat
    @Environment(AppSettings.self) private var settings

    @Environment(IslandModel.self) private var model

    var body: some View {
        let primary = activities.first
        HStack(spacing: 0) {
            // Each slot reports its natural width; the island sizes itself to hug the wider one.
            Group {
                if let primary { ActivityGlyph(activity: primary, size: 18) }
            }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { model.setLiveSlot(leading: true, width: $0) }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The core stays empty, like the real hardware.
            Color.clear.frame(width: notchWidth - 20)
            Group {
                if let primary { ActivityValue(activity: primary, compact: true) }
            }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { model.setLiveSlot(leading: false, width: $0) }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, IslandGeometry.livePadding)
        .frame(maxHeight: .infinity)
    }
}

/// Leading glyph for an activity (artwork, progress ring or symbol).
struct ActivityGlyph: View {
    let activity: IslandActivity
    var size: CGFloat = 18
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        switch activity.kind {
        case .music:
            ArtworkView(image: nowPlaying.artwork, size: size + 2, radius: 5, placeholderIcon: nowPlaying.player?.icon)
        case .countdown(let timer):
            TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                ProgressRing(fraction: timer.fraction(at: context.date), color: activity.tint, lineWidth: 2.5)
                    .frame(width: size - 2, height: size - 2)
            }
        case .pomodoro(let pomodoro):
            TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                ProgressRing(fraction: pomodoro.timer.fraction(at: context.date), color: activity.tint, lineWidth: 2.5)
                    .frame(width: size - 2, height: size - 2)
            }
        case .download(let d):
            ZStack {
                if let f = d.fraction { ProgressRing(fraction: f, color: .accent, lineWidth: 2.5) }
                Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.accent)
            }
            .frame(width: size - 2, height: size - 2)
        case .weather:
            Image(systemName: activity.symbol).symbolRenderingMode(.multicolor).font(.system(size: size * 0.7))
        case .agent(let status, let agent, _):
            // The agent's mascot, acting out what it's doing (thinking or working).
            AgentMascot(agent: agent, state: MascotState(status: status)).frame(width: size + 4, height: size + 4)
        case .camera, .microphone:
            Circle().fill(activity.tint).frame(width: 8, height: 8)
                .overlay(Circle().fill(activity.tint.opacity(0.35)).frame(width: 14, height: 14))
        default:
            SymbolIcon(name: activity.symbol, size: size * 0.75)
                .font(.system(size: size * 0.65, weight: .semibold))
                .foregroundStyle(activity.tint)
        }
    }
}

/// Trailing value for an activity (time left, percent, visualizer).
struct ActivityValue: View {
    let activity: IslandActivity
    var compact = false
    @Environment(WeatherService.self) private var weather
    @Environment(NotificationMirror.self) private var mirror
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(AppSettings.self) private var settings
    @Environment(PrivacyGuard.self) private var privacy

    var body: some View {
        Group {
            switch activity.kind {
            case .music:
                EqualizerView(color: NSColor(nowPlaying.accent), animating: settings.animatedVisualizer && !settings.reduceMotion)
                    .frame(width: 18, height: 14)
            case .countdown(let timer):
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    Text(timer.phase == .finished ? "Done" : timer.remaining(at: context.date).clockString)
                        .opacity(timer.isPaused ? 0.55 : 1)
                }
            case .pomodoro(let p):
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    Text(p.timer.phase == .finished ? "Done" : p.timer.remaining(at: context.date).clockString)
                        .opacity(p.timer.isPaused ? 0.55 : 1)
                }
            case .stopwatch(let s):
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    Text(s.elapsed(at: context.date).clockStringFloor).opacity(s.isRunning ? 1 : 0.55)
                }
            case .download(let d):
                if let f = d.fraction { Text(f, format: .percent.precision(.fractionLength(0))) } else { Image(systemName: "ellipsis") }
            case .airDrop:
                Image(systemName: "ellipsis")
            case .keepAwake:
                Image(systemName: "infinity")
            case .agent(let status, _, let started):
                if compact {
                    // A pulsing dot and how long the agent has been working.
                    HStack(spacing: 5) {
                        LoadingRing(color: NSColor(Color.accent), animating: !settings.reduceMotion).frame(width: 11, height: 11)
                        TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                            Text(context.date.timeIntervalSince(started).clockStringFloor)
                        }
                    }
                } else {
                    Text(status).font(DS.caption).truncationMode(.middle)
                }
            case .micMuted:
                Text("Muted")
            case .focus:
                Text("Focus")
            case .call:
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    Text(mirror.callStarted.map { context.date.timeIntervalSince($0).clockStringFloor } ?? "Call")
                }
            case .weather:
                Text(weather.current.map { "\(Int($0.temperature.rounded()))°" } ?? "")
            case .camera:
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    Text(compact ? "Camera" : (privacy.cameraSince.map { context.date.timeIntervalSince($0).clockStringFloor } ?? ""))
                }
            case .microphone:
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    Text(privacy.microphoneSince.map { context.date.timeIntervalSince($0).clockStringFloor } ?? "Mic")
                }
            }
        }
        .font(DS.numerals(13))
        .foregroundStyle(activity.tint)
        .lineLimit(1)
    }
}

/// A small spinning arc for "working" states. Core Animation rotates it in
/// the render server; a SwiftUI repeatForever would redraw the island every frame.
struct LoadingRing: NSViewRepresentable {
    var color: NSColor
    var animating: Bool
    var lineWidth: CGFloat = 1.8

    final class RingView: NSView {
        let track = CAShapeLayer(), arc = CAShapeLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for l in [track, arc] { l.fillColor = nil; l.lineCap = .round; layer?.addSublayer(l) }
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
        override func layout() {
            super.layout()
            for l in [track, arc] {
                l.frame = bounds
                l.path = CGPath(ellipseIn: bounds.insetBy(dx: l.lineWidth / 2 + 0.5, dy: l.lineWidth / 2 + 0.5), transform: nil)
            }
            arc.strokeEnd = 0.28
        }
    }

    func makeNSView(context: Context) -> RingView { RingView() }

    func updateNSView(_ view: RingView, context: Context) {
        view.track.strokeColor = color.withAlphaComponent(0.25).cgColor
        view.arc.strokeColor = color.cgColor
        view.track.lineWidth = lineWidth
        view.arc.lineWidth = lineWidth
        let key = "spin"
        if animating, view.arc.animation(forKey: key) == nil {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi   // clockwise in AppKit's flipped-y layer space
            spin.duration = 0.9
            spin.repeatCount = .infinity
            view.arc.add(spin, forKey: key)
        } else if !animating {
            view.arc.removeAnimation(forKey: key)
        }
    }
}

/// A second or third live activity in its own small island beside the main
/// one: a mini notch in Notch style, a circle in Island style. It buds out of
/// the island on a liquid neck that stretches and snaps, then settles.
struct IslandBubble: View {
    let activity: IslandActivity
    let geometry: IslandGeometry
    /// +1 right of the island, -1 left of it.
    var side: CGFloat = 1
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var attached = true
    @State private var popped = false
    @State private var hovering = false

    static let gap: CGFloat = 6
    /// Snapshots never run the pop-in task: show the settled bubble.
    private var shown: Bool { popped || SnapshotRenderer.isRendering }
    /// A capsule as tall as the island and a little wider than tall.
    static func size(for g: IslandGeometry) -> CGSize {
        CGSize(width: (g.notchHeight * 1.18).rounded(), height: g.notchHeight)
    }

    /// Timers draw a ring; a small symbol sits inside it so you can tell which timer it is.
    private var ringSymbol: String? {
        switch activity.kind {
        case .countdown: "timer"
        case .pomodoro: "brain.head.profile"
        default: nil
        }
    }

    var body: some View {
        let size = Self.size(for: geometry)
        let isIsland = geometry.style == .island
        ZStack {
            Capsule().fill(.black)
            Capsule().strokeBorder(.white.opacity(0.13), lineWidth: 1)
            ZStack {
                if case .download(let d) = activity.kind {
                    // An arrow over a little filling bar.
                    VStack(spacing: size.height * 0.08) {
                        Image(systemName: "arrow.down").font(.system(size: size.height * 0.3, weight: .bold))
                        Capsule().fill(.white.opacity(0.25))
                            .overlay(alignment: .leading) { Capsule().fill(.white).scaleEffect(x: d.fraction ?? 0.3, anchor: .leading) }
                            .frame(width: size.height * 0.36, height: 2.5)
                    }
                    .foregroundStyle(.white)
                } else if case .music = activity.kind {
                    ActivityGlyph(activity: activity, size: size.height * 0.56)
                } else {
                    ActivityGlyph(activity: activity, size: size.height * (ringSymbol == nil ? 0.5 : 0.66))
                }
                if let ringSymbol {
                    Image(systemName: ringSymbol).font(.system(size: size.height * 0.24, weight: .bold))
                        .foregroundStyle(activity.tint)
                }
            }
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)
                .blur(radius: shown ? 0 : 2)
        }
        .frame(width: size.width, height: size.height)
        // The liquid neck back to the island; it thins to nothing once the bubble has budded off.
        .background(alignment: side > 0 ? .leading : .trailing) {
            LiquidNeck(neck: attached && !SnapshotRenderer.isRendering ? 0.62 : 0)
                .fill(.black)
                .frame(width: Self.gap + 12, height: size.height * (isIsland ? 0.8 : 0.9))
                .offset(x: -side * (Self.gap + 6), y: isIsland ? 0 : -size.height * 0.05)
                .opacity(attached && !SnapshotRenderer.isRendering ? 1 : 0)
        }
        .scaleEffect(hovering ? 1.07 : 1, anchor: isIsland ? .center : .top)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.spring(duration: 0.3, bounce: 0.4)) { hovering = h } }
        .onTapGesture { model.expand(.click, tab: activity.tab) }
        .task {
            guard !settings.reduceMotion else { attached = false; popped = true; return }
            withAnimation(.spring(duration: 0.4, bounce: 0.35).delay(0.08)) { popped = true }
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.spring(duration: 0.45, bounce: 0.3)) { attached = false }
        }
        .help(activity.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity.title)
        .accessibilityAddTraits(.isButton)
    }
}

/// A glance pill riding beside the closed island, as tall as it: the date on
/// the left, the weather on the right. A notch-style wing hangs from the top edge.
struct IslandWing: View {
    /// -1 left of the island (date), +1 right (weather).
    let side: CGFloat
    let geometry: IslandGeometry
    /// Space between the wing and the island's edge (more when a bubble sits there).
    var push: CGFloat = IslandWing.gap
    @Environment(WeatherService.self) private var weather
    @State private var width: CGFloat = 0

    static let gap: CGFloat = 5

    var body: some View {
        let h = geometry.notchHeight
        let isIsland = geometry.style == .island
        content
            .font(.system(size: min(13, h * 0.42), weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, h * 0.42)
            .frame(height: h)
            .background {
                let shape = UnevenRoundedRectangle(topLeadingRadius: isIsland ? h / 2 : 0, bottomLeadingRadius: h / 2,
                                                   bottomTrailingRadius: h / 2, topTrailingRadius: isIsland ? h / 2 : 0, style: .continuous)
                shape.fill(.black).overlay(shape.strokeBorder(.white.opacity(0.11), lineWidth: 1))
            }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            // Pinned to the island's edge on its side, then slid fully outside it.
            .offset(x: side * (width + push))
            .opacity(width > 0 ? 1 : 0)
    }

    @ViewBuilder private var content: some View {
        if side < 0 {
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
            }
        } else if let now = weather.current {
            HStack(spacing: 5) {
                Image(systemName: WeatherService.describe(now.code, isDay: now.isDay).symbol).symbolRenderingMode(.multicolor)
                Text("\(Int(now.temperature.rounded()))°")
            }
        }
    }
}

/// A gooey bridge between two blobs: full height at both ends, pinched in the
/// middle. `neck` is the waist as a fraction of the height (0 = snapped).
struct LiquidNeck: Shape {
    var neck: CGFloat

    var animatableData: CGFloat {
        get { neck }
        set { neck = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let mid = rect.midY, half = rect.height / 2, waist = half * max(0, neck)
        // At neck 0 the ends shrink too, so nothing is left hanging between the shapes.
        let end = half * min(1, max(0, neck) / 0.62)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: mid - end))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: mid - end), control: CGPoint(x: rect.midX, y: mid - waist))
        p.addLine(to: CGPoint(x: rect.maxX, y: mid + end))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: mid + end), control: CGPoint(x: rect.midX, y: mid + waist))
        p.closeSubpath()
        return p
    }
}

/// The Face ID-style card: a big glyph and a short status line.
struct AuthCardView: View {
    let card: AuthCard
    let geometry: IslandGeometry

    private var title: String {
        switch (card.kind, card.phase) {
        case (.touchID, .scanning): SystemAuth.hasTouchID ? "Touch ID" : "Password"
        case (.touchID, .success), (.unlock, .success): "Unlocked"
        case (.touchID, .failed): "Not unlocked"
        case (.unlock, _): "Unlocking"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Group {
                switch card.kind {
                case .touchID: TouchIDGlyph(phase: card.phase, size: 50)
                case .unlock: UnlockGlyph(opened: card.phase == .success)
                }
            }
            .frame(width: 88, height: 88)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(card.phase == .failed ? .red : .white.opacity(0.8))
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Notch style: keep the glyph below the physical notch area.
        .padding(.top, geometry.style == .notch ? geometry.notchHeight * 0.55 : 0)
        .animation(.spring(response: 0.36, dampingFraction: 0.7), value: card)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// A lock that springs open, with a green ring drawing around it.
struct UnlockGlyph: View {
    let opened: Bool
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 3)
            Circle()
                .trim(from: 0, to: opened ? 1 : 0)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: settings.reduceMotion ? 0 : 0.5), value: opened)
            Image(systemName: opened ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(opened ? Color.green : .white)
                .contentTransition(.symbolEffect(.replace.byLayer.upUp))
                .symbolEffect(.bounce, value: opened)
                .scaleEffect(opened ? 1.06 : 1)
                .animation(.spring(response: 0.38, dampingFraction: 0.55), value: opened)
        }
        .padding(4)
    }
}
