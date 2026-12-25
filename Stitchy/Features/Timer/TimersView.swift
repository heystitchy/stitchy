// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Timers page: a "New timer" well, running timers, stopwatch and Focus.
struct TimersView: View {
    enum Mode: Hashable { case timers, stopwatch, focus }
    @State private var mode: Mode

    init(mode: Mode = .timers) { _mode = State(initialValue: mode) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IconTabs(tabs: [.init(value: .timers, title: "Timers", symbol: "timer"),
                            .init(value: .stopwatch, title: "Stopwatch", symbol: "stopwatch.fill"),
                            .init(value: .focus, title: "Focus", symbol: "brain.head.profile")], selection: $mode)
            Group {
                switch mode {
                case .timers: CountdownsView()
                case .stopwatch: StopwatchView()
                case .focus: FocusView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.blurReplace)
        }
    }
}

/// Apple Clock-style round button: tinted fill, coloured label, inner ring.
struct ClockButton: View {
    var title: String
    var tint: Color
    var size: CGFloat = 54
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size * 0.24, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Circle().fill(tint.opacity(0.22)))
                .overlay(Circle().strokeBorder(.black, lineWidth: 2).padding(2.5))
                .overlay(Circle().strokeBorder(tint.opacity(0.22), lineWidth: 1).padding(4.5))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title)
    }
}

/// A wide pill for a timer page's main action (filled) or the one beside it.
struct ClockPill: View {
    var title: String
    var symbol: String
    var fill: Color = .white.opacity(0.11)
    var label: Color = .white
    var action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity).frame(height: 32)
                .foregroundStyle(label)
                .background(Capsule().fill(fill).brightness(hovering && isEnabled ? 0.06 : 0))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(Interaction.spring) { hovering = h } }
    }
}

/// Light, monospaced digits, like Clock.
func clockDigits(_ text: String, size: CGFloat) -> some View {
    Text(text)
        .font(.system(size: size, weight: .light).monospacedDigit())
        .contentTransition(.numericText(countsDown: true))
}

/// New-timer dial, presets and Start on the left; running timers on the right.
private struct CountdownsView: View {
    @Environment(TimerStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var minutes = 5
    private let presets = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            MinuteDial(minutes: $minutes)
                .frame(width: 122, height: 122).cascade(0)
            VStack(spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 5), count: 4), spacing: 5) {
                    ForEach(presets, id: \.self) { m in
                        Button { withAnimation(.snappy) { minutes = m } } label: {
                            Text(m < 60 ? "\(m)" : "1h")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .frame(width: 30, height: 30)
                                .foregroundStyle(minutes == m ? .black : .white.opacity(0.85))
                                .background(Circle().fill(minutes == m ? Color.white : .white.opacity(0.08)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(m < 60 ? "\(m) minutes" : "1 hour")
                    }
                }
                ClockPill(title: "Start", symbol: "play.fill", fill: .clockOrange, label: .black) {
                    withAnimation(.snappy) { _ = store.addCountdown(seconds: TimeInterval(minutes * 60)) }
                }
            }
            .frame(width: 135).cascade(1)

            Group {
                if store.countdowns.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "timer").font(.system(size: 18, weight: .medium)).foregroundStyle(Color.tertiaryText)
                        Text("No timers running").font(DS.caption).foregroundStyle(Color.tertiaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    IslandScroll(axis: .vertical) {
                        VStack(spacing: 6) {
                            ForEach(store.countdowns, id: \.id) {
                                CountdownRow(timer: $0).transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { minutes = max(1, Int(settings.timerDuration / 60)) }
    }
}

/// A ring you turn: the knob follows the pointer round, a click of the trackpad per minute,
/// and going past the top starts another hour.
private struct MinuteDial: View {
    @Binding var minutes: Int
    @Environment(AppSettings.self) private var settings
    /// Where the pointer was on the ring, and the exact minutes turned to so far.
    @State private var grip: (angle: Double, minutes: Double)?
    @State private var hovering = false

    var body: some View {
        let turn = minutes % 60 == 0 ? 1 : Double(minutes % 60) / 60
        GeometryReader { geo in
            let size = geo.size.width, centre = CGPoint(x: size / 2, y: size / 2)
            ZStack {
                ForEach(0..<60, id: \.self) { m in
                    let lit = Double(m) < turn * 60
                    Capsule().fill(lit ? Color.clockOrange : .white.opacity(m % 5 == 0 ? 0.3 : 0.13))
                        .frame(width: 2, height: m % 5 == 0 ? 9 : 6)
                        .offset(y: -(size / 2 - 5))
                        .rotationEffect(.degrees(Double(m) * 6))
                }
                Circle().fill(.white).frame(width: grip == nil ? 13 : 17)
                    .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                    .offset(y: -(size / 2 - 5))
                    .rotationEffect(.degrees(turn * 360))
                    .scaleEffect(hovering || grip != nil ? 1 : 0.94)
                VStack(spacing: -1) {
                    clockDigits(TimeInterval(minutes * 60).clockString, size: 25)
                    TimelineView(.periodic(from: .timelineAnchor, by: 30)) { context in
                        Text("ends \(context.date.addingTimeInterval(TimeInterval(minutes * 60)).formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 9, weight: .medium)).foregroundStyle(Color.secondaryText)
                    }
                }
            }
            .frame(width: size, height: size)
            .animation(grip == nil ? .spring(response: 0.38, dampingFraction: 0.78) : nil, value: minutes)
            .animation(Interaction.spring, value: grip == nil)
            .animation(Interaction.spring, value: hovering)
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { g in
                    let angle = Self.angle(g.location, centre)
                    let last = grip ?? (Self.angle(g.startLocation, centre), Double(minutes))
                    let turned = min(720, max(1, last.minutes + Self.shortest(from: last.angle, to: angle) / 6))
                    grip = (angle, turned)
                    let next = Int(turned.rounded())
                    if next != minutes { minutes = next; Haptics.tap(settings.haptics) }
                }
                .onEnded { _ in grip = nil })
        }
        .accessibilityElement()
        .accessibilityLabel("Timer length")
        .accessibilityValue("\(minutes) minutes")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: minutes = min(720, minutes + 1)
            case .decrement: minutes = max(1, minutes - 1)
            @unknown default: break
            }
        }
    }

    /// Degrees clockwise from the top.
    private static func angle(_ p: CGPoint, _ c: CGPoint) -> Double { atan2(p.x - c.x, c.y - p.y) * 180 / .pi }
    /// The short way round, so crossing the top carries on instead of jumping back an hour.
    private static func shortest(from a: Double, to b: Double) -> Double { (b - a + 540).truncatingRemainder(dividingBy: 360) - 180 }
}

private struct CountdownRow: View {
    let timer: TimerService
    @Environment(TimerStore.self) private var store
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: timer.isRunning ? 1 : 3600)) { context in
            HStack(spacing: 8) {
                ZStack {
                    ProgressRing(fraction: timer.phase == .idle ? 1 : timer.fraction(at: context.date), color: Color.clockOrange, lineWidth: 3)
                    Group {
                        switch timer.phase {
                        case .running: Button { timer.pause() } label: { Image(systemName: "pause.fill") }.help("Pause")
                        case .paused: Button { timer.resume() } label: { Image(systemName: "play.fill") }.help("Resume")
                        case .finished, .idle: Button { timer.start() } label: { Image(systemName: "arrow.clockwise") }.help("Restart")
                        }
                    }
                    .buttonStyle(.plainHit)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.clockOrange)
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    clockDigits(timer.phase == .finished ? "0:00" : timer.remaining(at: context.date).clockString, size: 18)
                        .foregroundStyle(timer.phase == .finished ? Color.clockOrange : .white.opacity(timer.isPaused ? 0.5 : 1))
                    Text(timer.phase == .finished ? "\(timer.label) · Done" : timer.label)
                        .font(DS.caption).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .overlay(alignment: .topTrailing) {
                Button { withAnimation(.snappy) { store.remove(timer) } } label: {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.secondaryText)
                            .frame(width: 18, height: 18).background(Circle().fill(.white.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(4)
                    .help("Cancel timer")
                    .accessibilityLabel("Cancel timer")
                    .opacity(hovering ? 1 : 0)  // still reachable by VoiceOver
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.06)))
        }
        .onHover { hovering = $0 }
    }
}
