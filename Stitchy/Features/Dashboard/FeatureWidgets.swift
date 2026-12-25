// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import SystemConfiguration

// Home widgets for Stitchy's own features, each in small and a roomier size with more on it.

/// Small coloured title row at the top of a widget; tapping it opens the feature's page.
struct WidgetLabel: View {
    let title: String
    let symbol: String
    let tint: Color
    var tab: IslandTab?
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { if let tab { model.select(tab) } } label: {
            // Shared widget heading: a small tinted glyph and a quiet caps label.
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .medium)).foregroundStyle(tint.opacity(0.9))
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)
        }
        .buttonStyle(.plainHit).disabled(tab == nil)
    }
}

// MARK: - Time

/// The time in big numbers; medium adds the week, the day of the year and the time zone.
struct TimeWidget: View {
    let size: WidgetSize
    /// Whether the user's locale writes 12-hour time.
    private static let twelveHour = (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")

    var body: some View {
        TimelineView(.everyMinute) { context in
            let date = context.date
            GeometryReader { geo in
            let big = min(geo.size.height * 0.55, geo.size.width * (size == .small ? 0.3 : 0.2), 150)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(date, format: .dateTime.weekday(.wide).month().day())
                        .font(.system(size: max(11, big * 0.22), weight: .semibold)).foregroundStyle(Color.accent).lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        // The locale's short time minus its AM/PM, so "4:14", not "04:14".
                        Text(date.formatted(date: .omitted, time: .shortened).filter { !$0.isLetter }.trimmingCharacters(in: .whitespaces))
                            .font(.system(size: big, weight: .semibold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                        if Self.twelveHour {
                            Text(date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))).filter(\.isLetter))
                                .font(.system(size: max(13, big * 0.26), weight: .semibold, design: .rounded)).foregroundStyle(Color.secondaryText)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                }
                if size != .small {
                    Spacer(minLength: 8)
                    let cal = Calendar.current
                    let dayOfYear = cal.ordinality(of: .day, in: .year, for: date) ?? 0
                    let daysInYear = cal.range(of: .day, in: .year, for: date)?.count ?? 365
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("Week \(cal.component(.weekOfYear, from: date))")
                        Text("Day \(dayOfYear) of \(daysInYear)")
                        Text(TimeZone.current.abbreviation() ?? TimeZone.current.identifier)
                    }
                    .font(.system(size: max(10.5, big * 0.2), weight: .medium)).foregroundStyle(Color.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(date.formatted(date: .complete, time: .shortened))
        }
    }
}

// MARK: - Batteries

/// Like Apple's Batteries widget: a ring per device with its icon inside.
/// Small: one big ring, or four in a square. Medium: four in a row with percents. Large: a list.
struct BatteriesWidget: View {
    let size: WidgetSize
    @Environment(BatteryMonitor.self) private var battery
    @Environment(BluetoothMonitor.self) private var bluetooth
    @State private var levels: [String: Int] = [:]

    struct Item: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let percent: Int
        let charging: Bool
        var lowPower = false
    }

    private static let macName = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"

    private var items: [Item] {
        var out: [Item] = []
        let s = battery.snapshot
        if s.hasBattery {
            out.append(Item(id: "mac", name: Self.macName, symbol: "laptopcomputer", percent: s.percent,
                            charging: s.isCharging || s.isPluggedIn, lowPower: battery.isLowPowerMode))
        }
        for d in bluetooth.connected {
            if let p = levels[d.name] { out.append(Item(id: d.id, name: d.name, symbol: d.symbol, percent: p, charging: false)) }
        }
        return out
    }

    var body: some View {
        let items = items
        Group {
            switch size {
            case .small, .wide, .mini:
                if items.count <= 1 {
                    HStack(spacing: 12) {
                        BatteryRing(item: items.first, diameter: 88)
                        Text(items.first.map { "\($0.percent)%" } ?? "—")
                            .font(.system(size: 33, weight: .bold, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow { ring(items, 0, 43); ring(items, 1, 43) }
                        GridRow { ring(items, 2, 43); ring(items, 3, 43) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .medium where items.count <= 1:
                // One battery: the ring large, with its name and state beside it.
                HStack(spacing: 16) {
                    BatteryRing(item: items.first, diameter: 90)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(items.first?.name ?? "No battery").font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Color.secondaryText).lineLimit(1)
                        Text(items.first.map { "\($0.percent)%" } ?? "—")
                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        Text(battery.snapshot.isCharging ? "Charging" : battery.snapshot.isPluggedIn ? "Plugged in" : battery.isLowPowerMode ? "Low Power" : "On battery")
                            .font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
            case .medium:
                HStack(spacing: 0) {
                    ForEach(0..<min(items.count, 4), id: \.self) { i in
                        VStack(spacing: 4) {
                            ring(items, i, 68)
                            Text(i < items.count ? "\(items[i].percent)%" : " ")
                                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            case .tall where items.count <= 1:
                VStack(spacing: 8) {
                    BatteryRing(item: items.first, diameter: 150)
                    Text(items.first.map { "\($0.percent)%" } ?? "—").font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .tall:
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(0..<min(max(items.count, 1), 4), id: \.self) { i in
                        HStack(spacing: 10) {
                            ring(items, i, 46)
                            Text(i < items.count ? "\(items[i].percent)%" : "")
                                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .large, .extraLarge:
                VStack(spacing: 8) {
                    ForEach(items.prefix(4)) { item in
                        HStack(spacing: 10) {
                            BatteryRing(item: item, diameter: 34)
                            Text(item.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(item.percent)%").font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                        }
                    }
                    if items.isEmpty { Text("No batteries").font(DS.caption).foregroundStyle(Color.secondaryText) }
                    Spacer(minLength: 0)
                }
            }
        }
        .task(id: bluetooth.connected.map(\.name)) {
            guard !SnapshotRenderer.isRendering else { return }
            for d in bluetooth.connected {
                if let l = await BluetoothMonitor.batteryLevels(named: d.name) { levels[d.name] = l.lowest }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.map { "\($0.name) \($0.percent) percent" }.joined(separator: ", "))
    }

    @ViewBuilder private func ring(_ items: [Item], _ i: Int, _ d: CGFloat) -> some View {
        BatteryRing(item: i < items.count ? items[i] : nil, diameter: d)
    }
}

/// One device: a green ring of its charge around its icon; an empty slot is just the track.
private struct BatteryRing: View {
    let item: BatteriesWidget.Item?
    let diameter: CGFloat

    var body: some View {
        let line = max(4, diameter * 0.11)
        let color: Color = guardColor
        ZStack {
            // Inset by half the line so the stroke stays inside the frame (and the card's clip).
            Circle().inset(by: line / 2).stroke(.white.opacity(0.16), lineWidth: line)
            if let item {
                Circle().inset(by: line / 2).trim(from: 0, to: CGFloat(item.percent) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: item.symbol).font(.system(size: diameter * 0.36, weight: .medium)).foregroundStyle(.white)
            }
        }
        .frame(width: diameter, height: diameter)
        .overlay(alignment: .bottomTrailing) {
            if item?.charging == true {
                Image(systemName: "bolt.fill").font(.system(size: diameter * 0.18, weight: .bold)).foregroundStyle(.white)
                    .padding(2.5).background(Circle().fill(Color(white: 0.13)))
            }
        }
    }

    private var guardColor: Color {
        guard let item else { return .clear }
        if item.lowPower { return .yellow }
        return item.percent <= 20 ? .red : .green
    }
}

// MARK: - Timers

/// The running countdown on a ring; with none running, buttons to start one. Medium adds controls and the end time.
struct TimerWidget: View {
    let size: WidgetSize
    @Environment(TimerStore.self) private var timers

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if timers.activeCountdowns.isEmpty {
                WidgetLabel(title: "Timers", symbol: "timer", tint: .yellow, tab: .timer)
            }
            if let t = timers.activeCountdowns.first {
                TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
                    let remaining = t.remaining(at: context.date)
                    if size == .small {
                        // The ring fills the card, the time inside it.
                        ZStack {
                            ProgressRing(fraction: t.fraction(at: context.date), color: .yellow, lineWidth: 9)
                            VStack(spacing: 0) {
                                Text(remaining.clockString).font(DS.numerals(21)).lineLimit(1).minimumScaleFactor(0.6)
                                Text(t.label).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1)
                            }
                            .padding(12)
                        }
                        .padding(5)   // the stroke is centred on the edge; keep it inside the card
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        HStack(spacing: 14) {
                            ZStack {
                                ProgressRing(fraction: t.fraction(at: context.date), color: .yellow, lineWidth: 9)
                                Text(remaining.clockString).font(DS.numerals(21)).lineLimit(1).minimumScaleFactor(0.6).padding(12)
                            }
                            .padding(5).aspectRatio(1, contentMode: .fit).frame(maxHeight: .infinity)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.label).font(.system(size: 19, weight: .bold)).lineLimit(1)
                                Text(t.isPaused ? "Paused" : "Ends \(context.date.addingTimeInterval(remaining).formatted(date: .omitted, time: .shortened))")
                                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryText)
                                HStack(spacing: 12) {
                                    IconButton(symbol: t.isPaused ? "play.fill" : "pause.fill", size: 21, diameter: 32,
                                               help: t.isPaused ? "Resume" : "Pause") { t.isPaused ? t.resume() : t.pause() }
                                    IconButton(symbol: "xmark", size: 18, diameter: 32, help: "Cancel") { t.reset() }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
                let presets = size == .small ? [1, 5, 15, 25] : [1, 3, 5, 10, 15, 25, 45, 60]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: size == .small ? 2 : 4), spacing: 5) {
                    ForEach(presets, id: \.self) { m in
                        Button { _ = timers.addCountdown(seconds: TimeInterval(m * 60)) } label: {
                            Text(m == 60 ? "1 hr" : "\(m) min").font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity).frame(height: 31)
                                .background(Capsule().fill(Color.yellow.opacity(0.16)))
                                .foregroundStyle(.yellow)
                        }
                        .buttonStyle(.plainHit)
                        .help("Start a \(m)-minute timer")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Notes

/// The latest note's title and first lines; medium shows more of it. Private sections stay hidden until unlocked.
struct NotesWidget: View {
    let size: WidgetSize
    @Environment(NotesStore.self) private var notes
    @Environment(PrivateLock.self) private var lock

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetLabel(title: "Notes", symbol: "note.text", tint: .yellow, tab: .notes)
            if lock.isLocked {
                Spacer(minLength: 0)
                Label("Private", systemImage: "lock.fill").font(DS.title).foregroundStyle(Color.secondaryText)
            } else if let note = notes.notes.max(by: { $0.updated < $1.updated }) {
                Text(note.title).font(DS.title).lineLimit(1)
                Text(note.text.split(separator: "\n").dropFirst().joined(separator: "\n"))
                    .font(DS.caption).foregroundStyle(Color.secondaryText)
                    .lineLimit(size.rows > 1 ? 9 : size == .small ? 3 : 2)
                Spacer(minLength: 0)
                if size != .small {
                    Text("\(note.updated, style: .relative) ago · \(notes.notes.count) notes").font(DS.caption).foregroundStyle(Color.tertiaryText)
                }
            } else {
                Spacer(minLength: 0)
                Text("No notes yet").font(DS.caption).foregroundStyle(Color.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Clipboard

/// What you copied last; medium lists the last three. Tap one to copy it again.
struct ClipboardWidget: View {
    let size: WidgetSize
    @Environment(ClipboardHistory.self) private var clipboard
    @Environment(PrivateLock.self) private var lock

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WidgetLabel(title: "Clipboard", symbol: "doc.on.clipboard", tint: .mint, tab: .shelf)
            if lock.isLocked {
                Spacer(minLength: 0)
                Label("Private", systemImage: "lock.fill").font(DS.title).foregroundStyle(Color.secondaryText)
            } else if clipboard.entries.isEmpty {
                Spacer(minLength: 0)
                Text("Nothing copied yet").font(DS.caption).foregroundStyle(Color.secondaryText)
            } else if size == .small, let e = clipboard.entries.first {
                Button { clipboard.copy(e) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.preview).font(DS.body).lineLimit(3)
                        Spacer(minLength: 0)
                        if let app = e.sourceApp { Text(app).font(DS.caption).foregroundStyle(Color.tertiaryText) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plainHit).help("Copy again")
            } else {
                ForEach(clipboard.entries.prefix(size.rows > 1 ? 5 : 3)) { e in
                    Button { clipboard.copy(e) } label: {
                        HStack(spacing: 6) {
                            Text(e.preview).font(DS.body).lineLimit(1)
                            Spacer(minLength: 4)
                            if let app = e.sourceApp { Text(app).font(DS.caption).foregroundStyle(Color.tertiaryText).lineLimit(1) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plainHit).help("Copy again")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Shelf

/// Files on the shelf as icons; medium names them.
struct ShelfWidget: View {
    let size: WidgetSize
    @Environment(FileShelf.self) private var shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetLabel(title: "Shelf", symbol: "tray.full.fill", tint: .cyan, tab: .shelf)
            Spacer(minLength: 0)
            if shelf.items.isEmpty {
                Text("Drop files on the island").font(DS.caption).foregroundStyle(Color.secondaryText)
            } else if size == .small {
                HStack(spacing: -8) {
                    ForEach(shelf.items.prefix(4)) { icon($0, 30) }
                }
                Text("\(shelf.items.count) item\(shelf.items.count == 1 ? "" : "s")").font(DS.caption).foregroundStyle(Color.secondaryText)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(shelf.items.prefix(5)) { item in
                        VStack(spacing: 3) {
                            icon(item, 34)
                            Text(item.name).font(.system(size: 9.5)).lineLimit(1).truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func icon(_ item: FileShelf.Item, _ side: CGFloat) -> some View {
        Image(nsImage: shelf.thumbnails[item.url] ?? NSWorkspace.shared.icon(forFile: item.url.path))
            .resizable().aspectRatio(contentMode: .fit).frame(width: side, height: side)
    }
}

// MARK: - AI usage

/// Claude Code tokens today; medium adds messages, sessions, the 5-hour block and the top model.
struct AIUsageWidget: View {
    let size: WidgetSize
    @Environment(AIUsageMonitor.self) private var ai

    var body: some View {
        let tint = Color(red: 0.42, green: 0.36, blue: 0.95)
        VStack(alignment: .leading, spacing: 4) {
            WidgetLabel(title: "AI Usage", symbol: "sparkles", tint: tint, tab: .activity)
            Spacer(minLength: 0)
            if let c = ai.claude {
                HStack(alignment: .bottom) {
                    ClawdView(state: c.activeSessions > 0 ? .working : .idle).frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.todayTokens.formatted(.number.notation(.compactName))).font(DS.numerals(34)).lineLimit(1).minimumScaleFactor(0.6)
                        Text("tokens today").font(DS.body).foregroundStyle(Color.secondaryText)
                    }
                    if size != .small {
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(c.todayMessages) messages")
                            Text("\(c.activeSessions) active session\(c.activeSessions == 1 ? "" : "s")")
                            Text("Block: \(c.blockTokens.formatted(.number.notation(.compactName)))")
                            if let model = c.topModel { Text(model).lineLimit(1) }
                        }
                        .font(DS.body).foregroundStyle(Color.secondaryText)
                    }
                }
            } else {
                Text(ai.claudeFound ? "Reading logs…" : "No Claude Code logs").font(DS.body).foregroundStyle(Color.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
