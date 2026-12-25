// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

// More Home widgets: apps, lyrics, sun, rain, calculator, stopwatch and drives.

// MARK: - Lyrics

/// The lyric line playing now, if the song has synced lyrics.
struct LyricLine: View {
    var fontSize: CGFloat = 12.5
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(LyricsService.self) private var lyrics

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 0.5)) { context in
            if let line = lyrics.line(at: nowPlaying.elapsed(at: context.date)) {
                Text(line)
                    .font(.system(size: fontSize, weight: .semibold))
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.3), value: line)
            }
        }
    }
}

/// Synced lyrics: the line playing now big, the lines around it faded.
struct LyricsWidget: View {
    let size: WidgetSize
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(LyricsService.self) private var lyrics
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { model.select(.music) } label: {
            TimelineView(.periodic(from: .timelineAnchor, by: 0.5)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "quote.bubble.fill").font(.system(size: 11, weight: .semibold))
                        Text((nowPlaying.track?.title ?? "Lyrics").uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.5).lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                    lines(at: nowPlaying.elapsed(at: context.date))
                    Spacer(minLength: 0)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(ArtworkWash())
        }
        .buttonStyle(.plainHit)
    }

    @ViewBuilder private func lines(at time: TimeInterval?) -> some View {
        let big: CGFloat = switch size { case .small, .mini: 16; case .medium, .tall: 21; case .wide: 24; case .large: 26; case .extraLarge: 30 }
        let rest = max(13, big * 0.68)
        if case .synced(let all) = lyrics.state, let time, let i = LyricsService.index(in: all, at: time + 0.2) {
            let after = size.rows == 2 ? 2 : 1
            VStack(alignment: .leading, spacing: 5) {
                if size.rows == 2, i > 0 { line(all[i - 1].text, rest, 0.35) }
                line(all[i].text.isEmpty ? "♪" : all[i].text, big, 1)
                ForEach(Array(all[(i + 1)..<min(all.count, i + 1 + after)].enumerated()), id: \.offset) { n, l in
                    line(l.text, rest, 0.45 - Double(n) * 0.1)
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: i)
        } else {
            Text(nowPlaying.track == nil ? "Play a song to see its lyrics." : "No synced lyrics for this song.")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }

    private func line(_ text: String, _ font: CGFloat, _ opacity: Double) -> some View {
        Text(text).font(.system(size: font, weight: .bold)).foregroundStyle(.white.opacity(opacity))
            .lineLimit(2).minimumScaleFactor(0.8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Apps

/// The apps, folders and shortcuts from the Launcher, one click away.
/// App Folder: your Launcher apps as a grid of icons in one tile, like a folder on the Dock.
/// At Mini it's a 3x3 grid of tiny icons; bigger sizes show bigger icons.
struct AppsWidget: View {
    let size: WidgetSize
    @Environment(Launcher.self) private var launcher

    var body: some View {
        GeometryReader { geo in
            let apps = launcher.items.filter { $0.kind != .shortcut }
            if size == .mini {
                // A folder icon: up to nine tiny apps in a frosted squircle, the size of an app icon.
                let s = min(geo.size.width, geo.size.height), pad = s * 0.12, gap = s * 0.05
                let cell = (s - 2 * pad - 2 * gap) / 3
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: gap), count: 3), spacing: gap) {
                    ForEach(apps.prefix(9)) { icon($0, cell) }
                }
                .frame(width: s - 2 * pad, height: s - 2 * pad, alignment: .top)
                .padding(pad)
                .background(RoundedRectangle(cornerRadius: s * 0.24, style: .continuous).fill(.white.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: s * 0.24, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let gap: CGFloat = 10
                let per = max(2, Int((geo.size.width + gap) / 62))
                let side = min((geo.size.width - gap * CGFloat(per - 1)) / CGFloat(per), 52)
                let rows = max(1, Int((geo.size.height + gap) / (side + gap)))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: gap), count: per), spacing: gap) {
                    ForEach(apps.prefix(per * rows)) { icon($0, side) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func icon(_ item: Launcher.Item, _ side: CGFloat) -> some View {
        Button { launcher.run(.item(item)) } label: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.target)).resizable().frame(width: side, height: side)
        }
        .buttonStyle(.plainHit).help(item.name).accessibilityLabel(item.name)
    }
}

/// One app on Home: just its icon, filling the tile. Click opens it.
struct AppIconWidget: View {
    let id: String
    @Environment(Launcher.self) private var launcher
    @Environment(AppSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        if let item = launcher.items.first(where: { $0.id.uuidString == id }) {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                Button { launcher.run(.item(item)) } label: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.target)).resizable()
                        .frame(width: side, height: side)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .scaleEffect(hovering ? 1.06 : 1)
                        .animation(.spring(duration: 0.25, bounce: 0.4), value: hovering)
                }
                .buttonStyle(.plainHit)
                .onHover { hovering = $0 }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .help(item.name).accessibilityLabel("Open \(item.name)")
                .contextMenu {
                    Button("Remove from Home") { settings.homeWidgets.removeAll { $0 == HomeWidget.appPrefix + id } }
                }
            }
        }
    }

    /// The island panel can't host a sheet, so Stitchy activates and shows a normal open panel.
    /// Each chosen app joins the Launcher and lands on Home as its own icon.
    @MainActor static func chooseApps(launcher: Launcher, settings: AppSettings, model: IslandModel) {
        model.collapse()
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Home"
        panel.begin { response in
            guard response == .OK else { return }
            MainActor.assumeIsolated {
                for url in panel.urls {
                    let item = Launcher.Item(kind: .app, name: url.deletingPathExtension().lastPathComponent, target: url.path)
                    launcher.add(item)
                    guard let saved = launcher.items.first(where: { $0.target == item.target }) else { continue }
                    let wid = HomeWidget.appPrefix + saved.id.uuidString
                    if !settings.homeWidgets.contains(wid) {
                        settings.homeWidgetSizes[wid] = WidgetSize.mini.rawValue
                        settings.homeWidgets.append(wid)
                    }
                }
            }
        }
    }
}

// MARK: - Sun

/// Where the sun is between sunrise and sunset, drawn on an arc.
struct SunWidget: View {
    let size: WidgetSize
    @Environment(WeatherService.self) private var weather
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { model.select(.weather) } label: {
            TimelineView(.everyMinute) { context in
                let today = weather.days.first
                VStack(alignment: .leading, spacing: 4) {
                    if let rise = today?.sunrise, let set = today?.sunset {
                        let up = context.date >= rise && context.date <= set
                        let progress = context.date.timeIntervalSince(rise) / set.timeIntervalSince(rise)
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Image(systemName: up ? "sunset.fill" : "sunrise.fill").symbolRenderingMode(.multicolor)
                                    Text(up ? "Sunset" : "Sunrise").font(.system(size: 13, weight: .semibold)).opacity(0.85)
                                }
                                Text((up ? set : rise).formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 25, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                                if size == .medium {
                                    Spacer(minLength: 0)
                                    let day = Duration.seconds(set.timeIntervalSince(rise))
                                    Text(up ? "Rose \(rise.formatted(date: .omitted, time: .shortened))" : "Sets \(set.formatted(date: .omitted, time: .shortened))")
                                    Text("\(day.formatted(.units(allowed: [.hours, .minutes], width: .narrow))) of daylight")
                                    if let uv = today?.uv { Text("UV index \(Int(uv.rounded()))") }
                                }
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            if size == .medium { arc(progress: progress) }
                        }
                        if size == .small { arc(progress: progress) }
                    } else {
                        WidgetLabel(title: "Sun", symbol: "sunrise.fill", tint: .yellow, tab: .weather)
                        Spacer(minLength: 0)
                        Text("Pick a city in Weather.").font(.system(size: 11)).opacity(0.7)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plainHit)
    }

    private func arc(progress: Double) -> some View {
        Canvas { ctx, s in
            let r = min(s.width / 2, s.height) - 8
            let c = CGPoint(x: s.width / 2, y: s.height - 2)
            var path = Path()
            path.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            ctx.stroke(path, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 6]))
            ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: c.y)); $0.addLine(to: CGPoint(x: s.width, y: c.y)) },
                       with: .color(.white.opacity(0.25)), lineWidth: 2)
            let p = min(max(progress, 0), 1)
            let a = Double.pi * (1 + p)
            let sun = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 14, y: sun.y - 14, width: 28, height: 28)),
                     with: .radialGradient(Gradient(colors: [.yellow.opacity(0.6), .clear]), center: sun, startRadius: 0, endRadius: 14))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14)), with: .color(progress > 0 && progress < 1 ? .yellow : .white.opacity(0.6)))
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Rain

/// The chance of rain over the next hours.
struct RainWidget: View {
    let size: WidgetSize
    @Environment(WeatherService.self) private var weather
    @Environment(IslandModel.self) private var model

    var body: some View {
        let hours = Array(weather.hours.prefix(size.columns == 1 ? 6 : 12))
        let peak = hours.max { ($0.rain ?? 0) < ($1.rain ?? 0) }
        Button { model.select(.weather) } label: {
            VStack(alignment: .leading, spacing: 4) {
                WidgetLabel(title: "Rain", symbol: "cloud.rain.fill", tint: .cyan, tab: .weather)
                if let peak, (peak.rain ?? 0) >= 20 {
                    Text("\(peak.rain ?? 0)% at \(peak.time.formatted(.dateTime.hour()))")
                        .font(.system(size: 18, weight: .bold)).lineLimit(1)
                } else {
                    Text(hours.isEmpty ? "No forecast yet" : "No rain expected").font(.system(size: 18, weight: .bold)).minimumScaleFactor(0.7).lineLimit(1)
                }
                HStack(spacing: size == .small ? 5 : 6) {
                    ForEach(hours) { h in
                        VStack(spacing: 3) {
                            // A faint track with the chance filled in from the bottom.
                            GeometryReader { g in
                                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.cyan.opacity(0.14))
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(Color.cyan).frame(height: g.size.height * CGFloat(h.rain ?? 0) / 100)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            if size.rows > 1 {
                                Text(h.time, format: .dateTime.hour(.defaultDigits(amPM: .narrow))).font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color.secondaryText).lineLimit(1).fixedSize()
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(.plainHit)
    }
}

// MARK: - Calculator

/// A pocket calculator.
struct CalculatorWidget: View {
    @State private var display = "0"
    @State private var stored: Double?
    @State private var pending: String?
    @State private var fresh = true

    private let rows: [[String]] = [["AC", "±", "%", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"], ["0", ".", "="]]

    var body: some View {
        VStack(spacing: 5) {
            Spacer(minLength: 0)
            Text(display)
                .font(.system(size: 28, weight: .light, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .contentTransition(.numericText())
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { key in
                        Button { press(key) } label: {
                            Text(key).font(.system(size: 14, weight: .medium))
                                .frame(maxWidth: .infinity, minHeight: 27)
                                .frame(width: key == "0" ? nil : 27)
                                .background(Capsule().fill(color(key)))
                        }
                        .buttonStyle(.plainHit)
                        .frame(maxWidth: key == "0" ? .infinity : 27)
                    }
                }
            }
        }
    }

    private func color(_ key: String) -> Color {
        if ["÷", "×", "−", "+", "="].contains(key) { return pending == key && fresh ? .white.opacity(0.85) : .orange }
        if ["AC", "±", "%"].contains(key) { return Color(white: 0.45) }
        return Color(white: 0.24)
    }

    private var value: Double { Double(display) ?? 0 }

    private func show(_ v: Double) {
        guard v.isFinite else { display = "Error"; return }
        display = v == v.rounded() && abs(v) < 1e12 ? String(Int64(v)) : String(format: "%.8g", v)
    }

    private func press(_ key: String) {
        withAnimation(.snappy(duration: 0.15)) {
            switch key {
            case "0"..."9":
                display = fresh || display == "0" ? key : (display.count < 12 ? display + key : display)
                fresh = false
            case ".":
                if fresh { display = "0."; fresh = false } else if !display.contains(".") { display += "." }
            case "AC": display = "0"; stored = nil; pending = nil; fresh = true
            case "±": show(-value)
            case "%": show(value / 100)
            case "=":
                if let stored, let pending { show(apply(pending, stored, value)) }
                stored = nil; pending = nil; fresh = true
            default:
                if let stored, let pending, !fresh { show(apply(pending, stored, value)) }
                stored = value; pending = key; fresh = true
            }
        }
    }

    private func apply(_ op: String, _ a: Double, _ b: Double) -> Double {
        switch op { case "÷": a / b; case "×": a * b; case "−": a - b; default: a + b }
    }
}

// MARK: - Stopwatch

struct StopwatchWidget: View {
    let size: WidgetSize
    @Environment(TimerStore.self) private var timers

    var body: some View {
        let watch = timers.stopwatch
        TimelineView(.periodic(from: .timelineAnchor, by: watch.isRunning ? 0.1 : 60)) { context in
            GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                WidgetLabel(title: "Stopwatch", symbol: "stopwatch.fill", tint: .yellow, tab: .timer)
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    Text(format(watch.elapsed(at: context.date)))
                        .font(.system(size: min(geo.size.height * 0.4, geo.size.width * 0.2, 96), weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 4)
                    if size == .medium, let lap = watch.laps.first {
                        Text("Lap \(watch.laps.count)  \(format(lap))").font(.system(size: 14, weight: .medium).monospacedDigit()).foregroundStyle(Color.secondaryText)
                    }
                }
                HStack(spacing: 8) {
                    IconButton(symbol: watch.isRunning ? "pause.fill" : "play.fill", size: size.rows > 1 ? 26 : 17, diameter: size.rows > 1 ? 40 : 28,
                               help: watch.isRunning ? "Pause" : "Start") { watch.isRunning ? watch.pause() : watch.start() }
                    if size == .medium || watch.isActive {
                        IconButton(symbol: watch.isRunning ? "flag.fill" : "arrow.counterclockwise", size: size.rows > 1 ? 24 : 16, diameter: size.rows > 1 ? 40 : 28,
                                   help: watch.isRunning ? "Lap" : "Reset") { watch.isRunning ? watch.lap() : watch.reset() }
                            .disabled(!watch.isActive)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private func format(_ t: TimeInterval) -> String {
        let cs = Int((t * 100).rounded(.down))
        let m = cs / 6000, s = cs / 100 % 60, c = cs % 100
        return m >= 60 ? String(format: "%d:%02d:%02d", m / 60, m % 60, s) : String(format: "%02d:%02d.%02d", m, s, c)
    }
}

// MARK: - Drives

/// Mounted external drives, each with an eject button.
struct DrivesWidget: View {
    let size: WidgetSize
    @Environment(DrivesMonitor.self) private var drives

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetLabel(title: "Drives", symbol: "externaldrive.fill", tint: Color(white: 0.45), tab: .tools)
            if drives.drives.isEmpty {
                Spacer(minLength: 0)
                Text("No drives connected").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.secondaryText)
            } else {
                ForEach(drives.drives.prefix(size == .small ? 1 : 2)) { drive in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: drive.id.path)).resizable().frame(width: 26, height: 26)
                        Text(drive.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 2)
                        IconButton(symbol: "eject.fill", size: 9, diameter: 22, help: "Eject \(drive.name)") { drives.eject(drive) }
                            .disabled(drives.ejecting.contains(drive.id))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Photo

/// A picture of your choice, edge to edge.
struct PhotoWidget: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if let picture = NSImage(contentsOfFile: settings.photoWidgetPath) {
            Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .contextMenu { Button("Choose Another Photo…", action: choose) }
                .accessibilityLabel("Photo")
        } else {
            Button(action: choose) {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.plus").font(.system(size: 22))
                    Text("Choose a Photo").font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
            }
            .buttonStyle(.plainHit)
        }
    }

    private func choose() {
        NSApp.activate()
        if let path = choosePicture() { settings.photoWidgetPath = path }
    }
}

// MARK: - Temperature

/// Just the temperature, big, on the sky's colour.
struct TemperatureWidget: View {
    @Environment(WeatherService.self) private var weather
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { model.select(.weather) } label: {
            GeometryReader { geo in
            let big = min(geo.size.height * 0.68, geo.size.width * 0.42, 150)
            VStack(alignment: .leading, spacing: 0) {
                Text(weather.place?.name ?? "Weather").font(.system(size: max(12, big * 0.2), weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                HStack(alignment: .lastTextBaseline) {
                    Text(weather.current.map { "\(Int($0.temperature.rounded()))°" } ?? "—")
                        .font(.system(size: big, weight: .regular)).lineLimit(1).minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                    if let c = weather.current {
                        Image(systemName: WeatherService.describe(c.code, isDay: c.isDay).symbol)
                            .symbolRenderingMode(.multicolor).font(.system(size: max(20, big * 0.4)))
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .buttonStyle(.plainHit)
    }
}

// MARK: - Forecast

/// The next days: a row each (Tall) or a column each (Medium, Wide).
struct ForecastWidget: View {
    let size: WidgetSize
    @Environment(WeatherService.self) private var weather
    @Environment(IslandModel.self) private var model

    var body: some View {
        let days = Array(weather.days.prefix(size == .medium ? 4 : 6))
        Button { model.select(.weather) } label: {
            Group {
                if days.isEmpty {
                    Text("Pick a city in Weather.").font(.system(size: 11)).opacity(0.75)
                } else if size == .tall {
                    VStack(spacing: 0) {
                        ForEach(days) { d in
                            HStack(spacing: 6) {
                                Text(name(d.date)).frame(width: 34, alignment: .leading)
                                Image(systemName: WeatherService.describe(d.code).symbol).symbolRenderingMode(.multicolor).frame(width: 18)
                                Spacer(minLength: 0)
                                Text("\(Int(d.low.rounded()))°").opacity(0.65)
                                Text("\(Int(d.high.rounded()))°").frame(width: 28, alignment: .trailing)
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                } else {
                    HStack(spacing: 0) {
                        ForEach(days) { d in
                            VStack(spacing: 3) {
                                Text(name(d.date)).opacity(0.85)
                                Image(systemName: WeatherService.describe(d.code).symbol).symbolRenderingMode(.multicolor).font(.system(size: 21))
                                    .frame(height: 24)
                                Text("\(Int(d.high.rounded()))°")
                                Text("\(Int(d.low.rounded()))°").opacity(0.65)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plainHit)
    }

    private func name(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.weekday(.abbreviated))
    }
}

// MARK: - Waveform

/// The song as a live waveform: bars that dance while it plays.
struct WaveformWidget: View {
    let size: WidgetSize
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(AppSettings.self) private var settings
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { model.select(.music) } label: {
            VStack(alignment: .leading, spacing: 5) {
                if size != .small { TrackTitle(size: size.rows > 1 ? 20 : 16) }
                TimelineView(.animation(minimumInterval: 1 / 24, paused: !nowPlaying.isPlaying || settings.reduceMotion || SnapshotRenderer.isRendering)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let count = size.columns * 14
                    GeometryReader { geo in
                    HStack(alignment: .center, spacing: size.columns > 1 ? 4 : 3) {
                        ForEach(0..<count, id: \.self) { i in
                            let wave = 0.5 + 0.5 * sin(t * (2.2 + Double(i % 5) * 0.7) + Double(i) * 0.9)
                            let level = nowPlaying.isPlaying ? 0.2 + 0.8 * wave : 0.12
                            Capsule().fill(LinearGradient(colors: [.white, nowPlaying.accent.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                                .frame(maxWidth: .infinity).frame(height: max(6, geo.size.height * level))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    }
                    .frame(maxHeight: .infinity)
                }
                if size == .small { TrackTitle() }
            }
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(ZStack { Color(white: 0.08); nowPlaying.accent.opacity(0.18) })
        }
        .buttonStyle(.plainHit)
    }
}

// MARK: - Day progress

/// How much of today, this week and this year has gone by.
struct ProgressWidget: View {
    let size: WidgetSize

    var body: some View {
        TimelineView(.everyMinute) { context in
            let parts: [(String, Double)] = [("Day", fraction(.day, context.date)), ("Week", fraction(.weekOfYear, context.date)),
                                             ("Month", fraction(.month, context.date)), ("Year", fraction(.year, context.date))]
            if size == .small {
                let day = parts[0].1
                HStack(spacing: 12) {
                    ZStack {
                        Circle().inset(by: 5).stroke(.white.opacity(0.12), lineWidth: 10)
                        Circle().inset(by: 5).trim(from: 0, to: day)
                            .stroke(Color.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(Int(day * 100))%").font(.system(size: 23, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    .aspectRatio(1, contentMode: .fit)
                    Text("of today gone").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    ForEach(parts, id: \.0) { name, f in
                        HStack(spacing: 8) {
                            Text(name).font(.system(size: 14, weight: .semibold)).frame(width: 46, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(.white.opacity(0.1))
                                    .overlay(alignment: .leading) { Capsule().fill(Color.accent).frame(width: g.size.width * f) }
                            }
                            .frame(maxHeight: size.rows > 1 ? 28 : 22)
                            Text("\(Int(f * 100))%").font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 40, alignment: .trailing)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func fraction(_ unit: Calendar.Component, _ date: Date) -> Double {
        guard let span = Calendar.current.dateInterval(of: unit, for: date) else { return 0 }
        return min(1, max(0, date.timeIntervalSince(span.start) / span.duration))
    }
}

// MARK: - Next event

/// A countdown to your next event.
struct NextEventWidget: View {
    let size: WidgetSize
    @Environment(CalendarService.self) private var calendar
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { model.select(.calendar) } label: {
            TimelineView(.everyMinute) { context in
                let next = calendar.events.first { !$0.isAllDay && $0.end > context.date }
                GeometryReader { geo in
                let big = min(geo.size.height * 0.33, geo.size.width * 0.17, 64)
                VStack(alignment: .leading, spacing: 1) {
                    WidgetLabel(title: "Next Up", symbol: "calendar.badge.clock", tint: .accent, tab: .calendar)
                    Spacer(minLength: 0)
                    if let next {
                        let minutes = Int(next.start.timeIntervalSince(context.date) / 60)
                        Text(minutes <= 0 ? "Now" : minutes < 60 ? "in \(minutes) min" : "in \(minutes / 60) h \(minutes % 60) min")
                            .font(.system(size: max(20, big), weight: .bold, design: .rounded))
                            .foregroundStyle(next.color).lineLimit(1).minimumScaleFactor(0.7)
                        Text(next.title).font(.system(size: max(15, big * 0.5), weight: .semibold)).lineLimit(size.rows > 1 ? 2 : 1)
                        if size == .medium {
                            Text("\(next.start.formatted(date: .omitted, time: .shortened))\(next.location.map { " · \($0)" } ?? "")")
                                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryText).lineLimit(1)
                        }
                    } else {
                        Text("Nothing else today").font(.system(size: max(13, big * 0.6), weight: .semibold))
                        Text("Enjoy the free time.").font(.system(size: max(11, big * 0.4))).foregroundStyle(Color.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .buttonStyle(.plainHit)
    }
}

// MARK: - Focus

/// The Pomodoro timer as a ring, with today's finished sessions as dots.
struct FocusTimerWidget: View {
    let size: WidgetSize
    @Environment(TimerStore.self) private var timers

    var body: some View {
        let pomodoro = timers.pomodoro
        let timer = pomodoro.timer
        TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
            GeometryReader { geo in
            let ring = min(geo.size.height, size == .medium ? geo.size.width * 0.45 : geo.size.width)
            HStack(spacing: 14) {
                ZStack {
                    Circle().inset(by: 5).stroke(.white.opacity(0.12), lineWidth: 10)
                    Circle().inset(by: 5).trim(from: 0, to: timer.isActive ? 1 - timer.fraction(at: context.date) : 1)
                        .stroke(Color.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text(timer.isActive ? TimerService.describe(timer.remaining(at: context.date)) : "\(Int(pomodoro.minutes(for: .focus)))m")
                        .font(.system(size: max(13, ring * 0.25), weight: .bold, design: .rounded)).monospacedDigit()
                }
                .frame(width: ring, height: ring)
                if size == .medium {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(pomodoro.phase.title).font(.system(size: 18, weight: .bold))
                        HStack(spacing: 4) {
                            ForEach(0..<pomodoro.sessionsPerCycle, id: \.self) { i in
                                Circle().fill(i < pomodoro.cycleCount % max(1, pomodoro.sessionsPerCycle) ? Color.accent : .white.opacity(0.15))
                                    .frame(width: 10, height: 10)
                            }
                        }
                        Text("\(pomodoro.todayFocusCount) today").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryText)
                        Spacer(minLength: 0)
                        IconButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", size: 22, diameter: 34,
                                   help: timer.isRunning ? "Pause" : "Start Focus") {
                            timer.isRunning ? timer.pause() : (timer.isPaused ? timer.resume() : pomodoro.start())
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Month dots

/// The month as a field of dots: days gone dimmed, today lit, and how many are left.
struct DotsWidget: View {
    let size: WidgetSize

    var body: some View {
        TimelineView(.everyMinute) { context in
            let cal = Calendar.current
            let days = cal.range(of: .day, in: .month, for: context.date)?.count ?? 30
            let today = cal.component(.day, from: context.date)
            // The dots fill the card: as many per row as suits its shape, each as big as fits.
            GeometryReader { geo in
                let footer = max(9, min(geo.size.height * 0.11, geo.size.width * 0.075, 18))
                let gridH = geo.size.height - footer * 1.9
                let perRow = Self.perRow(days: days, width: geo.size.width, height: gridH)
                let rows = (days + perRow - 1) / perRow
                let pitch = min(geo.size.width / CGFloat(perRow), gridH / CGFloat(rows))
                let dot = pitch * 0.62
                VStack(alignment: .leading, spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(0..<rows, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<perRow, id: \.self) { col in
                                    let day = row * perRow + col + 1
                                    Circle()
                                        .fill(day > days ? .clear : day == today ? Color.accent : .white.opacity(day < today ? 0.18 : 0.5))
                                        .frame(width: dot, height: dot)
                                        .scaleEffect(day == today ? 1.2 : 1)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                    .frame(height: gridH)
                    Spacer(minLength: 0)
                    HStack {
                        Text(context.date, format: .dateTime.month(.wide))
                        Spacer()
                        Text("\(days - today) days left")
                    }
                    .font(.system(size: footer, weight: .medium, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(.white.opacity(0.7))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Day \(today) of \(days), \(days - today) days left")
        }
    }

    /// Dots per row that make the dots biggest in this box (between 4 and 16).
    static func perRow(days: Int, width: CGFloat, height: CGFloat) -> Int {
        (4...16).max { a, b in
            let pa = min(width / CGFloat(a), height / CGFloat((days + a - 1) / a))
            let pb = min(width / CGFloat(b), height / CGFloat((days + b - 1) / b))
            return pa < pb
        } ?? 7
    }
}

// MARK: - Weather in words

/// The weather as one sentence, the numbers bright and the words soft.
struct WeatherWordsWidget: View {
    let size: WidgetSize
    @Environment(WeatherService.self) private var weather
    @Environment(IslandModel.self) private var model

    var body: some View {
        Button { model.select(.weather) } label: {
            Group {
                if let c = weather.current {
                    let d = WeatherService.describe(c.code, isDay: c.isDay)
                    // The sentence fills the card: start huge and let it shrink until it fits.
                    GeometryReader { geo in
                        let big = min(geo.size.width * 0.2, geo.size.height * 0.46, 72)
                        ZStack(alignment: .topTrailing) {
                            (bright("\(Int(c.temperature.rounded()))°") + soft(" in ") + bright(weather.place?.name ?? "your area")
                             + soft(", feels ") + bright("\(Int(c.feelsLike.rounded()))°") + soft(". ") + bright(d.text) + soft("."))
                                .font(.system(size: big, weight: .semibold))
                                .lineSpacing(-big * 0.12)
                                .minimumScaleFactor(0.3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(.trailing, big * 1.15)
                            Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.system(size: big * 0.75))
                        }
                    }
                } else {
                    Text("Pick a city in Weather.").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(.plainHit)
    }

    private func bright(_ s: String) -> Text { Text(s).foregroundStyle(.white) }
    private func soft(_ s: String) -> Text { Text(s).foregroundStyle(.white.opacity(0.45)) }
}
