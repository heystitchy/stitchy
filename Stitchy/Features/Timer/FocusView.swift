// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Focus sessions: the time left in a ring, the whole cycle as a timeline, and your week.
struct FocusView: View {
    @Environment(TimerStore.self) private var store
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let p = store.pomodoro
        TimelineView(.periodic(from: .timelineAnchor, by: p.timer.isRunning ? 1 : 3600)) { context in
            // An idle or paused timeline keeps an old date; what is left doesn't depend on it then.
            let now = p.timer.isRunning ? context.date : Date()
            // The timeline's date can trail the start by a moment, which would show 25:01.
            let left = min(p.timer.remaining(at: now), p.timer.total)
            HStack(spacing: 18) {
                ring(p, now, seconds: left).frame(width: 138, height: 138).cascade(0)
                VStack(alignment: .leading, spacing: 0) {
                    cycle(p, now).cascade(1)
                    Spacer(minLength: 6)
                    today(p).cascade(2)
                    Spacer(minLength: 6)
                    controls(p).cascade(3)
                }
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: p.phase)
        .onAppear { p.refreshLength() }
    }

    // MARK: Ring

    private func ring(_ p: Pomodoro, _ now: Date, seconds: TimeInterval) -> some View {
        let timer = p.timer, tint = p.phase.tint
        let left = timer.phase == .idle ? 1 : min(max(timer.fraction(at: now), 0), 1)
        return ZStack {
            Circle().stroke(tint.opacity(0.16), lineWidth: 9)
            Circle().trim(from: 0, to: left)
                .stroke(LinearGradient(colors: [tint, tint.opacity(0.62)], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(timer.isRunning ? 0.55 : 0), radius: 7)
                .opacity(timer.isPaused ? 0.5 : 1)
            if timer.isActive {
                Circle().fill(.white).frame(width: 5, height: 5)
                    .offset(y: -64.5).rotationEffect(.degrees(left * 360))
                    .transition(.opacity)
            }
            VStack(spacing: 1) {
                Label(p.phase.title, systemImage: p.phase == .focus ? "brain.head.profile" : "cup.and.saucer.fill")
                    .labelStyle(.titleOnly)
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(tint)
                    .contentTransition(.opacity)
                clockDigits(seconds.clockString, size: 34).lineLimit(1).minimumScaleFactor(0.6)
                    .opacity(timer.isPaused ? 0.6 : 1)
                Group {
                    if timer.isRunning {
                        Text("ends \(now.addingTimeInterval(timer.remaining(at: now)).formatted(date: .omitted, time: .shortened))")
                    } else if timer.isPaused {
                        Text("Paused")
                    } else if p.phase == .focus {
                        HStack(spacing: 14) {
                            IconButton(symbol: "minus", size: 9, diameter: 20, help: "5 Minutes Shorter") { change(p, by: -5) }
                                .disabled(settings.focusMinutes <= 5)
                            IconButton(symbol: "plus", size: 9, diameter: 20, help: "5 Minutes Longer") { change(p, by: 5) }
                                .disabled(settings.focusMinutes >= 90)
                        }
                    } else {
                        Text("Ready")
                    }
                }
                .font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.secondaryText)
                .frame(height: 20)
            }
            .frame(width: 104)
        }
        .padding(4.5)
        // Only on start, pause and skip: animating every second kept the page redrawing at full frame rate.
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: timer.isRunning)
    }

    private func change(_ p: Pomodoro, by minutes: Double) {
        Haptics.tap(settings.haptics)
        withAnimation(.snappy) {
            settings.focusMinutes = min(90, max(5, settings.focusMinutes + minutes))
            p.refreshLength()
        }
    }

    // MARK: Cycle

    private func cycle(_ p: Pomodoro, _ now: Date) -> some View {
        let steps = Pomodoro.cycle(sessions: p.sessionsPerCycle), current = min(p.step, steps.count - 1)
        let done = p.timer.phase == .idle ? 0 : 1 - min(max(p.timer.fraction(at: now), 0), 1)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(p.phase == .focus ? "Session \(min(p.cycleCount + 1, p.sessionsPerCycle)) of \(p.sessionsPerCycle)" : p.phase.title)
                    .font(.system(size: 12, weight: .semibold)).contentTransition(.numericText())
                Spacer(minLength: 4)
                let next = steps[(current + 1) % steps.count]
                Text("then \(next.title) · \(Int(p.minutes(for: next))) min")
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.secondaryText)
            }
            .lineLimit(1)
            GeometryReader { geo in
                let lengths = steps.map(p.minutes), total = max(1, lengths.reduce(0, +)), gap: CGFloat = 3, least: CGFloat = 5
                let spare = max(0, geo.size.width - gap * CGFloat(steps.count - 1) - least * CGFloat(steps.count))
                HStack(spacing: gap) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        let width = least + spare * lengths[i] / total
                        let filled = i < current ? 1 : i == current ? done : 0
                        Capsule().fill(step.tint.opacity(i == current ? 0.34 : 0.17))
                            .overlay(alignment: .leading) { step.tint.frame(width: width * filled) }
                            .clipShape(Capsule())
                            .frame(width: width, height: i == current ? 10 : 7)
                    }
                }
                .frame(height: 10)
            }
            .frame(height: 10)
            .accessibilityHidden(true)
        }
    }

    // MARK: Today and the week

    private func today(_ p: Pomodoro) -> some View {
        let week = p.week(), most = max(week.map(\.minutes).max() ?? 0, 1)
        let total = Int(week.last?.minutes ?? 0)
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text(total >= 60 ? "\(total / 60)h \(total % 60)m" : "\(total)m").font(DS.numerals(21)).contentTransition(.numericText())
                Text("\(p.todayFocusCount) session\(p.todayFocusCount == 1 ? "" : "s") today")
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.secondaryText)
            }
            Spacer(minLength: 8)
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(Array(week.enumerated()), id: \.offset) { i, day in
                    let isToday = i == week.count - 1
                    VStack(spacing: 3) {
                        Capsule().fill(day.minutes == 0 ? .white.opacity(0.1) : isToday ? Color.accent : .white.opacity(0.38))
                            .frame(width: 9, height: day.minutes == 0 ? 4 : max(7, 30 * day.minutes / most))
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 8.5, weight: .bold)).foregroundStyle(isToday ? .white : Color.tertiaryText)
                    }
                    .help("\(day.date.formatted(.dateTime.weekday(.wide))): \(Int(day.minutes)) min")
                    .accessibilityElement()
                    .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))), \(Int(day.minutes)) minutes of focus")
                }
            }
        }
        .frame(height: 44, alignment: .bottom)
    }

    // MARK: Controls

    private func controls(_ p: Pomodoro) -> some View {
        let timer = p.timer, focus = p.phase == .focus
        return HStack(spacing: 8) {
            ClockPill(title: timer.isRunning ? "Pause" : timer.isPaused ? "Resume" : focus ? "Start Focus" : "Start Break",
                      symbol: timer.isRunning ? "pause.fill" : "play.fill",
                      fill: timer.isRunning ? .white.opacity(0.11) : p.phase.tint,
                      label: timer.isRunning ? .white : .black) {
                Haptics.tap(settings.haptics)
                withAnimation(.snappy) {
                    if timer.isRunning { timer.pause() } else if timer.isPaused { timer.resume() } else { p.start() }
                }
            }
            IconButton(symbol: "forward.end.fill", size: 12, diameter: 32, help: focus ? "Skip to Break" : "Skip Break") {
                withAnimation(.snappy) { p.skip() }
            }
            IconButton(symbol: "arrow.counterclockwise", size: 12, diameter: 32, help: "Start the Cycle Over") {
                withAnimation(.snappy) { p.reset() }
            }
            .disabled(!timer.isActive && p.step == 0)
        }
    }
}
