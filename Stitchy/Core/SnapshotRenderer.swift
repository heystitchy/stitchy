// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Development aid: `Stitchy --snapshots <dir>` renders each island state to
/// PNG with ImageRenderer and exits. Used to review the design without a
/// Screen Recording permission. Run the bare binary (not the .app) so no
/// notification permission is requested. A grey band stands in for the
/// menu bar so the attachment to the top edge is visible.
@MainActor
enum SnapshotRenderer {
    private(set) static var isRendering = false

    static let weatherFixture = """
    {"utc_offset_seconds":0,"current":{"temperature_2m":18.6,"apparent_temperature":17.9,"relative_humidity_2m":64,"weather_code":2,"wind_speed_10m":11.0,"is_day":1},
     "hourly":{"time":["2030-01-01T10:00","2030-01-01T11:00","2030-01-01T12:00","2030-01-01T13:00","2030-01-01T14:00","2030-01-01T15:00","2030-01-01T16:00","2030-01-01T17:00"],
     "temperature_2m":[18.6,19.4,20.1,20.8,20.2,19.0,17.6,16.3],"precipitation_probability":[0,5,10,40,65,30,10,0],"weather_code":[2,2,3,61,63,80,2,1]},
     "daily":{"time":["2030-01-01","2030-01-02","2030-01-03","2030-01-04","2030-01-05"],"weather_code":[2,61,0,3,80],
     "temperature_2m_max":[21.0,17.0,24.0,19.0,16.0],"temperature_2m_min":[13.0,11.0,14.0,12.0,9.0],"precipitation_probability_max":[65,90,0,20,70],
     "sunrise":["2030-01-01T07:51","2030-01-02T07:51","2030-01-03T07:51","2030-01-04T07:51","2030-01-05T07:51"],
     "sunset":["2030-01-01T17:26","2030-01-02T17:27","2030-01-03T17:28","2030-01-04T17:29","2030-01-05T17:30"],"uv_index_max":[4.2,2.0,5.5,3.1,1.8]}}
    """

    /// A throwaway copy of the user's settings, so snapshot runs never change the real ones.
    static let scratchDefaults: UserDefaults = {
        let name = "app.stitchy.snapshots"
        let scratch = UserDefaults(suiteName: name)!
        scratch.setPersistentDomain(UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "app.stitchy.Stitchy") ?? [:],
                                    forName: name)
        return scratch
    }()

    /// The pages behind a tab's own switcher, with sample data.
    private static func renderSubPages(_ services: AppServices, to dir: URL) {
        let wasOn = services.settings.clipboardEnabled
        services.settings.clipboardEnabled = true
        defer { services.settings.clipboardEnabled = wasOn }
        for (text, app) in [("#176BFF", "Figma"), ("Remember to book the 9:40 train back on Sunday, window seat if there is one left.", "Notes")] {
            services.clipboard.record(.init(content: .text(text), sourceApp: app))
        }
        page(services, dir, "page-clipboard", .shelf) { ShelfView(mode: .clipboard) }
        services.clipboard.record(.init(content: .text("#176BFF"), sourceApp: "Figma"))
        page(services, dir, "page-clipboard-color", .shelf) { ShelfView(mode: .clipboard) }
        page(services, dir, "page-shelf", .shelf) { ShelfView() }
        let files = services.shelf.items
        services.shelf.clear()
        page(services, dir, "page-shelf-empty", .shelf) { ShelfView() }
        services.island.isDropTargeted = true
        page(services, dir, "page-shelf-drop", .shelf) { ShelfView() }
        services.island.isDropTargeted = false
        services.shelf.add(files.map(\.url))
        page(services, dir, "page-developer", .tools) { ToolsView(mode: .developer) }
        page(services, dir, "page-capture", .tools) { ToolsView(mode: .capture) }
        page(services, dir, "page-calculator", .tools) { ToolsView() }
        page(services, dir, "page-prompter", .tools) { ToolsView(mode: .prompter) }
        page(services, dir, "page-translate", .tools) { ToolsView(mode: .translate) }
        page(services, dir, "page-stopwatch", .timer) { TimersView(mode: .stopwatch) }
        page(services, dir, "page-focus", .timer) { TimersView(mode: .focus) }
        services.timers.stopwatch.pause()
        services.timers.stopwatch.loadPreview(elapsed: 101.4, laps: [83.2, 57.9, 36.1])
        page(services, dir, "page-stopwatch-laps", .timer) { TimersView(mode: .stopwatch) }
        services.timers.stopwatch.reset()
        page(services, dir, "page-stopwatch-idle", .timer) { TimersView(mode: .stopwatch) }
        services.timers.stopwatch.start()
        let pomodoro = services.timers.pomodoro
        pomodoro.loadPreview([0, 0, 1, 1, 1, 2, 4, 4, 5].map {
            .init(phase: .focus, minutes: 25, completedAt: Date().addingTimeInterval(-86_400 * $0))
        }, cycleCount: 2)
        pomodoro.start()
        page(services, dir, "page-focus-running", .timer) { TimersView(mode: .focus) }
        pomodoro.skip()
        page(services, dir, "page-focus-break", .timer) { TimersView(mode: .focus) }
        pomodoro.reset()
    }

    private static func page(_ services: AppServices, _ dir: URL, _ name: String, _ tab: IslandTab, @ViewBuilder _ view: () -> some View) {
        let renderer = ImageRenderer(content: view().frame(width: 424, height: tab.contentHeight, alignment: .top).padding(20)
            .foregroundStyle(.white).background(.black).stitchyEnvironment(services))
        renderer.scale = 2
        guard let tiff = renderer.nsImage?.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    /// Every page of the AI and Storage tabs, with sample data.
    private static func renderAgentsAndStorage(_ s: AppServices, to dir: URL) {
        func page(_ name: String, _ view: some View) {
            let size = CGSize(width: 424, height: IslandTab.agents.contentHeight)
            let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height).padding(18)
                .foregroundStyle(.white).background(.black).environment(\.colorScheme, .dark).stitchyEnvironment(s))
            renderer.scale = 2
            guard let tiff = renderer.nsImage?.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: dir.appendingPathComponent("page-\(name).png"))
        }
        let now = Date()
        page("ai-empty", AgentsView())
        var live = AgentActivityMonitor.Session(id: "a", agent: .claude, project: "stitchy", status: "Editing StorageView.swift", updated: now, started: now.addingTimeInterval(-754))
        for (i, step) in ["Reading StorageView.swift", "Searching", "Browsing the web", "Running a command", "Running a command", "Editing StorageView.swift"].enumerated() {
            live.record(step, at: now.addingTimeInterval(Double(i - 6) * 45))
        }
        (live.added, live.removed, live.model, live.contextTokens, live.inApp) = (248, 61, "claude-opus-5-6", 84_200, true)
        var done = AgentActivityMonitor.Session(id: "b", agent: .codex, project: "website", status: "Working", updated: now, started: now.addingTimeInterval(-300))
        done.finished = now
        (done.folder, done.sessionID, done.stepCount) = (NSHomeDirectory(), "b", 9)
        s.agents.loadPreview([live], recent: [done])
        s.agentRunner.loadPreview(installed: [.claude, .codex, .copilot, .gemini, .openCode], folders: ["/tmp/stitchy"],
                                  draft: .init(text: "Make the settings window remember its size", agent: .claude, folder: "/tmp/stitchy"))
        page("ai-compose", AgentsView(page: .compose))
        page("ai-connect", AgentsView(page: .connection))
        var usage = AIUsageMonitor.ClaudeSummary(blockTokens: 1_840_000, blockEnd: now.addingTimeInterval(8100), todayTokens: 2_276_000, todayMessages: 133)
        (usage.peakBlockTokens, usage.week) = (3_900_000, [900_000, 4_100_000, 3_200_000, 0, 5_600_000, 2_900_000, 2_276_000])
        s.aiUsage.loadPreview(claude: usage, codex: nil)
        page("ai-estimate", AgentsView())
        page("ai-claude-estimate", AgentsView(page: .claude))
        usage.fiveHour = .init(usedPercent: 38, windowMinutes: 300, resetsAt: now.addingTimeInterval(8100))
        usage.weekly = .init(usedPercent: 71, windowMinutes: 10080, resetsAt: now.addingTimeInterval(3.5 * 86400))
        s.aiUsage.loadPreview(claude: usage, codex: .init(primary: .init(usedPercent: 74, windowMinutes: 300, resetsAt: now.addingTimeInterval(1800)),
                                                          secondary: .init(usedPercent: 20, windowMinutes: 10080, resetsAt: now.addingTimeInterval(4 * 86400))))
        page("ai-now", AgentsView())
        s.agents.loadPreview([], recent: [done])
        page("ai-reply", AgentsView())
        var failed = AgentActivityMonitor.Session(id: "run-x", agent: .copilot, project: "website", status: "Error: No authentication information found.", updated: now)
        (failed.finished, failed.failed) = (now, true)
        s.agentRunner.loadPreview(installed: [.copilot], folders: [], draft: .init(), runs: [failed])
        page("ai-failed", AgentsView())
        s.agentRunner.loadPreview(installed: [.claude], folders: [], draft: .init())
        s.agents.loadPreview([live], recent: [done])
        for (name, agents) in [("a", [AgentActivityMonitor.Agent.claude, .codex, .cursor]), ("b", Array(AgentActivityMonitor.Agent.allCases.dropFirst(3)))] {
            page("mascots-\(name)", VStack(spacing: 4) {
                ForEach(agents, id: \.self) { agent in
                    HStack(spacing: 4) {
                        ForEach(name == "a" ? MascotState.allCases : [.idle, .editing, .command, .waiting, .done, .failed], id: \.self) {
                            AgentMascot(agent: agent, state: $0).frame(width: name == "a" ? 26 : 14, height: name == "a" ? 60 : 13)
                        }
                        if name == "b" { Text(agent.rawValue).font(.system(size: 9)) }
                    }
                }
            })
        }
        page("ai-steps", AgentsView(page: .steps))
        page("ai-claude", AgentsView(page: .claude))
        page("ai-codex", AgentsView(page: .codex))
        s.agentBridge.loadPreview(tool: "Bash", summary: "swift build -c release && Scripts/build-app.sh --install", project: "stitchy")
        page("ai-approval", AgentsView())
        s.agentBridge.loadPreview(tool: nil)

        page("storage-idle", StorageView())
        let apps = [("/System/Applications/Music.app", 1_900_000_000, 3.0), ("/System/Applications/Maps.app", 640_000_000, 190.0), ("/System/Applications/Chess.app", 9_000_000, 900.0)].map {
            StorageService.App(url: URL(fileURLWithPath: $0.0), name: (($0.0 as NSString).lastPathComponent as NSString).deletingPathExtension,
                               bundleID: nil, lastUsed: now.addingTimeInterval(-$0.2 * 86400), bytes: Int64($0.1))
        }
        s.storage.loadPreview(sizes: ["apps": 62_000_000_000, "documents": 18_000_000_000, "developer": 41_000_000_000, "caches": 9_000_000_000, "media": 27_000_000_000, "downloads": 6_000_000_000], suggestions: [
            .init(id: "derived", title: "Xcode build data", detail: "Xcode makes it again", symbol: "hammer.fill", color: .indigo, bytes: 18_400_000_000, urls: [], rebuildable: true),
            .init(id: "caches", title: "App caches", detail: "com.spotify.client, Homebrew", symbol: "shippingbox.fill", color: .mint, bytes: 6_100_000_000, urls: [], rebuildable: true),
            .init(id: "olddownloads", title: "Old downloads", detail: "24 unopened for 3 months", symbol: "clock.arrow.circlepath", color: .teal, bytes: 2_300_000_000, urls: []),
            .init(id: "trash", title: "Trash", detail: "Empty it in Finder", symbol: "trash.fill", color: .green, bytes: 860_000_000, urls: [], action: .reveal),
        ], apps: apps, largest: [("Holiday 2025.mov", 8_400_000_000, 40.0), ("Windows 11.iso", 5_200_000_000, 210.0), ("backup.zip", 2_100_000_000, 3.0), ("Podcast raw.wav", 640_000_000, 12.0)].map {
            .init(url: URL(fileURLWithPath: "/tmp/Movies/\($0.0)"), bytes: Int64($0.1), modified: now.addingTimeInterval(-$0.2 * 86400))
        })
        page("storage-overview", StorageView())
        page("storage-clean", StorageView(pane: .cleanup))
        page("storage-files", StorageView(pane: .large))
        page("storage-apps", StorageView(pane: .apps))
        let files = [("Music.app", "The app", 1_900_000_000, true), ("com.example.Music", "Container", 420_000_000, true), ("com.example.Music", "Cache", 96_000_000, true),
                     ("com.example.Music.plist", "Settings", 12_000, true), ("Music", "App data", 3_000_000, false)].enumerated().map { i, f in
            StorageService.AppFile(url: URL(fileURLWithPath: "/tmp/\(i)/\(f.0)"), place: f.1, bytes: Int64(f.2), certain: f.3)
        }
        page("storage-app", AppDetail(app: apps[0], back: {}, files: files, ticked: Set(files.filter(\.certain).map(\.url))))
        s.storage.loadPreview(sizes: ["apps": 62_000_000_000], suggestions: s.storage.suggestions, apps: apps, moved: 1_220_000_000)
        page("storage-moved", StorageView())
        page("storage-clean-moved", StorageView(pane: .cleanup))
    }

    /// Every widget in every size, each in the space it gets on the board (the grey outline).
    /// Every kind of alert, floating and under a notch, on one sheet.
    private static func renderAlerts(_ s: AppServices, artwork: NSImage, to dir: URL) {
        let events: [ActivityEvent] = [
            .init(symbol: "battery.25percent", tint: .red, title: "20% Battery", detail: "Click for Low Power Mode", battery: 20),
            .init(symbol: "phone.fill", tint: .green, title: "Alex Rivera", detail: "FaceTime", answer: { _ in }),
            .init(symbol: "timer", tint: .clockOrange, title: "Timer Done", detail: "Tea · 5 min", trailing: "0:00"),
            .init(symbol: "calendar", tint: .red, title: "Design review", detail: "Starts in 5 min", trailing: "10:30 AM"),
            .init(symbol: "", tint: .green, title: "Holiday 2026.mov", detail: "2.4 MB · Downloads", trailingSymbol: "checkmark.circle", artwork: artwork),
            .init(symbol: "", tint: .white, title: "Claude Code finished", detail: "stitchy · took 4:12", mascot: .claude),
            .init(symbol: "exclamationmark.triangle.fill", tint: .orange, title: "Couldn't eject a drive with a long name", detail: "A file on it may still be open."),
            .init(symbol: "battery.75percent", tint: .white, title: "On Battery", pill: true, battery: 64),
            .init(symbol: "earbuds", tint: .green, title: "AirPods", trailing: "85%", pill: true),
            .init(symbol: "earbuds", tint: .red, title: "AirPods", trailing: "10%", pill: true),
            .init(symbol: "keyboard.fill", tint: .gray, title: "Keyboard", detail: "Disconnected", pill: true),
            .init(symbol: "moon.fill", tint: .indigo, title: "Do Not Disturb", detail: "On", pill: true),
            .init(symbol: "stitchy.airdrop", tint: .blue, title: "AirDrop Sent", trailingSymbol: "checkmark.circle", pill: true),
        ]
        let huds = [HUDEvent(symbol: "bolt.fill", tint: .green, title: "Charging", level: 0.73, battery: true),
                    HUDEvent(symbol: "bolt.fill", tint: .red, title: "Charging", level: 0.07, battery: true),
                    HUDEvent(symbol: "speaker.slash.fill", tint: .red, title: "Muted"),
                    HUDEvent(symbol: "speaker.wave.3.fill", title: "MacBook Speakers", level: 0.4),
                    HUDEvent(symbol: "sun.max.fill", title: "Brightness", level: 0.85),
                    HUDEvent(symbol: "hifispeaker.fill", title: "MacBook Neo Speakers")]
        func shot() -> NSImage {
            let r = ImageRenderer(content: IslandRootView().frame(width: 440, height: 116, alignment: .top).clipped().background(Color(white: 0.55)).stitchyEnvironment(s))
            r.scale = 2
            return r.nsImage ?? NSImage()
        }
        let style = s.settings.style
        defer { s.settings.style = style }
        let columns = [IslandStyle.island, .notch].map { style in
            s.settings.style = style
            var shots: [NSImage] = events.map { s.island.present($0); return shot() }
            s.island.dismissAlert()
            for hud in huds { s.island.showHUD(hud); shots.append(shot()) }
            return shots
        }
        let sheet = ImageRenderer(content: HStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { i in
                let half = (events.count + huds.count + 1) / 2
                VStack(spacing: 6) { ForEach(Array(columns[i / 2].dropFirst(i % 2 * half).prefix(half).enumerated()), id: \.offset) { Image(nsImage: $0.element) } }
            }
        })
        guard let tiff = sheet.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: dir.appendingPathComponent("alerts.png"))
    }

    private static func renderWidgetSheets(_ services: AppServices, to dir: URL) {
        for size in WidgetSize.board {
            let cell = WidgetPreview.natural(size, unit: services.island.geometry.homeUnitWidth)
            let across = size.columns == 1 ? 7 : size.columns == 2 ? 4 : 3
            let grid = VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(stride(from: 0, to: HomeWidget.builtIn.count, by: across)), id: \.self) { i in
                    HStack(spacing: 10) {
                        ForEach(HomeWidget.builtIn[i..<min(i + across, HomeWidget.builtIn.count)]) { widget in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(widget.id).font(.system(size: 8)).foregroundStyle(.gray)
                                WidgetFace(widget: widget, size: size).frame(width: cell.width, height: cell.height).border(.gray.opacity(0.5), width: 0.5)
                            }
                        }
                    }
                }
            }
            .padding(10).foregroundStyle(.white).background(.black).environment(\.colorScheme, .dark).stitchyEnvironment(services)
            let renderer = ImageRenderer(content: grid); renderer.scale = 1.5
            if let image = renderer.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("widgets-\(size.rawValue).png"))
            }
        }
    }

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshots"), i + 1 < args.count else { return false }
        isRendering = true
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let services = AppServices()
        services.battery.start()
        services.network.start()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        services.island.menuBarHeight = 30
        services.shelf.add([URL(fileURLWithPath: "/System/Applications/Calculator.app"), URL(fileURLWithPath: "/etc/hosts"), URL(fileURLWithPath: "/System/Library/Wallpapers/.default/DefaultAerial.heic")])
        services.feed.add(ActivityEvent(symbol: "bolt.fill", tint: .green, title: "Charging", detail: "Power adapter", trailing: "80%"))
        services.clipboard.record(.init(content: .text("https://developer.apple.com/documentation/swiftui"), sourceApp: "Safari", bundleID: "com.apple.Safari"))
        services.clipboard.record(.init(content: .text("let island = NotchShape(shoulder: 8, bottomRadius: 12)"), sourceApp: "Xcode"))
        services.notes.create("Groceries\nOat milk, coffee, lemons")
        let model = services.island

        func render(_ name: String) {
            let view = ZStack(alignment: .top) {
                Color(white: 0.86)
                Color(white: 0.74).frame(height: 30)  // menu bar stand-in
                IslandRootView()
            }
            .frame(width: IslandGeometry.panel.width, height: IslandGeometry.panel.height)
            .stitchyEnvironment(services)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: dir.appendingPathComponent("\(name).png"))
        }

        // Preview data (no network, no real accounts).
        let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemPink, .systemPurple, .systemIndigo])!.draw(in: r, angle: -45)
            NSColor.white.withAlphaComponent(0.25).setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 70, dy: 70)).fill(); return true
        }
        services.nowPlaying.loadPreview(.init(id: "p", title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214), artwork: art)
        services.lyrics.loadPreview([.init(time: 40, text: "Streetlights fading out behind us"), .init(time: 45, text: "We were chasing every signal"),
                                     .init(time: 50, text: "Turn the radio up, don't look back"), .init(time: 55, text: "Till the morning finds us"),
                                     .init(time: 60, text: "Somewhere past the coastline")])
        services.weather.loadPreview(Data(Self.weatherFixture.utf8), place: .init(name: "Lisbon", latitude: 38.7, longitude: -9.1))
        services.settings.weatherEnabled = true
        do {
            let cal = Calendar.current, day = cal.startOfDay(for: Date())
            func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(byAdding: .minute, value: (d * 24 + h) * 60 + m, to: day)! }
            services.settings.calendarEnabled = true
            services.calendar.loadPreview([
                .init(id: "1", title: "Design review", start: Date().addingTimeInterval(1500), end: Date().addingTimeInterval(4500), isAllDay: false, color: .blue, location: "Studio"),
                .init(id: "2", title: "1:1 with Sam", start: at(0, 23), end: at(0, 23, 30), isAllDay: false, color: .green, location: nil),
                .init(id: "3", title: "Launch prep", start: at(1, 10), end: at(1, 11), isAllDay: false, color: .orange, location: nil),
                .init(id: "4", title: "Holiday", start: at(3, 0), end: at(4, 0), isAllDay: true, color: .purple, location: nil),
                .init(id: "5", title: "Dentist", start: at(4, 15), end: at(4, 16), isAllDay: false, color: .red, location: nil),
            ])
            services.settings.appleNotesEnabled = true
            let folder = AppleNotesService.Folder(id: "f", name: "Notes", account: "iCloud")
            services.appleNotes.loadPreview(folders: [folder], notes: [
                .init(id: "n1", name: "Trip to Lisbon", folderID: "f", folder: "Notes", account: "iCloud", modified: Date().addingTimeInterval(-600), locked: false),
                .init(id: "n2", name: "Groceries", folderID: "f", folder: "Notes", account: "iCloud", modified: Date().addingTimeInterval(-86_400 * 2), locked: false),
                .init(id: "n3", name: "Ideas for Stitchy", folderID: "f", folder: "Notes", account: "iCloud", modified: Date().addingTimeInterval(-86_400 * 20), locked: false),
            ], detail: .init(id: "n1", text: "Trip to Lisbon\n- [x] Book flights\n- [ ] Pastéis de nata at **Belém**\n- [ ] Tram 28", modified: Date(), locked: false, readOnlyReason: nil, titleIsHeading: true))
        }
        page(services, dir, "page-notes", .notes) { AppleNotesView() }
        page(services, dir, "page-notes-local", .notes) { LocalNotesView() }
        renderAgentsAndStorage(services, to: dir)
        renderAlerts(services, artwork: art, to: dir)
        render("01-compact")
        model.setHovering(true); render("02-hover"); model.setHovering(false)
        model.present(ActivityEvent(symbol: "bolt.fill", tint: .green, title: "Charging", detail: "96W power adapter", trailing: "82%"))
        render("03-alert")
        model.dismissAlert()
        model.showHUD(HUDEvent(symbol: "speaker.wave.3.fill", title: "MacBook Speakers", level: 0.62))
        render("04-hud")
        RunLoop.main.run(until: Date().addingTimeInterval(1.8))
        services.timers.addCountdown(seconds: 25 * 60, label: "Tea")
        services.timers.stopwatch.start()
        render("05-live-timer")
        for tab in IslandTab.allCases {
            model.expand(.click, tab: tab)
            render("06-expanded-\(tab.rawValue)")
        }
        renderSubPages(services, to: dir)
        model.expand(.click, tab: .home)
        model.editingWidgets = true
        render("06-expanded-home-editing")
        model.editingWidgets = false
        // The newer widgets and card styles, on one board; the user's own board is put back right after.
        let saved = (services.settings.homeWidgets, services.settings.homeWidgetSizes, services.settings.homeWidgetStyles)
        for app in ["Safari", "Calculator", "Notes", "Music", "Maps", "Photos", "Calendar", "Mail", "Messages"] {
            let path = "/System/Applications/\(app).app"
            services.launcher.add(.init(kind: .app, name: app, target: FileManager.default.fileExists(atPath: path) ? path : "/Applications/\(app).app"))
        }
        let appIDs = services.launcher.items.prefix(3).map { HomeWidget.appPrefix + $0.id.uuidString }
        services.settings.homeWidgets = ["flipClock", "countdown", "sliders", "water", "quote", "apps"] + appIDs
        services.settings.homeWidgetSizes = ["flipClock": "medium", "countdown": "small", "sliders": "medium", "water": "small", "quote": "medium", "apps": "mini"]
        for id in appIDs { services.settings.homeWidgetSizes[id] = "mini" }
        services.settings.homeWidgetStyles = ["countdown": "indigo", "water": "black", "quote": "clear", "sliders": "graphite"]
        render("06-expanded-home-more")
        for (name, sizes) in [("big", ["large", "large"]), ("tall-wide", ["tall", "wide"]), ("small-medium", ["small", "medium"])] {
            services.settings.homeWidgets = ["dots", "weatherWords", "time"]
            services.settings.homeWidgetSizes = ["dots": sizes[0], "weatherWords": sizes[1], "time": "small"]
            render("06-expanded-home-\(name)")
        }
        services.settings.homeWidgets = ["day", "quote", "countdown", "temperature", "flipClock"]
        services.settings.homeWidgetSizes = ["day": "tall", "quote": "wide", "countdown": "tall", "temperature": "small", "flipClock": "wide"]
        render("06-expanded-home-fill")
        services.settings.homeWidgets = ["music", "upNext", "battery", "stopwatch", "progress"]
        services.settings.homeWidgetSizes = ["music": "medium", "upNext": "wide", "battery": "small", "stopwatch": "small", "progress": "small"]
        services.settings.homeWidgetStyles = [:]
        render("06-expanded-home-droppy")
        services.settings.homeWidgets = ["music", "weather", "time"]
        services.settings.homeWidgetSizes = ["music": "medium", "weather": "small", "time": "small"]
        model.editingWidgets = true
        render("06-expanded-home-editing-room")
        model.editingWidgets = false
        (services.settings.homeWidgets, services.settings.homeWidgetSizes, services.settings.homeWidgetStyles) = saved
        renderWidgetSheets(services, to: dir)
        model.expand(.click, tab: .music)
        model.lyricsExpanded = true
        render("09-lyrics-expanded")
        model.collapse()
        services.timers.stopAll()
        render("10-compact-lyric-strip")
        services.settings.style = .island
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        render("07-island-compact")
        model.expand(.click, tab: .home)
        render("08-island-expanded")
        services.settings.style = .notch
        model.collapse()
        model.showAuth(.scanning)
        render("13-touchid-card")
        model.showAuth(.success)
        render("14-touchid-success")
        RunLoop.main.run(until: Date().addingTimeInterval(1.6))
        model.collapse()
        model.isScreenLocked = true
        model.expand(.click, tab: .music)
        render("11-lock-screen")
        model.collapse()
        model.isScreenLocked = false
        // Full-screen lock screen music at MacBook size, over a stand-in wallpaper.
        let lockState = LockScreenState()
        if let photo = NSImage(contentsOfFile: "/Library/User Pictures/Animals/Eagle.heic") ?? NSImage(contentsOfFile: "/Library/User Pictures/Flowers/Dahlia.heic") {
            services.nowPlaying.loadPreview(.init(id: "p2", title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow", duration: 214), artwork: photo)
        }
        let lockView = ZStack {
            LinearGradient(colors: [Color(red: 0.1, green: 0.2, blue: 0.4), Color(red: 0.3, green: 0.2, blue: 0.4)], startPoint: .top, endPoint: .bottom)
            VStack { Spacer(); Circle().fill(.white.opacity(0.3)).frame(width: 64, height: 64); Text("Your Name").foregroundStyle(.white)
                     RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.2)).frame(width: 200, height: 26).padding(.bottom, 90) }
            LockScreenArtView().environment(lockState)
            GeometryReader { g in
                let f = LockScreenArtController.playerFrame(in: CGRect(origin: .zero, size: g.size))
                LockScreenPlayerView().environment(lockState).frame(width: f.width, height: f.height)
                    .position(x: f.midX, y: g.size.height - f.midY)   // AppKit y-up → SwiftUI y-down
            }
            VStack { Spacer(); Circle().fill(.white.opacity(0.35)).frame(width: 64, height: 64); Text("Your Name").foregroundStyle(.white)
                     RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.25)).frame(width: 200, height: 26).padding(.bottom, 90) }
        }
        .frame(width: 1440, height: 900)
        .stitchyEnvironment(services)
        let lockRenderer = ImageRenderer(content: lockView)
        if let image = lockRenderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("12-lock-screen-full.png"))
        }
        services.timers.stopwatch.start()   // a running timer for the lock-screen pill (not saved anywhere)
        let cardsView = LockScreenCardsView().frame(width: 420, height: 320).padding(30).background(Color(red: 0.1, green: 0.15, blue: 0.6))
            .stitchyEnvironment(services)
        let cardsRenderer = ImageRenderer(content: cardsView); cardsRenderer.scale = 2
        if let image = cardsRenderer.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("12-lock-screen-cards.png"))
        }
        services.timers.stopwatch.reset()
        let players: [(String, FloatingPlayerState)] = [("mini", .init()), ("large", .init(large: true)), ("lyrics", .init(large: true, drawer: .lyrics)),
                                                        ("queue", .init(large: true, drawer: .queue))]
        for (name, state) in players {
            let r = ImageRenderer(content: FloatingPlayerView(state: state) {}.background(Color(white: 0.5)).stitchyEnvironment(services)); r.scale = 2
            if let image = r.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("13-floating-player-\(name).png"))
            }
        }
        print("Snapshots written to \(dir.path)")
        return true
    }
}
