// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// A chronograph dial with a sweeping hand, and laps as bars you can compare at a glance.
struct StopwatchView: View {
    @Environment(TimerStore.self) private var store
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let sw = store.stopwatch
        HStack(spacing: 18) {
            StopwatchDial(watch: sw).frame(width: 138, height: 138).cascade(0)
            VStack(spacing: 10) {
                if sw.isActive {
                    laps(sw).transition(.blurReplace)
                } else {
                    VStack(spacing: 5) {
                        Image(systemName: "flag.checkered").font(.system(size: 18, weight: .medium))
                        Text("Press Lap while it runs to compare laps").font(DS.caption)
                    }
                    .foregroundStyle(Color.tertiaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.blurReplace)
                }
                HStack(spacing: 8) {
                    if sw.isRunning {
                        ClockPill(title: "Lap", symbol: "flag.fill") {
                            Haptics.tap(settings.haptics)
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { sw.lap() }
                        }
                    } else if sw.isActive {
                        ClockPill(title: "Reset", symbol: "arrow.counterclockwise") { withAnimation(.snappy) { sw.reset() } }
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    ClockPill(title: sw.isRunning ? "Stop" : sw.isActive ? "Resume" : "Start",
                              symbol: sw.isRunning ? "stop.fill" : "play.fill",
                              fill: sw.isRunning ? .red.opacity(0.24) : .clockOrange, label: sw.isRunning ? .red : .black) {
                        Haptics.tap(settings.haptics)
                        withAnimation(.snappy) { if sw.isRunning { sw.pause() } else { sw.start() } }
                    }
                }
            }
            .cascade(1)
        }
    }

    private func laps(_ sw: Stopwatch) -> some View {
        let splits = Self.splits(sw.laps)
        let slowest = splits.max() ?? 0, fastest = splits.min() ?? 0
        return IslandScroll(axis: .vertical) {
            VStack(spacing: 3) {
                // The first lap has nothing to race, so it fills over a minute.
                CurrentLap(watch: sw, against: slowest > 0 ? slowest : 60)
                ForEach(Array(sw.laps.enumerated()), id: \.element) { index, _ in
                    let split = splits[index]
                    LapRow(number: sw.laps.count - index, split: split, fraction: slowest > 0 ? split / slowest : 0,
                           standing: splits.count < 2 || fastest == slowest ? .normal : split == fastest ? .fastest : split == slowest ? .slowest : .normal)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    /// How long each lap took, from the running totals (newest first).
    static func splits(_ laps: [TimeInterval]) -> [TimeInterval] {
        laps.enumerated().map { i, total in total - (i + 1 < laps.count ? laps[i + 1] : 0) }
    }

    static func hundredths(_ t: TimeInterval) -> String { String(format: ".%02d", Int((t * 100).rounded(.down)) % 100) }
    static func format(_ t: TimeInterval) -> String { t.clockStringFloor + hundredths(t) }
}

/// Redraws while the watch runs. Everything that moves is drawn in a Canvas, digits included:
/// changing Text twenty times a second laid the whole page out again each time.
private struct Ticking<Content: View>: View {
    let watch: Stopwatch
    @ViewBuilder let content: (TimeInterval) -> Content

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: watch.isRunning ? 0.05 : 3600)) { context in
            content(watch.elapsed(at: context.date))
        }
    }
}

/// Sixty seconds round the edge: a hand with a fading tail, and a dot where the last lap was taken.
private struct StopwatchDial: View {
    let watch: Stopwatch

    var body: some View {
        let active = watch.isActive, dim = active && !watch.isRunning ? 0.6 : 1, lastLap = watch.laps.first
        ZStack {
            Canvas { context, size in
                for tick in 0..<120 {
                    let major = tick % 10 == 0
                    context.stroke(Self.line(tick, size), with: .color(.white.opacity(major ? 0.34 : 0.13)), style: Self.stroke(1.6))
                }
                if let lastLap {
                    let p = Self.point(lastLap, inset: 16, size)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(.white))
                }
            }
            Ticking(watch: watch) { elapsed in
                Canvas { context, size in
                    let hand = elapsed.truncatingRemainder(dividingBy: 60)
                    if active {
                        // The tail reaches back 25 seconds, but never to before the start.
                        let reach = min(25, elapsed), first = Int(((hand - reach) * 2).rounded(.up)), last = Int(hand * 2)
                        for tick in first...max(first, last) {
                            context.stroke(Self.line((tick + 120) % 120, size),
                                           with: .color(.clockOrange.opacity(1 - (hand - Double(tick) / 2) / 25)), style: Self.stroke(1.8))
                        }
                    }
                    var needle = Path()
                    needle.move(to: Self.point(hand, inset: 14, size))
                    needle.addLine(to: Self.point(hand, inset: 0, size))
                    context.stroke(needle, with: .color(active ? .clockOrange : .white.opacity(0.7)), style: Self.stroke(3))

                    let time = elapsed.clockStringFloor, c = CGPoint(x: size.width / 2, y: size.height / 2)
                    context.opacity = dim
                    context.draw(Text(time).font(.system(size: time.count > 5 ? 24 : 34, weight: .light).monospacedDigit()).foregroundStyle(.white),
                                 at: CGPoint(x: c.x, y: c.y - 7))
                    context.draw(Text(StopwatchView.hundredths(elapsed)).font(.system(size: 16, weight: .medium).monospacedDigit())
                        .foregroundStyle(active ? Color.clockOrange : Color.tertiaryText), at: CGPoint(x: c.x, y: c.y + 20))
                }
                .accessibilityElement()
                .accessibilityLabel("Stopwatch")
                .accessibilityValue(elapsed.clockStringFloor)
            }
        }
    }

    private static func stroke(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round) }

    private static func point(_ second: Double, inset: CGFloat, _ size: CGSize) -> CGPoint {
        let a = second * .pi / 30, r = size.width / 2 - 2 - inset
        return CGPoint(x: size.width / 2 + sin(a) * r, y: size.height / 2 - cos(a) * r)
    }

    /// The mark for each half second, longer on whole seconds and longest every five.
    private static func line(_ tick: Int, _ size: CGSize) -> Path {
        var path = Path()
        path.move(to: point(Double(tick) / 2, inset: tick % 10 == 0 ? 10 : tick % 2 == 0 ? 7 : 4, size))
        path.addLine(to: point(Double(tick) / 2, inset: 0, size))
        return path
    }
}

/// The lap being run, racing the slowest one so far.
private struct CurrentLap: View {
    let watch: Stopwatch
    let against: TimeInterval

    var body: some View {
        let before = watch.laps.first ?? 0
        Ticking(watch: watch) { elapsed in
            let split = max(0, elapsed - before)
            Canvas { context, size in
                context.fill(Path(CGRect(x: 0, y: 0, width: size.width * min(split / against, 1), height: size.height)), with: .color(.clockOrange.opacity(0.2)))
                context.draw(Text(StopwatchView.format(split)).font(.system(size: 11.5, weight: .semibold).monospacedDigit()).foregroundStyle(Color.clockOrange),
                             at: CGPoint(x: size.width - 10, y: size.height / 2), anchor: .trailing)
            }
        }
        .overlay(alignment: .leading) {
            Text("Lap \(watch.laps.count + 1)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).padding(.leading, 10)
        }
        .frame(height: 24)
        .background(.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// One finished lap: its bar is as long as the lap was, next to the slowest one.
private struct LapRow: View {
    enum Standing { case normal, fastest, slowest }
    let number: Int
    let split: TimeInterval
    let fraction: Double
    let standing: Standing

    private var tint: Color {
        switch standing {
        case .normal: .white
        case .fastest: .green
        case .slowest: .red
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Text("Lap \(number)").foregroundStyle(.white.opacity(0.75))
            // Not by colour alone.
            if standing == .fastest { Image(systemName: "hare.fill").foregroundStyle(tint).accessibilityLabel("Fastest") }
            if standing == .slowest { Image(systemName: "tortoise.fill").foregroundStyle(tint).accessibilityLabel("Slowest") }
            Spacer(minLength: 0)
            Text(StopwatchView.format(split)).monospacedDigit().foregroundStyle(standing == .normal ? .white : tint)
        }
        .font(.system(size: 11.5, weight: .semibold))
        .padding(.horizontal, 10).frame(height: 24)
        .background(alignment: .leading) {
            GeometryReader { geo in
                tint.opacity(standing == .normal ? 0.1 : 0.2).frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .background(.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
