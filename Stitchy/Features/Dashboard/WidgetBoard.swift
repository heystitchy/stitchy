// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Widget sizes in board cells (columns x rows). Small 1x1, Medium 2x1, Wide 3x1;
/// the two-row sizes span the whole board height: Tall 1x2, Large 2x2, Extra Large 3x2.
/// Mini is one app icon: a third of a column wide and half a row high.
enum WidgetSize: String, CaseIterable, Sendable {
    case small, medium, wide, tall, large, extraLarge, mini

    /// Board cells, for widgets that lay themselves out by size (Mini counts as Small).
    var columns: Int { switch self { case .small, .tall, .mini: 1; case .medium, .large: 2; case .wide, .extraLarge: 3 } }
    var rows: Int { switch self { case .small, .medium, .wide, .mini: 1; case .tall, .large, .extraLarge: 2 } }
    /// Footprint in sub-cells (`subColumns` per column, `subRows` per row).
    var sub: (w: Int, h: Int) { self == .mini ? (1, 1) : (columns * Self.subColumns, rows * Self.subRows) }
    static let subColumns = 3, subRows = 2
    /// Every size but Mini, which only app widgets come in.
    static let board: [WidgetSize] = allCases.filter { $0 != .mini }
    var title: String { self == .extraLarge ? "Extra Large" : rawValue.capitalized }
    var letter: String { self == .extraLarge ? "XL" : self == .mini ? "XS" : String(title.prefix(1)) }
}

/// One widget the Home board can show: a built-in feature or an enabled extension.
struct HomeWidget: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    /// One line for the widget gallery.
    let summary: String
    /// Sizes it comes in; the first is the default.
    let sizes: [WidgetSize]

    static let extensionPrefix = "ext:"
    /// One app on Home: "app:" + its Launcher item's id.
    static let appPrefix = "app:"

    /// Every widget comes in every size; the listed one first is its default.
    static let builtIn: [HomeWidget] = designed.map { w in
        HomeWidget(id: w.id, title: w.title, symbol: w.symbol, tint: w.tint, summary: w.summary,
                   sizes: w.id == "apps" ? [.mini] + WidgetSize.board : [w.sizes[0]] + WidgetSize.board.filter { $0 != w.sizes[0] })
    }

    /// The catalogue, with the sizes each was designed for (first = default).
    private static let designed: [HomeWidget] = [
        .init(id: "upNext", title: "Calendar", symbol: "calendar", tint: .accent, summary: "Today's date and what's next.", sizes: [.medium, .small, .wide, .tall, .large, .extraLarge]),
        .init(id: "day", title: "Date", symbol: "calendar.day.timeline.left", tint: .accent, summary: "Just today's date, big.", sizes: [.small]),
        .init(id: "dots", title: "Month Dots", symbol: "circle.grid.3x3.fill", tint: .accent, summary: "The month as dots, and days left.", sizes: [.medium, .small]),
        .init(id: "nextEvent", title: "Next Up", symbol: "calendar.badge.clock", tint: .accent, summary: "A countdown to your next event.", sizes: [.small, .medium]),
        .init(id: "progress", title: "Progress", symbol: "chart.bar.fill", tint: .accent, summary: "How much of the day and year is gone.", sizes: [.small, .medium]),
        .init(id: "month", title: "Month", symbol: "calendar.circle.fill", tint: .accent, summary: "The whole month at a glance.", sizes: [.small, .medium]),
        .init(id: "music", title: "Music", symbol: "music.note", tint: .indigo, summary: "What's playing, with controls.", sizes: [.medium, .wide, .small, .tall, .large, .extraLarge]),
        .init(id: "waveform", title: "Waveform", symbol: "waveform", tint: .indigo, summary: "Bars that dance to your song.", sizes: [.medium, .small, .wide]),
        .init(id: "lyrics", title: "Lyrics", symbol: "quote.bubble.fill", tint: .indigo, summary: "Sing along, line by line.", sizes: [.medium, .wide, .tall, .large]),
        .init(id: "musicVinyl", title: "Vinyl", symbol: "record.circle", tint: .indigo, summary: "Your song on a record.", sizes: [.tall, .small, .medium]),
        .init(id: "musicPoster", title: "Album Art", symbol: "photo.fill", tint: .indigo, summary: "The cover, edge to edge.", sizes: [.tall, .small, .large]),
        .init(id: "weather", title: "Weather", symbol: "cloud.sun.fill", tint: .cyan, summary: "Conditions and the forecast.", sizes: [.small, .medium, .wide, .tall, .large, .extraLarge]),
        .init(id: "weatherSky", title: "Sky", symbol: "sun.horizon.fill", tint: .cyan, summary: "The sky right now, drawn.", sizes: [.small, .tall, .medium]),
        .init(id: "weatherWords", title: "Weather in Words", symbol: "text.quote", tint: .cyan, summary: "The weather in one sentence.", sizes: [.medium, .wide]),
        .init(id: "temperature", title: "Temperature", symbol: "thermometer.medium", tint: .cyan, summary: "Just the temperature, big.", sizes: [.small]),
        .init(id: "forecast", title: "Forecast", symbol: "cloud.sun.rain.fill", tint: .cyan, summary: "The days ahead.", sizes: [.medium, .wide, .tall]),
        .init(id: "photo", title: "Photo", symbol: "photo.on.rectangle", tint: .teal, summary: "A picture you love.", sizes: [.small, .medium, .tall, .large]),
        .init(id: "sun", title: "Sun", symbol: "sunrise.fill", tint: .cyan, summary: "Sunrise, sunset and UV.", sizes: [.small, .medium]),
        .init(id: "rain", title: "Rain", symbol: "cloud.rain.fill", tint: .cyan, summary: "Chance of rain by the hour.", sizes: [.medium, .small]),
        .init(id: "time", title: "Time", symbol: "textformat.123", tint: Color(white: 0.35), summary: "The time and date in big numbers.", sizes: [.small, .medium]),
        .init(id: "clock", title: "Clock", symbol: "clock.fill", tint: Color(white: 0.35), summary: "The time on a clock face.", sizes: [.small, .medium]),
        .init(id: "worldClock", title: "World Clock", symbol: "globe", tint: Color(white: 0.35), summary: "Clocks for four cities.", sizes: [.medium, .wide]),
        .init(id: "battery", title: "Batteries", symbol: "battery.75percent", tint: .green, summary: "Your Mac and connected devices.", sizes: [.small, .medium, .tall, .large]),
        .init(id: "timer", title: "Timers", symbol: "timer", tint: .yellow, summary: "Your countdown, or start one.", sizes: [.small, .medium]),
        .init(id: "pomodoro", title: "Focus", symbol: "brain.head.profile", tint: .accent, summary: "Pomodoro sessions in a ring.", sizes: [.small, .medium]),
        .init(id: "stopwatch", title: "Stopwatch", symbol: "stopwatch.fill", tint: .yellow, summary: "Time anything, with laps.", sizes: [.small, .medium]),
        .init(id: "calculator", title: "Calculator", symbol: "plus.forwardslash.minus", tint: .orange, summary: "Quick sums.", sizes: [.tall]),
        .init(id: "apps", title: "App Folder", symbol: "square.grid.2x2.fill", tint: .accent, summary: "Your Launcher apps in one tile.", sizes: [.mini]),
        .init(id: "controls", title: "Controls", symbol: "switch.2", tint: Color(white: 0.4), summary: "Keep awake, mic, Do Not Disturb.", sizes: [.small]),
        .init(id: "system", title: "System", symbol: "cpu", tint: .teal, summary: "CPU, memory and graphics.", sizes: [.small, .medium]),
        .init(id: "network", title: "Network", symbol: "wifi", tint: .accent, summary: "Wi-Fi and traffic.", sizes: [.small]),
        .init(id: "notes", title: "Notes", symbol: "note.text", tint: .yellow, summary: "Your latest note.", sizes: [.small, .medium]),
        .init(id: "clipboard", title: "Clipboard", symbol: "doc.on.clipboard", tint: .mint, summary: "What you copied last.", sizes: [.small, .medium]),
        .init(id: "shelf", title: "Shelf", symbol: "tray.full.fill", tint: .cyan, summary: "Files waiting on the shelf.", sizes: [.small, .medium]),
        .init(id: "devices", title: "Devices", symbol: "headphones", tint: .accent, summary: "Headphones and drives.", sizes: [.small, .medium]),
        .init(id: "drives", title: "Drives", symbol: "externaldrive.fill", tint: Color(white: 0.45), summary: "Eject drives in one click.", sizes: [.small, .medium]),
        .init(id: "focus", title: "Do Not Disturb", symbol: "moon.fill", tint: .indigo, summary: "Turn Focus on or off.", sizes: [.small]),
        .init(id: "live", title: "Live Now", symbol: "dot.radiowaves.left.and.right", tint: .green, summary: "Everything running right now.", sizes: [.medium, .tall, .large]),
        .init(id: "flipClock", title: "Flip Clock", symbol: "clock.badge", tint: Color(white: 0.35), summary: "The time on flip cards.", sizes: [.medium, .small, .wide]),
        .init(id: "countdown", title: "Countdown", symbol: "hourglass", tint: .accent, summary: "Days left until a date you pick.", sizes: [.small, .medium]),
        .init(id: "appVolume", title: "App Volume", symbol: "speaker.wave.2.bubble.fill", tint: Color(white: 0.4), summary: "A volume slider for every app.", sizes: [.medium, .tall, .wide, .large]),
        .init(id: "sliders", title: "Display & Sound", symbol: "slider.horizontal.3", tint: Color(white: 0.4), summary: "Brightness and volume sliders.", sizes: [.medium, .small, .tall]),
        .init(id: "water", title: "Water", symbol: "drop.fill", tint: .cyan, summary: "Glasses of water today.", sizes: [.small, .medium]),
        .init(id: "quote", title: "Quote", symbol: "quote.opening", tint: .indigo, summary: "A new line to think about each day.", sizes: [.medium, .wide, .small]),
        .init(id: "stocks", title: "Stocks", symbol: "chart.line.uptrend.xyaxis", tint: .green, summary: "Prices and today's moves, from Yahoo Finance.", sizes: [.medium, .small, .tall, .large]),
        .init(id: "messages", title: "Messages", symbol: "message.fill", tint: .accent, summary: "New messages, with reply.", sizes: [.medium, .wide, .large]),
        .init(id: "meeting", title: "Meeting", symbol: "video.fill", tint: .green, summary: "Mute, camera and leave for your call.", sizes: [.small, .medium]),
        .init(id: "ai", title: "AI Usage", symbol: "sparkles", tint: Color(red: 0.42, green: 0.36, blue: 0.95), summary: "Claude Code tokens today.", sizes: [.small, .medium]),
    ]

    static let defaults = ["upNext", "weather", "music", "time", "battery", "timer"]

    /// Widgets the user can pick right now: features that are switched on, plus every enabled extension.
    @MainActor static func available(settings: AppSettings, extensions: [StitchyExtension]) -> [HomeWidget] {
        let features = builtIn.filter { w in
            switch w.id {
            case "music", "musicVinyl", "musicPoster": settings.musicEnabled
            case "lyrics": settings.musicEnabled && settings.lyricsEnabled
            case "timer", "stopwatch", "pomodoro": settings.timerEnabled
            case "waveform": settings.musicEnabled
            case "apps": settings.launcherEnabled
            case "drives": settings.drivesEnabled
            case "notes": settings.notesEnabled
            case "clipboard": settings.clipboardEnabled
            case "shelf": settings.shelfEnabled
            case "ai": settings.aiUsageEnabled
            case "battery": settings.batteryEnabled
            case "devices": settings.bluetoothEnabled || settings.drivesEnabled
            case "messages": settings.mirrorEnabled
            case "meeting": settings.meetingControlsEnabled
            default: true
            }
        }
        // Each Launcher app can sit on Home as its own icon.
        let apps = !settings.launcherEnabled ? [] : (settings.data([Launcher.Item].self, key: "launcherItems") ?? []).filter { $0.kind != .shortcut }.map {
            HomeWidget(id: appPrefix + $0.id.uuidString, title: $0.name, symbol: "app.fill", tint: .accent,
                       summary: "Opens \($0.name).", sizes: [.mini, .small])
        }
        return features + apps + extensions.filter(\.enabled).map {
            HomeWidget(id: extensionPrefix + $0.id.uuidString, title: $0.name, symbol: "puzzlepiece.extension.fill",
                       tint: .accent, summary: "Your extension.", sizes: [.medium, .wide, .tall, .large, .extraLarge, .small])
        }
    }

    /// The size the user picked, if this widget comes in it; otherwise its default.
    func size(in saved: [String: String]) -> WidgetSize {
        saved[id].flatMap(WidgetSize.init(rawValue:)).flatMap { sizes.contains($0) ? $0 : nil } ?? sizes[0]
    }

    /// `ids` with `id` moved `offset` places, clamped to the ends.
    static func move(_ ids: [String], _ id: String, by offset: Int) -> [String] {
        guard let from = ids.firstIndex(of: id) else { return ids }
        var out = ids
        out.remove(at: from)
        out.insert(id, at: min(max(from + offset, 0), out.count))
        return out
    }

    /// Where a widget dropped at `point` (in board cells) goes among `sizes`: before or after the one under it, or last.
    static func slot(at point: CGPoint, among sizes: [WidgetSize], columns: Int) -> Int {
        guard let i = hit(point, among: sizes, columns: columns) else { return sizes.count }
        return point.x < cells(sizes, columns: columns)[i].midX ? i : i + 1
    }

    /// The widget at `point`, in board cells.
    static func hit(_ point: CGPoint, among sizes: [WidgetSize], columns: Int) -> Int? {
        cells(sizes, columns: columns).firstIndex { $0.contains(point) }
    }

    /// What each widget covers, in board cells.
    private static func cells(_ sizes: [WidgetSize], columns: Int) -> [CGRect] {
        zip(sizes, pack(sizes, columns: columns)).map { size, cell in
            CGRect(x: cell.column, y: cell.row, width: Double(size.sub.w) / Double(WidgetSize.subColumns),
                   height: Double(size.sub.h) / Double(WidgetSize.subRows))
        }
    }

    /// The saved order with `id` put right after the widget it follows on the board.
    /// Saved widgets that have no room keep their place.
    static func saved(_ ids: [String], placing id: String, in board: [String]) -> [String] {
        var out = ids.filter { $0 != id }
        let before = board.firstIndex(of: id).flatMap { $0 > 0 ? board[$0 - 1] : nil }
        out.insert(id, at: before.flatMap(out.firstIndex(of:)).map { $0 + 1 } ?? 0)
        return out
    }

    /// Whole board cells nothing covers.
    static func emptyCells(_ sizes: [WidgetSize], columns: Int, rows: Int) -> [(column: Int, row: Int)] {
        let taken = cells(sizes, columns: columns).map { $0.insetBy(dx: 0.01, dy: 0.01) }
        return (0..<rows).flatMap { r in (0..<columns).map { (column: $0, row: r) } }.filter { c in
            !taken.contains { $0.intersects(CGRect(x: c.column, y: c.row, width: 1, height: 1)) }
        }
    }

    /// Whether these widgets, packed in order, all fit in `rows` rows.
    static func fits(_ sizes: [WidgetSize], columns: Int, rows: Int) -> Bool {
        zip(sizes, pack(sizes, columns: columns)).allSatisfy { size, cell in
            cell.row + Double(size.sub.h) / Double(WidgetSize.subRows) <= Double(rows)
        }
    }

    /// Top-left of each item, in board cells (Minis land on fractions), packed into `columns` columns:
    /// each takes the first gap it fits, row by row. Packing runs on sub-cells; only Minis may sit off the whole-cell grid.
    static func pack(_ sizes: [WidgetSize], columns: Int) -> [(column: Double, row: Double)] {
        let kx = WidgetSize.subColumns, ky = WidgetSize.subRows, cols = columns * kx
        var taken = Set<Int>()
        return sizes.map { size in
            let w = min(size.sub.w, cols), h = size.sub.h
            let sx = size == .mini ? 1 : kx, sy = size == .mini ? 1 : ky
            var row = 0
            while true {
                for col in stride(from: 0, through: cols - w, by: sx) {
                    let cells = (row..<row + h).flatMap { r in (col..<col + w).map { r * cols + $0 } }
                    if cells.allSatisfy({ !taken.contains($0) }) {
                        taken.formUnion(cells)
                        return (Double(col) / Double(kx), Double(row) / Double(ky))
                    }
                }
                row += sy
            }
        }
    }
}

/// Home: a board of widgets the user picks and sizes, like Apple's widgets.
struct WidgetBoard: View {
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(ExtensionStore.self) private var extensions
    @Environment(NetworkMonitor.self) private var network

    nonisolated static let columns = 5
    /// 2 or 3, from Settings ▸ Island ▸ Home rows.
    nonisolated static var rows: Int { min(max(UserDefaults.standard.integer(forKey: "homeRows"), 2), 3) }
    nonisolated static let rowHeight: CGFloat = 110
    nonisolated static let gap: CGFloat = 8
    /// Height of one board sub-cell (half a row).
    nonisolated static var unitHeight: CGFloat { (rowHeight - gap * CGFloat(WidgetSize.subRows - 1)) / CGFloat(WidgetSize.subRows) }
    /// Points covered by `n` sub-cells of `unit` points with gaps between them.
    nonisolated static func span(_ n: CGFloat, unit: CGFloat) -> CGFloat { max(n * unit + (n - 1) * gap, 0) }

    /// Board cells these widgets cover once packed (columns, rows); an empty board shows a Medium "Add" tile.
    static func usedSpan(_ sizes: [WidgetSize]) -> CGSize {
        guard !sizes.isEmpty else { return CGSize(width: 2, height: 1) }
        let kx = CGFloat(WidgetSize.subColumns), ky = CGFloat(WidgetSize.subRows)
        return zip(sizes, HomeWidget.pack(sizes, columns: columns)).reduce(.zero) { span, item in
            let (size, cell) = item
            return CGSize(width: max(span.width, cell.column + CGFloat(min(size.sub.w, columns * WidgetSize.subColumns)) / kx),
                          height: max(span.height, cell.row + CGFloat(size.sub.h) / ky))
        }
    }

    /// The saved widgets that fit on the board, in order: Home never scrolls.
    @MainActor static func placed(settings: AppSettings, available: [HomeWidget]) -> [(widget: HomeWidget, size: WidgetSize)] {
        var out: [(widget: HomeWidget, size: WidgetSize)] = []
        for id in settings.homeWidgets {
            guard let w = available.first(where: { $0.id == id }) else { continue }
            let size = w.size(in: settings.homeWidgetSizes)
            if fits(out.map(\.size) + [size]) { out.append((w, size)) }
        }
        return out
    }

    static func fits(_ sizes: [WidgetSize]) -> Bool { HomeWidget.fits(sizes, columns: columns, rows: rows) }

    /// Simple widgets (a number, a ring, a face) that just grow with their card:
    /// at Large and Extra Large they draw their Small / Medium layout, scaled up to fill.
    static let growsWithSize: Set<String> = ["time", "day", "progress", "temperature", "quote", "countdown", "flipClock",
                                              "water", "clock", "battery", "timer", "sun", "ai", "pomodoro"]
    /// Of those, the ones whose Small layout also suits a Tall card, and how much bigger it draws there.
    private static let tallDrawsSmall: [String: CGFloat] = ["time": 1, "water": 1.4, "clock": 1, "timer": 1.7, "sun": 1.25, "ai": 1.25]
    /// How much bigger the text-and-icon widgets draw, so they fill their card: small, medium, wide, tall, large, extra large.
    /// Widgets not listed size themselves to the card.
    private static let zoom: [String: [CGFloat]] = [
        "notes": [1.15, 1.25, 1.25, 1.25, 1.6, 1.8], "clipboard": [1.15, 1.2, 1.2, 1.2, 1.5, 1.6],
        "shelf": [1.2, 1.25, 1.35, 1.2, 1.8, 2], "devices": [1.2, 1.35, 1.35, 1.2, 1.8, 2], "drives": [1.2, 1.35, 1.35, 1.2, 1.8, 2],
        "focus": [1.25, 1.35, 1.35, 1.4, 2, 2.2], "live": [1, 1.08, 1.08, 1.1, 1.6, 1.8], "network": [1.3, 1.7, 1.8, 1.3, 2.2, 2.4],
        "messages": [1.1, 1.2, 1.2, 1.1, 1.4, 1.6], "meeting": [1.15, 1.3, 1.3, 1.15, 1.8, 2], "stocks": [1.1, 1.1, 1.1, 1.05, 1.15, 1.15],
        "appVolume": [1.1, 1.2, 1.2, 1.15, 1.6, 1.7], "forecast": [1.05, 1.1, 1.1, 1.15, 1.7, 1.8], "worldClock": [1, 1, 1, 1, 1.4, 1.5],
    ]

    /// The layout size a widget draws and how much it's scaled up.
    static func presentation(_ id: String, _ size: WidgetSize) -> (size: WidgetSize, scale: CGFloat) {
        if isBare(id, size) { return (size, 1) }
        if let scales = zoom[id], let i = WidgetSize.board.firstIndex(of: size) { return (size, scales[i]) }
        guard growsWithSize.contains(id) else { return (size, 1) }
        switch size {
        case .large: return (.small, 2)          // 2x2 cells drawing a 1x1 layout
        case .extraLarge: return (.medium, 1.5)  // 3x2 drawing 2x1: width limits it to 1.5x
        case .tall: return tallDrawsSmall[id].map { (.small, $0) } ?? (size, 1)
        case .wide where id != "battery" && id != "flipClock" && id != "quote": return (.medium, 1)
        default: return (size, 1)
        }
    }

    /// Tiles that draw their own icon shape: single apps, and the App Folder at Mini.
    static func isBare(_ id: String, _ size: WidgetSize) -> Bool { id.hasPrefix(HomeWidget.appPrefix) || (id == "apps" && size == .mini) }
    /// The one flat fill every boxed widget uses.
    static let cardFill = Color.white.opacity(0.06)

    /// Widgets that paint their own background edge to edge.
    static func isFullBleed(_ id: String) -> Bool { fullBleed.contains(id) || id.hasPrefix(HomeWidget.appPrefix) }
    static let fullBleed: Set<String> = ["musicVinyl", "musicPoster", "lyrics", "waveform", "weatherSky", "photo"]

    @State private var drag = WidgetDrag()
    @GestureState private var dragging = false

    var body: some View {
        let _ = settings.homeRows   // re-pack when the row count changes
        let available = HomeWidget.available(settings: settings, extensions: extensions.extensions)
        let placed = Self.placed(settings: settings, available: available)
        let geometry = model.geometry, editing = model.editingWidgets, scale = geometry.editorScale
        // While something is dragged, the board already shows where it would land.
        // Off the board its tile stays put: taking the view away would cancel the drag.
        let shown = drag.widget.flatMap { w in drag.slot.map { Self.arrange(placed, w, drag.size, at: $0, over: drag.over) } } ?? placed
        VStack(alignment: .leading, spacing: IslandGeometry.editorGap) {
            WidgetGrid(columns: Self.columns, gap: Self.gap, rowHeight: Self.rowHeight, unitWidth: geometry.homeUnitWidth) {
                ForEach(Array(shown.enumerated()), id: \.element.widget.id) { index, item in
                    // Sizes this widget could switch to without pushing anything off the board.
                    let fitting = item.widget.sizes.filter { s in
                        var sizes = shown.map(\.size); sizes[index] = s; return Self.fits(sizes)
                    }
                    WidgetTile(widget: item.widget, size: item.size, fittingSizes: fitting, editing: editing,
                               controlScale: 1 / scale, lifted: drag.widget?.id == item.widget.id, leaving: drag.slot == nil)
                        .gesture(dragGesture(item.widget, item.size, placed), including: editing ? .all : .subviews)
                        .modifier(TileEntrance(index: index))
                        .layoutValue(key: WidgetSizeKey.self, value: item.size)
                        .transition(AnyTransition(.blurReplace).combined(with: .scale(scale: 0.8)))
                }
                if placed.isEmpty, !editing {
                    Button {
                        withAnimation(settings.morphAnimation) { model.editingWidgets = true }
                    } label: {
                        Tile { Label("Add Widgets", systemImage: "plus").font(DS.title).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    }
                    .buttonStyle(.plainHit)
                    .layoutValue(key: WidgetSizeKey.self, value: .medium)
                }
            }
            .animation(settings.morphAnimation, value: settings.homeWidgets)
            .animation(settings.morphAnimation, value: settings.homeWidgetSizes)
            // The editor shows the whole board, a little smaller, with its free cells marked.
            .frame(width: editing ? geometry.homeBoardInner : nil, height: editing ? geometry.homeBoardHeight : nil, alignment: .topLeading)
            .background {
                if editing { EmptyCells(sizes: shown.map(\.size)).transition(.opacity) }
            }
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: editing ? geometry.homeBoardInner * scale : nil, height: editing ? geometry.homeBoardHeight * scale : nil,
                   alignment: .topLeading)
            if editing {
                WidgetGallery(widgets: available, placed: placed,
                              toggle: { toggle($0, $1, placed) },
                              drag: { dragGesture($0, $1, placed) })
                    .frame(height: IslandGeometry.galleryHeight)
                    .transition(.opacity.combined(with: .offset(y: 24)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topLeading) { WidgetDragGhost(drag: drag, scale: scale) }
        .coordinateSpace(.named(WidgetDrag.space))
        .onChange(of: Self.usedSpan(placed.map(\.size)), initial: true) { _, span in
            withAnimation(settings.morphAnimation) { model.homeSpan = span }
        }
        // Also clears a drag the system cancelled, which never reaches onEnded.
        .onChange(of: dragging) { _, on in
            if !on { withAnimation(settings.morphAnimation) { drag.widget = nil; drag.slot = nil; drag.over = nil } }
        }
        .task { await Task.afterIslandOpens(); network.refreshSignal() }
    }

    // MARK: Editing

    /// Adds a widget at the end of the board, or takes it off.
    private func toggle(_ widget: HomeWidget, _ size: WidgetSize, _ placed: [(widget: HomeWidget, size: WidgetSize)]) {
        if placed.contains(where: { $0.widget.id == widget.id }) {
            withAnimation(settings.morphAnimation) { settings.homeWidgets.removeAll { $0 == widget.id } }
        } else {
            commit(widget, Self.arrange(placed, widget, size, at: placed.count), placed)
        }
    }

    private func commit(_ widget: HomeWidget, _ board: [(widget: HomeWidget, size: WidgetSize)], _ before: [(widget: HomeWidget, size: WidgetSize)]) {
        guard let size = board.first(where: { $0.widget.id == widget.id })?.size else { return }
        let ids = board.map(\.widget.id), replaced = before.map(\.widget.id).filter { !ids.contains($0) }
        withAnimation(settings.morphAnimation) {
            settings.homeWidgetSizes[widget.id] = size.rawValue
            settings.homeWidgets = HomeWidget.saved(settings.homeWidgets.filter { !replaced.contains($0) }, placing: widget.id, in: ids)
        }
    }

    /// Drags a widget around the board, from the gallery onto it, or off it to remove it.
    private func dragGesture(_ widget: HomeWidget, _ size: WidgetSize, _ placed: [(widget: HomeWidget, size: WidgetSize)]) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(WidgetDrag.space))
            .updating($dragging) { _, on, _ in on = true }
            .onChanged { value in
                let g = model.geometry
                // Board cells under the pointer.
                let cell = CGPoint(x: value.location.x / g.editorScale / (g.homeColumnWidth + Self.gap),
                                   y: value.location.y / g.editorScale / (Self.rowHeight + Self.gap))
                let over = cell.x >= 0 && cell.y >= 0 && cell.x < CGFloat(Self.columns) && cell.y < CGFloat(Self.rows)
                let others = placed.filter { $0.widget.id != widget.id }.map(\.size)
                let slot = over ? HomeWidget.slot(at: cell, among: others, columns: Self.columns) : nil
                let under = over ? HomeWidget.hit(cell, among: others, columns: Self.columns) : nil
                drag.location = value.location
                guard drag.widget?.id != widget.id || drag.slot != slot || drag.over != under else { return }
                if slot != nil { Haptics.tap(settings.haptics) }
                withAnimation(settings.morphAnimation) { drag.size = size; drag.widget = widget; drag.onBoard = others.count < placed.count; drag.slot = slot; drag.over = under }
            }
            .onEnded { _ in
                let slot = drag.slot, under = drag.over
                withAnimation(settings.morphAnimation) { drag.widget = nil; drag.slot = nil; drag.over = nil }
                if let slot {
                    commit(widget, Self.arrange(placed, widget, size, at: slot, over: under), placed)
                } else {
                    withAnimation(settings.morphAnimation) { settings.homeWidgets.removeAll { $0 == widget.id } }
                }
            }
    }

    /// The board with `widget` at `slot` among the others: there if everything still fits, else at the end,
    /// else a new one takes the place and size of the widget it is `over`.
    static func arrange(_ placed: [(widget: HomeWidget, size: WidgetSize)], _ widget: HomeWidget, _ size: WidgetSize,
                        at slot: Int, over: Int? = nil) -> [(widget: HomeWidget, size: WidgetSize)] {
        let others = placed.filter { $0.widget.id != widget.id }
        for index in [min(slot, others.count), others.count] {
            var board = others
            board.insert((widget, size), at: index)
            if fits(board.map(\.size)) { return board }
        }
        if others.count == placed.count, let over, others.indices.contains(over), widget.sizes.contains(others[over].size) {
            var board = others
            board[over] = (widget, others[over].size)
            return board
        }
        return placed
    }
}

/// Each widget springs up into place one after another as the island opens.
private struct TileEntrance: ViewModifier {
    let index: Int
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var shown = false

    func body(content: Content) -> some View {
        // Widgets pop in one after another as the island opens; clickable the whole time.
        let on = shown || settings.reduceMotion || SnapshotRenderer.isRendering
        content
            .opacity(on ? 1 : 0)
            .scaleEffect(on ? 1 : 0.9)
            .onAppear {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.72).delay(Double(index) * 0.025)) { shown = true }
            }
    }
}

private struct WidgetSizeKey: LayoutValueKey { static let defaultValue = WidgetSize.small }

/// Lays widgets on a grid of equal cells; see `HomeWidget.pack`.
private struct WidgetGrid: Layout {
    var columns: Int
    var gap: CGFloat
    var rowHeight: CGFloat
    /// Sub-cell width from the full board, so cells keep their size when the island hugs fewer columns.
    var unitWidth: CGFloat?

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let kx = CGFloat(WidgetSize.subColumns), ky = CGFloat(WidgetSize.subRows)
        // Sub-cells, sized so whole cells line up exactly as before.
        let ux = unitWidth ?? (width - gap * (CGFloat(columns) * kx - 1)) / (CGFloat(columns) * kx)
        let uy = (rowHeight - gap * (ky - 1)) / ky
        let sizes = subviews.map { $0[WidgetSizeKey.self] }
        return zip(sizes, HomeWidget.pack(sizes, columns: columns)).map { size, cell in
            let w = CGFloat(min(size.sub.w, columns * WidgetSize.subColumns)), h = CGFloat(size.sub.h)
            return CGRect(x: cell.column * kx * (ux + gap), y: cell.row * ky * (uy + gap),
                          width: ux * w + gap * (w - 1), height: uy * h + gap * (h - 1))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, f) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }
}

/// A widget as the board draws it.
struct WidgetFace: View {
    let widget: HomeWidget
    let size: WidgetSize
    @Environment(AppSettings.self) private var settings

    var body: some View {
        WidgetSurface(fullBleed: WidgetBoard.isFullBleed(widget.id), bare: WidgetBoard.isBare(widget.id, size), style: WidgetCardStyle(rawValue: settings.homeWidgetStyles[widget.id] ?? "") ?? .auto) {
            // minHeight 0: without it the frame grows to fit tall content instead of clipping it.
            let look = WidgetBoard.presentation(widget.id, size)
            WidgetContent(widget: widget, size: look.size)
                .modifier(WidgetZoom(scale: look.scale))
                .clipped()
                .environment(\.bareControls, true)
        }
    }
}

/// A widget in its card. In the editor it gets remove, size and style controls instead of its own taps.
private struct WidgetTile: View {
    let widget: HomeWidget
    let size: WidgetSize
    let fittingSizes: [WidgetSize]
    let editing: Bool
    /// Undoes the editor's smaller board, so the controls keep their size.
    let controlScale: CGFloat
    /// Being dragged: only its landing spot shows here.
    let lifted: Bool
    /// Dragged off the board: letting go removes it.
    let leaving: Bool
    @Environment(AppSettings.self) private var settings
    @State private var wiggle = false

    var body: some View {
        WidgetFace(widget: widget, size: size).allowsHitTesting(!editing)
        .opacity(lifted ? 0 : 1)
        .background {
            if editing {
                let shape = RoundedRectangle(cornerRadius: settings.widgetCorner, style: .continuous)
                shape.fill(lifted && !leaving ? Color.accent.opacity(0.22) : .white.opacity(lifted ? 0.03 : 0.07))
                    .overlay { if lifted, !leaving { shape.strokeBorder(Color.accent, lineWidth: 2) } }
            }
        }
        .contentShape(Rectangle())
        .rotationEffect(.degrees(editing && wiggle && !lifted && !settings.reduceMotion ? 0.4 : 0))
        .animation(editing && !settings.reduceMotion ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true) : .default, value: wiggle)
        .onChange(of: editing, initial: true) { _, on in wiggle = on }
        .overlay(alignment: .topLeading) {
            if editing, !lifted {
                Button { settings.homeWidgets.removeAll { $0 == widget.id } } label: {
                    Image(systemName: "minus").font(.system(size: 9, weight: .heavy)).foregroundStyle(.black)
                        .frame(width: 18, height: 18).background(Circle().fill(Color(white: 0.85)))
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                }
                .buttonStyle(.plainHit).scaleEffect(controlScale).offset(x: -5, y: -5)
                .help("Remove \(widget.title)").accessibilityLabel("Remove \(widget.title)")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if editing, !lifted {
                HStack(spacing: 3) {
                    if widget.sizes.count > 1 {
                        Menu {
                            ForEach(widget.sizes, id: \.self) { s in
                                Button { settings.homeWidgetSizes[widget.id] = s.rawValue } label: {
                                    if s == size { Label(s.title, systemImage: "checkmark") } else { Text(s.title) }
                                }
                                .disabled(!fittingSizes.contains(s))
                            }
                        } label: {
                            Text(size.letter).font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(Color(white: 0.24)))
                        }
                        .menuStyle(.button).buttonStyle(PressableStyle()).menuIndicator(.hidden).fixedSize()
                        .help("Widget size").accessibilityLabel("\(widget.title) size, \(size.title)")
                    }
                    if size != .mini, !WidgetBoard.isFullBleed(widget.id) { styleMenu }
                }
                .scaleEffect(controlScale, anchor: .bottomTrailing)
                .padding(size == .mini ? 0 : 6)
                .offset(x: size == .mini ? 6 : 0, y: size == .mini ? 6 : 0)
                .transition(.opacity)
            }
        }
        .accessibilityAction(named: "Move Earlier") { move(-1) }
        .accessibilityAction(named: "Move Later") { move(1) }
    }

    private func move(_ offset: Int) {
        guard editing else { return }
        settings.homeWidgets = HomeWidget.move(settings.homeWidgets, widget.id, by: offset)
    }

    /// Card look for this widget: glass, dark, black, clear, or a colour.
    private var styleMenu: some View {
        let current = WidgetCardStyle(rawValue: settings.homeWidgetStyles[widget.id] ?? "") ?? .auto
        return Menu {
            ForEach(WidgetCardStyle.allCases, id: \.self) { style in
                Button { settings.homeWidgetStyles[widget.id] = style == .auto ? nil : style.rawValue } label: {
                    if style == current { Label(style.title, systemImage: "checkmark") } else { Text(style.title) }
                }
                if style == .clear { Divider() }
            }
        } label: {
            Image(systemName: "paintbrush.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(current.color ?? Color(white: 0.24)))
        }
        .menuStyle(.button).buttonStyle(PressableStyle()).menuIndicator(.hidden).fixedSize()
        .help("Card style").accessibilityLabel("\(widget.title) card style, \(current.title)")
    }
}

/// A widget's card: Apple-style dark rounded rectangle. Full-bleed cards paint their own background.
struct WidgetSurface<Content: View>: View {
    var fullBleed = false
    var bare = false
    var style: WidgetCardStyle = .auto
    @ViewBuilder var content: Content
    @Environment(AppSettings.self) private var settings
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: settings.widgetCorner, style: .continuous) }

    /// What this card actually draws once "Auto" follows the Translucent setting.
    private var resolved: WidgetCardStyle {
        style == .auto ? .clear : style
    }

    var body: some View {
        // App icons draw their own shape: no card, clip or rim.
        if bare { content } else { surface }
    }

    @ViewBuilder private var surface: some View {
        let card = content
            .padding(fullBleed ? 0 : resolved == .clear ? 8 : 10)   // no card to keep clear of: use the room
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        Group {
            if fullBleed {
                card
            } else {
                switch resolved {
                case .glass: card.modifier(GlassPanel(radius: settings.widgetCorner))   // real Liquid Glass
                case .clear: card
                case .black: card.background(shape.fill(Color.black))
                // Minimal: one flat, barely-there fill; the content does the talking.
                case .dark, .auto: card.background(shape.fill(WidgetBoard.cardFill))
                default:
                    let c = resolved.color ?? .gray
                    card.background(shape.fill(c.opacity(0.3)))
                }
            }
        }
            .clipShape(shape)
            // Taps stop at the card's edge too (clipping alone only trims the drawing).
            .contentShape(shape)
            // Drawn edge for the opaque and full-bleed cards; the glass cards light their own edge.
            .overlay {
                if fullBleed {
                    SpecularRim(shape: shape)   // picture cards get the same glass rim light
                } else if resolved == .black {
                    shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.5)   // only black needs an edge to read
                }
            }
    }
}

/// Draws a widget's content bigger: it lays out in a smaller box, then scales up to fill the card,
/// so text, numbers and icons all grow together without any widget re-doing its layout.
struct WidgetZoom: ViewModifier {
    var scale: CGFloat

    func body(content: Content) -> some View {
        if scale != 1 {
            GeometryReader { geo in
                content
                    .frame(width: geo.size.width / scale, height: geo.size.height / scale, alignment: .leading)
                    .scaleEffect(scale, anchor: .topLeading)
            }
        } else {
            content.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// How a widget's card is drawn. Auto follows Settings ▸ Translucent widgets.
enum WidgetCardStyle: String, CaseIterable, Sendable {
    case auto, glass, dark, black, clear
    case blue, indigo, purple, teal, mint, green, yellow, red, graphite

    var title: String { self == .auto ? "Automatic" : rawValue.capitalized }

    /// Fill colour for the tinted styles (and the menu's swatch).
    var color: Color? {
        switch self {
        case .blue: .accentBlue
        case .indigo: .indigo
        case .purple: .purple
        case .teal: .teal
        case .mint: .mint
        case .green: .green
        case .yellow: .yellow
        case .red: .red
        case .graphite: Color(white: 0.42)
        default: nil
        }
    }
}

/// A widget's app-style icon: its symbol on a rounded square of its colour.
struct WidgetIcon: View {
    let widget: HomeWidget
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: widget.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill((widget.tint == .accent ? Color(white: 0.36) : widget.tint).gradient))
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }
}

/// What a widget shows. Each one reuses its feature's service and, where one exists, its view.
struct WidgetContent: View {
    let widget: HomeWidget
    let size: WidgetSize
    @Environment(IslandModel.self) private var model
    @Environment(AppServices.self) private var services
    @Environment(AppSettings.self) private var settings
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(CalendarService.self) private var calendar
    @Environment(WeatherService.self) private var weather
    @Environment(BatteryMonitor.self) private var battery
    @Environment(TimerStore.self) private var timers
    @Environment(BluetoothMonitor.self) private var bluetooth
    @Environment(DrivesMonitor.self) private var drives
    @Environment(NotesStore.self) private var notes
    @Environment(PrivateLock.self) private var lock
    @Environment(ClipboardHistory.self) private var clipboard
    @Environment(FileShelf.self) private var shelf
    @Environment(FocusService.self) private var focus
    @Environment(AIUsageMonitor.self) private var aiUsage
    @Environment(ExtensionStore.self) private var extensions
    @Environment(ExtensionDataService.self) private var extensionData

    var body: some View {
        switch widget.id {
        case "clock": ClockWidget(size: size)
        case "stocks": StocksWidget(size: size)
        case "flipClock": FlipClockWidget(size: size)
        case "countdown": CountdownWidget(size: size)
        case "sliders": SlidersWidget(size: size)
        case "appVolume": AppVolumeWidget(size: size)
        case "water": WaterWidget(size: size)
        case "quote": QuoteWidget(size: size)
        case "messages": MessagesWidget(size: size)
        case "meeting": MeetingWidget(size: size)
        case "worldClock": WorldClockWidget(size: size)
        case "day": DayWidget()
        case "musicVinyl": VinylWidget(size: size)
        case "musicPoster": PosterWidget(size: size)
        case "weatherSky": SkyWidget(size: size)
        case "lyrics": LyricsWidget(size: size)
        case "sun": SunWidget(size: size)
        case "dots": DotsWidget(size: size)
        case "weatherWords": WeatherWordsWidget(size: size)
        case "waveform": WaveformWidget(size: size)
        case "progress": ProgressWidget(size: size)
        case "nextEvent": NextEventWidget(size: size)
        case "pomodoro": FocusTimerWidget(size: size)
        case "temperature": TemperatureWidget()
        case "forecast": ForecastWidget(size: size)
        case "photo": PhotoWidget()
        case "rain": RainWidget(size: size)
        case "stopwatch": StopwatchWidget(size: size)
        case "calculator": CalculatorWidget()
        case "apps": AppsWidget(size: size)
        case "drives": DrivesWidget(size: size)
        case "time": TimeWidget(size: size)
        case "music": MusicWidget(size: size)
        case "upNext": CalendarWidget(size: size)
        case "weather": WeatherWidget(size: size)
        case "month": MonthWidget(size: size)
        case "battery": BatteriesWidget(size: size)
        case "controls": ControlToggles(size: size)
        case "system": SystemStatsView()
        case "network": NetworkStatus()
        case "timer": TimerWidget(size: size)
        case "notes": NotesWidget(size: size)
        case "clipboard": ClipboardWidget(size: size)
        case "shelf": ShelfWidget(size: size)
        case "devices":
            VStack(alignment: .leading, spacing: 8) {
                header(nil)
                DevicesList()
                if (!settings.bluetoothEnabled || bluetooth.connected.isEmpty) && (!settings.drivesEnabled || drives.drives.isEmpty) {
                    Spacer(minLength: 0)
                    detail("No devices connected")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case "focus": focusTile
        case "live": live
        case "ai": AIUsageWidget(size: size)
        default:
            if widget.id.hasPrefix(HomeWidget.appPrefix) { AppIconWidget(id: String(widget.id.dropFirst(HomeWidget.appPrefix.count))) } else { extensionTile }
        }
    }

    /// Title row shared by the simple widgets; tapping it opens the feature's page.
    private func header(_ tab: IslandTab?) -> some View {
        WidgetLabel(title: widget.title, symbol: widget.symbol, tint: widget.tint, tab: tab)
    }

    private func big(_ text: String) -> some View {
        Text(text).font(DS.numerals(22)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(DS.caption).foregroundStyle(Color.secondaryText).lineLimit(1)
    }

    private var focusTile: some View {
        let on = focus.isFocused == true
        return Button { Task { _ = await focus.toggleDoNotDisturb() } } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "moon.fill").font(.system(size: 18)).foregroundStyle(on ? .indigo : .white.opacity(0.5))
                Spacer(minLength: 0)
                Text(widget.title).font(DS.body).lineLimit(1)
                detail(on ? "On" : "Off")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plainHit)
        .accessibilityLabel("Do Not Disturb, \(on ? "on" : "off")")
    }

    private var live: some View {
        let activities = services.activities
        return VStack(alignment: .leading, spacing: 5) {
            header(.activity)
            CommunicationStrip()
            if activities.isEmpty { detail("Nothing running") }
            ForEach(activities.prefix(3)) { activity in
                Button { model.select(activity.tab) } label: {
                    HStack(spacing: 8) {
                        ActivityGlyph(activity: activity, size: 14).frame(width: 18)
                        Text(activity.title).font(DS.body).lineLimit(1)
                        Spacer(minLength: 4)
                        ActivityValue(activity: activity).font(.system(size: 11))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plainHit)
            }
        }
    }

    @ViewBuilder private var extensionTile: some View {
        let id = widget.id.dropFirst(HomeWidget.extensionPrefix.count)
        if let ext = extensions.extensions.first(where: { $0.id.uuidString == id }) {
            // The same renderer as the Extensions tab, clipped to the tile.
            ExtensionView(ext: ext, doc: extensionData.entry(ext.id).doc)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
    }
}

