// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Small uppercase widget caption.
private struct WidgetCaption: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
    }
}

// MARK: - Flip Clock

/// The time on split flap cards.
struct FlipClockWidget: View {
    let size: WidgetSize

    var body: some View {
        TimelineView(.everyMinute) { context in
            let parts = context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).split(separator: ":").map(String.init)
            GeometryReader { geo in
            HStack(spacing: size == .small ? 5 : 8) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    FlipCard(text: part, fontSize: min(geo.size.height * 0.62, geo.size.width * 0.3, 160))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(context.date.formatted(date: .omitted, time: .shortened))
        }
    }
}

private struct FlipCard: View {
    let text: String
    let fontSize: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold, design: .rounded).monospacedDigit())
            .contentTransition(.numericText())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.07)))
            // The flap's hinge.
            .overlay(Rectangle().fill(.black.opacity(0.5)).frame(height: 1))
    }
}

// MARK: - Countdown

/// Days left until a date the user picks.
struct CountdownWidget: View {
    let size: WidgetSize
    @AppStorage("countdownTitle") private var title = "Holiday"
    @AppStorage("countdownDate") private var target = Date().addingTimeInterval(30 * 86_400).timeIntervalSince1970
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                WidgetCaption(text: title.isEmpty ? "Countdown" : title)
                Spacer()
                Button { editing.toggle() } label: {
                    Image(systemName: editing ? "checkmark" : "pencil").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.secondaryText)
                }
                .buttonStyle(.plainHit).help(editing ? "Done" : "Edit countdown")
            }
            if editing {
                TextField("Name", text: $title).textFieldStyle(.plain).font(.system(size: 12, weight: .semibold))
                    .padding(5).background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.08)))
                DatePicker("", selection: Binding(get: { Date(timeIntervalSince1970: target) }, set: { target = $0.timeIntervalSince1970 }),
                           displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.field).controlSize(.small)
            } else {
                TimelineView(.everyMinute) { context in
                    let days = Self.daysLeft(to: Date(timeIntervalSince1970: target), from: context.date)
                    GeometryReader { geo in
                    let big = min(geo.size.height * 0.62, geo.size.width * 0.34, 150)
                    VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(abs(days))").font(.system(size: big, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.accent).lineLimit(1).minimumScaleFactor(0.5)
                        Text(days == 1 || days == -1 ? "day" : "days").font(.system(size: max(13, big * 0.26), weight: .semibold)).foregroundStyle(Color.secondaryText)
                    }
                    Text(days >= 0 ? Date(timeIntervalSince1970: target).formatted(date: .abbreviated, time: .omitted) : "ago")
                        .font(.system(size: max(11, big * 0.18), weight: .medium)).foregroundStyle(Color.tertiaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Whole calendar days from `now` to `target` (negative when past). Pure; tested.
    static func daysLeft(to target: Date, from now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: target)).day ?? 0
    }
}

// MARK: - Display & Sound

/// Brightness and volume sliders.
struct SlidersWidget: View {
    let size: WidgetSize
    @Environment(BrightnessMonitor.self) private var brightness
    @Environment(AudioMonitor.self) private var audio

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetCaption(text: "Display & Sound")
            Spacer(minLength: 0)
            row(symbol: "sun.max.fill", value: Binding(get: { Double(brightness.brightness) }, set: { brightness.set(Float($0)) }),
                label: "Brightness")
            row(symbol: audio.volumeSymbol, value: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }),
                label: "Volume")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { brightness.refresh(); audio.start() }
    }

    private func row(symbol: String, value: Binding<Double>, label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.secondaryText).frame(width: 24)
            FatSlider(value: value).frame(maxHeight: size.rows > 1 ? 56 : 28)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value.wrappedValue * 100)) percent")
        .accessibilityAdjustableAction { direction in
            value.wrappedValue = min(max(value.wrappedValue + (direction == .increment ? 0.0625 : -0.0625), 0), 1)
        }
    }
}

/// Per-app volume: every app making sound, each with its own slider (Audio Control).
struct AppVolumeWidget: View {
    let size: WidgetSize
    @Environment(AppVolumeMixer.self) private var mixer

    var body: some View {
        let shown = Array(mixer.apps.prefix(max(1, size.rows * 2 - (size.rows > 1 ? 1 : 0))))
        VStack(alignment: .leading, spacing: 7) {
            WidgetCaption(text: "App Volume")
            if shown.isEmpty {
                Spacer(minLength: 0)
                Text("Nothing is playing").font(.system(size: 11, weight: .medium)).foregroundStyle(Color.tertiaryText)
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ForEach(shown) { app in
                    HStack(spacing: 8) {
                        Group {
                            if let icon = app.icon { Image(nsImage: icon).resizable() }
                            else { Image(systemName: "app.fill").resizable().foregroundStyle(Color.secondaryText) }
                        }
                        .frame(width: 22, height: 22)
                        FatSlider(value: Binding(get: { Double(mixer.volume(for: app)) },
                                                 set: { mixer.setVolume(Float($0), for: app) }))
                            .frame(height: 22)
                    }
                    .help(app.name)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(app.name) volume")
                    .accessibilityValue("\(Int(mixer.volume(for: app) * 100)) percent")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Spacer(minLength: 0)
            }
            if let error = mixer.lastError {
                Text(error).font(.system(size: 9.5)).foregroundStyle(.red.opacity(0.8)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: mixer.apps.map(\.id))
        .onAppear { mixer.start() }
    }
}

/// A Control Center style slider: a filled capsule you drag anywhere on.
struct FatSlider: View {
    @Binding var value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(.white).frame(width: max(geo.size.height, geo.size.width * value))
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = min(max(g.location.x / max(geo.size.width, 1), 0), 1)
            })
        }
    }
}

// MARK: - Water

/// Glasses of water today, against a goal of 8. Resets each day.
struct WaterWidget: View {
    let size: WidgetSize
    @AppStorage("waterCount") private var count = 0
    @AppStorage("waterDay") private var day = ""
    private let goal = 8

    private var today: String { Date().formatted(.iso8601.year().month().day()) }

    var body: some View {
        let shown = day == today ? count : 0
        GeometryReader { geo in
        let ring = min(geo.size.height, size == .small ? geo.size.width : geo.size.width * 0.45)
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(.cyan.opacity(0.2), lineWidth: 7)
                Circle().trim(from: 0, to: min(Double(shown) / Double(goal), 1))
                    .stroke(.cyan, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                    .animation(.spring(duration: 0.4), value: shown)
                VStack(spacing: 0) {
                    Image(systemName: "drop.fill").font(.system(size: max(12, ring * 0.16))).foregroundStyle(.cyan)
                    Text("\(shown)").font(.system(size: max(20, ring * 0.3), weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            .frame(width: ring - 8, height: ring - 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(shown) of \(goal) glasses of water")
            if size != .small {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetCaption(text: "Water")
                    Text(shown >= goal ? "Goal reached" : "\(goal - shown) to go").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        Chip(title: "", symbol: "minus") { add(-1) }.disabled(shown == 0)
                        Chip(title: "Glass", symbol: "plus", active: true, tint: .cyan) { add(1) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { if size == .small { add(1) } }
    }

    private func add(_ n: Int) {
        if day != today { day = today; count = 0 }
        withAnimation(.snappy) { count = max(count + n, 0) }
    }
}

// MARK: - Quote

/// One public-domain line per day.
struct QuoteWidget: View {
    let size: WidgetSize

    static let quotes: [(String, String)] = [
        ("Well begun is half done.", "Aristotle"),
        ("The journey of a thousand miles begins with a single step.", "Lao Tzu"),
        ("We suffer more often in imagination than in reality.", "Seneca"),
        ("Simplicity is the ultimate sophistication.", "Leonardo da Vinci"),
        ("Waste no more time arguing what a good man should be. Be one.", "Marcus Aurelius"),
        ("It does not matter how slowly you go as long as you do not stop.", "Confucius"),
        ("Our life is frittered away by detail. Simplify, simplify.", "Henry David Thoreau"),
        ("Nothing will come of nothing.", "William Shakespeare"),
        ("He who has a why to live can bear almost any how.", "Friedrich Nietzsche"),
        ("Knowing yourself is the beginning of all wisdom.", "Aristotle"),
        ("Luck is what happens when preparation meets opportunity.", "Seneca"),
        ("The best way out is always through.", "Robert Frost"),
    ]

    var body: some View {
        TimelineView(.everyMinute) { context in
            let day = Calendar.current.ordinality(of: .day, in: .era, for: context.date) ?? 0
            let (text, author) = Self.quotes[day % Self.quotes.count]
            GeometryReader { geo in
            // Big serif that shrinks only as far as the quote needs to fit.
            let big = min(geo.size.height * 0.2, geo.size.width * 0.1, 34)
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "quote.opening").font(.system(size: max(14, big * 0.7), weight: .bold)).foregroundStyle(Color.accent)
                Text(text).font(.system(size: max(12, big), weight: .semibold, design: .serif))
                    .minimumScaleFactor(0.4)
                Spacer(minLength: 0)
                Text("— \(author)").font(.system(size: max(11, big * 0.45), weight: .medium)).foregroundStyle(Color.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}
