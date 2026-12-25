// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// A small pixel grid drawn as crisp squares.
private struct PixelSprite: View {
    /// Rows of the sprite: a character per pixel, mapped by `colors`; "." is empty.
    let rows: [String]
    let colors: [Character: Color]

    var body: some View {
        Canvas { context, size in
            let cols = rows.map(\.count).max() ?? 1
            let px = min(size.width / CGFloat(cols), size.height / CGFloat(rows.count))
            let originX = (size.width - px * CGFloat(cols)) / 2
            let originY = (size.height - px * CGFloat(rows.count)) / 2
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let color = colors[ch] else { continue }
                    // A hair of overlap so neighbouring pixels never show a seam.
                    let rect = CGRect(x: originX + CGFloat(x) * px, y: originY + CGFloat(y) * px, width: px + 0.3, height: px + 0.3)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
    }
}

/// What an agent's mascot is acting out.
enum MascotState: String, Hashable, CaseIterable {
    case idle, sleeping, thinking, planning, reading, searching, editing, command, browsing, delegating, working, waiting, done, failed

    /// From an agent session's status line ("Thinking", "Editing foo.swift", ...).
    init(status: String) {
        let states: [(String, MascotState)] = [
            ("Thinking", .thinking), ("Planning", .planning), ("Reading", .reading), ("Searching", .searching), ("Editing", .editing),
            ("Running a command", .command), ("Browsing", .browsing), ("Running a subagent", .delegating),
        ]
        self = states.first { status.hasPrefix($0.0) }?.1 ?? .working
    }

    init(_ session: AgentActivityMonitor.Session) {
        self = session.failed ? .failed : session.finished != nil ? .done : MascotState(status: session.status)
    }

    /// Resting states, where winter shows.
    var rests: Bool { self == .idle || self == .sleeping }
}

/// The mascot for an agent: Clawd for Claude Code, the Codex pet for Codex, and Stitchy's own pixel bot for the rest.
struct AgentMascot: View {
    let agent: AgentActivityMonitor.Agent
    var state: MascotState = .idle

    var body: some View {
        switch agent {
        case .claude: ClawdView(state: state)
        case .codex: CodexPetView(state: state)
        default: BotView(agent: agent, state: state)
        }
    }
}

/// Clawd, Claude Code's pixel crab. With the Claude app installed it plays the app's own animations,
/// read in place (nothing is bundled); without it, Stitchy's simple drawing below.
struct ClawdView: View {
    var state: MascotState = .idle
    @State private var emotes = ClawdEmotes.shared

    var body: some View {
        Group {
            if let clip = emotes.clip(state) { ClipPlayer(clip: clip, crisp: true).id(state) } else { SimpleClawdView(state: state) }
        }
        .overlay { if state.rests { Snowfall() } }
        .accessibilityElement().accessibilityLabel("Claude Code, \(state.rawValue)")
    }
}

/// Plays a clip from its first frame. Core Animation runs it, so the page around it isn't redrawn for every frame.
private struct ClipPlayer: View {
    let clip: MascotClip
    let crisp: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if SnapshotRenderer.isRendering {
            Image(decorative: clip.frames[clip.frames.count / 2], scale: 1)
                .resizable().interpolation(crisp ? .none : .high).aspectRatio(contentMode: .fit)
        } else {
            LayerView { layer, _ in
                layer.contentsGravity = .resizeAspect
                layer.magnificationFilter = crisp ? .nearest : .linear
                layer.minificationFilter = .trilinear
                layer.contents = clip.frames[0]
                guard clip.frames.count > 1, !reduceMotion else { return }
                let total = clip.durations.reduce(0, +)
                let play = CAKeyframeAnimation(keyPath: "contents")
                play.values = clip.frames
                play.keyTimes = clip.durations.reduce(into: [0.0]) { $0.append($0.last! + $1 / total) }.map { NSNumber(value: min($0, 1)) }
                play.calculationMode = .discrete
                (play.duration, play.repeatCount, play.isRemovedOnCompletion) = (total, .infinity, false)
                layer.add(play, forKey: "clip")
            }
            .aspectRatio(CGFloat(clip.frames[0].width) / CGFloat(clip.frames[0].height), contentMode: .fit)
        }
    }
}

/// A layer whose animations are set up once it's in a window and has a size. Clicks go to what's behind it.
private struct LayerView: NSViewRepresentable {
    let setUp: (CALayer, CGSize) -> Void

    func makeNSView(context: Context) -> Host { Host(setUp: setUp) }
    func updateNSView(_ view: Host, context: Context) {}

    final class Host: NSView {
        private let setUp: (CALayer, CGSize) -> Void
        private var size = CGSize.zero

        init(setUp: @escaping (CALayer, CGSize) -> Void) {
            self.setUp = setUp
            super.init(frame: .zero)
            wantsLayer = true
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { size = .zero; needsLayout = true }
        override func layout() {
            super.layout()
            guard let layer, window != nil, bounds.width > 0, bounds.size != size else { return }
            size = bounds.size
            layer.removeAllAnimations()
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            setUp(layer, size)
            CATransaction.commit()
        }
    }
}

struct MascotClip {
    var frames: [CGImage]
    var durations: [Double]
}

/// Pixel snow over a resting mascot in winter.
private struct Snowfall: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func isWinter(_ date: Date = Date()) -> Bool { [12, 1, 2].contains(Calendar.current.component(.month, from: date)) }

    var body: some View {
        if Self.isWinter(), !reduceMotion, !SnapshotRenderer.isRendering {
            LayerView { layer, size in
                let px = max(size.width / 26, 1), now = CACurrentMediaTime()
                for i in 0..<9 {
                    let flake = CALayer(), x = (Double(i) * 0.618 + 0.1).truncatingRemainder(dividingBy: 1) * size.width
                    flake.frame = CGRect(x: x, y: -px, width: px, height: px)
                    flake.backgroundColor = .white
                    flake.opacity = 0   // only seen while it falls
                    layer.addSublayer(flake)
                    let fall = CABasicAnimation(keyPath: "position.y")
                    (fall.fromValue, fall.toValue) = (0, size.height)
                    let fade = CABasicAnimation(keyPath: "opacity")
                    (fade.fromValue, fade.toValue) = (0.9, 0.35)
                    let both = CAAnimationGroup()
                    both.animations = [fall, fade]
                    (both.duration, both.repeatCount, both.isRemovedOnCompletion) = (4.5 + Double(i % 3), .infinity, false)
                    both.beginTime = now - Double(i) * 1.7   // already falling when it appears
                    flake.add(both, forKey: "fall")
                }
            }
        }
    }
}

/// The official Clawd animations inside the installed Claude app: 12 fps pixel sprites stored as a
/// first frame plus the pixels that change in each next one.
@MainActor @Observable
final class ClawdEmotes {
    static let shared = ClawdEmotes()
    private var clips: [MascotState: MascotClip] = [:]

    /// What Clawd does in each state; several play one after another.
    nonisolated static let script: [MascotState: [String]] = [
        .idle: ["LookingAroundEyesOnly", "LookingAround", "LookingAroundEyesOnly", "Swaying", "LookingAroundEyesOnly", "Waving", "LookingAroundEyesOnly", "Hula", "Turning"],
        .sleeping: ["Meditating"], .thinking: ["Thinking"], .planning: ["Lightbulb"], .reading: ["LookingAround"], .searching: ["Pointing", "LookingAround"],
        .editing: ["Laptop"], .command: ["Desktop"], .browsing: ["Walking", "CrabWalking"], .delegating: ["Spark"], .working: ["Running"],
        .waiting: ["Waving", "Excited"], .done: ["Confetti", "JumpingHappy", "DancingHappy", "BreakDancing"], .failed: ["Facepalm", "Dizzy", "Disappointed"],
    ]
    /// Work that goes on: these repeat their middle, without sitting down and getting up each time.
    private nonisolated static let loops: [String: ClosedRange<Int>] = ["Laptop": 17...33, "Desktop": 15...75]

    private init() {
        if SnapshotRenderer.isRendering { clips = Self.load() } else {
            Task { clips = await Task.detached(priority: .utility) { autoreleasepool { Self.load() } }.value }
        }
    }

    func clip(_ state: MascotState) -> MascotClip? { clips[state] }

    nonisolated static func load() -> [MascotState: MascotClip] {
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") ?? URL(fileURLWithPath: "/Applications/Claude.app")
        guard let data = AsarArchive.file(in: app.appendingPathComponent("Contents/Resources/app.asar"),
                                          folder: [".vite", "renderer", "main_window", "assets"], prefix: "clawdQuestEngine") else { return [:] }
        let sprites = parse(String(decoding: data, as: UTF8.self))
        return script.compactMapValues { names in
            let parts = names.compactMap { name in sprites[name].map { (name, $0) } }
            guard !parts.isEmpty else { return nil }
            // One canvas for the whole state, standing on the same floor, so Clawd never changes size mid-clip.
            // A mix is cropped to Clawd's own reach: confetti may fall outside, but nobody turns tiny.
            let mixed = parts.count > 1
            let width = min(parts.map(\.1.width).max()!, mixed ? 30 : 64), height = min(max(parts.map(\.1.height).max()!, width * 2 / 3), mixed ? 30 : 64)
            var clip = MascotClip(frames: [], durations: [])
            for (name, sprite) in parts {
                var frames = sprite.frames
                if let loop = loops[name], frames.indices.contains(loop.upperBound) { frames = Array(frames[loop]) }
                let images = frames.compactMap { sprite.image($0, width: width, height: height) }
                clip.frames += images
                clip.durations += images.map { _ in 1 / Double(max(sprite.fps, 1)) }
            }
            return clip.frames.isEmpty ? nil : clip
        }
    }

    struct Sprite {
        let width: Int, height: Int, fps: Int
        let palette: [UInt32]
        /// Palette index per pixel; 255 is empty.
        let frames: [[UInt8]]

        /// The frame standing in the middle of a canvas; what doesn't fit is cut off.
        func image(_ frame: [UInt8], width w: Int, height h: Int) -> CGImage? {
            var pixels = [UInt32](repeating: 0, count: w * h)
            let dx = (w - width) / 2, dy = h - height
            for (i, value) in frame.enumerated() where Int(value) < palette.count {
                let x = i % width + dx, y = i / width + dy
                if x >= 0, x < w, y >= 0 { pixels[y * w + x] = palette[Int(value)] }
            }
            guard let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData) else { return nil }
            return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    /// `Name:{cat:"…",w:24,h:16,fps:12,palette:["#d97757",…],base:"..00…",deltas:[…] or "…".split("(")`, where a
    /// delta is a comma-separated list of base-36 pixel positions, each followed by its new palette digit ("." clears it).
    nonisolated static func parse(_ source: String) -> [String: Sprite] {
        let pattern = /([A-Z][A-Za-z]+):\{cat:"[^"]*",w:(\d+),h:(\d+),fps:(\d+),palette:\[([^\]]*)\],base:"([^"]*)",deltas:(?:\[([^\]]*)\]|"([^"]*)"\.split\("(.)"\))/
        var out: [String: Sprite] = [:]
        for match in source.matches(of: pattern) {
            guard let w = Int(match.2), let h = Int(match.3), let fps = Int(match.4), w > 0, h > 0, match.6.utf8.count == w * h else { continue }
            let palette = match.5.split(separator: ",").compactMap { UInt32($0.trimmingCharacters(in: CharacterSet(charactersIn: "\"# ")), radix: 16) }
                .map { UInt32(0xFF00_0000) | ($0 & 0xFF) << 16 | ($0 & 0xFF00) | $0 >> 16 }   // RGB to little-endian RGBA
            var frame = match.6.map { Self.pixel($0) }
            var frames = [frame]
            let deltas: [Substring] = if let list = match.7 {
                list.split(separator: "\"", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
            } else {
                match.8!.split(separator: match.9!.first!, omittingEmptySubsequences: false)
            }
            for delta in deltas {
                for change in delta.split(separator: ",") {
                    guard let last = change.last, let at = Int(change.dropLast(), radix: 36), frame.indices.contains(at) else { continue }
                    frame[at] = Self.pixel(last)
                }
                frames.append(frame)
            }
            out[String(match.1)] = Sprite(width: w, height: h, fps: fps, palette: palette, frames: frames)
        }
        return out
    }

    private nonisolated static func pixel(_ c: Character) -> UInt8 { Int(String(c), radix: 36).map(UInt8.init) ?? 255 }
}

/// Stitchy's own pixel bot, in each agent's colour, for agents without a mascot to show.
private struct BotView: View {
    let agent: AgentActivityMonitor.Agent
    let state: MascotState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let body = [
        "......L......",
        "......S......",
        "..XXXXXXXXX..",
        "..XDDDDDDDX..",
        "S.XDDDDDDDX.S",
        "S.XDDDDDDDX.S",
        "..XXXXXXXXX..",
        "....SSSSS....",
        "...XX...XX...",
    ]
    /// Eyes drawn on the screen's middle rows (columns 3...9).
    private static func face(_ state: MascotState, _ step: Int) -> [String] {
        switch state {
        case .idle: step % 14 == 0 ? [".......", ".EE.EE.", "......."] : [".......", ".E...E.", ".E...E."]
        case .sleeping: [".......", ".EE.EE.", "......."]
        case .thinking, .planning: [[".......", "E......", "......."], [".......", "E..E...", "......."], [".......", "E..E..E", "......."]][step % 3]
        case .reading, .searching: step % 6 < 3 ? [".......", "E...E..", "E...E.."] : [".......", "..E...E", "..E...E"]
        case .editing: [["EEEE...", ".......", "......."], ["EEEE...", "EEEEEE.", "......."], ["EEEE...", "EEEEEE.", "EEE...."]][step % 3]
        case .command: step % 2 == 0 ? ["E......", ".E.....", "E..EE.."] : ["E......", ".E.....", "E......"]
        case .browsing, .delegating, .working: [[".E.....", "E.E....", ".E....."], ["...E...", "..E.E..", "...E..."], [".....E.", "....E.E", ".....E."]][step % 3]
        case .waiting: step % 4 < 3 ? ["...E...", "...E...", "...E..."] : [".......", ".......", "......."]
        case .done: [".E...E.", "E.E.E.E", "......."]
        case .failed: ["E.E.E.E", ".E...E.", "E.E.E.E"]
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.22, paused: reduceMotion || state == .sleeping)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.22)
            var rows = Self.body
            for (i, line) in Self.face(state, step).enumerated() {
                rows[3 + i] = String(rows[3 + i].prefix(3)) + String(line.map { $0 == "E" ? "E" : "D" }) + String(rows[3 + i].suffix(3))
            }
            let lit = state != .failed && (state.rests ? step % 8 < 2 : step % 2 == 0)
            let hop: CGFloat = state == .done ? (step % 2 == 0 ? -1.5 : 0) : state.rests || state == .failed ? 0 : (step % 4 < 2 ? 0 : -0.6)
            return PixelSprite(rows: rows, colors: ["X": agent.color, "S": Color(white: 0.55), "D": Color(white: 0.08), "E": .white,
                                                    "L": lit ? .white : Color(white: 0.4)])
                .offset(y: hop)
        }
        .aspectRatio(13.0 / 9.0, contentMode: .fit)
        .overlay { if state.rests { Snowfall() } }
        .accessibilityElement().accessibilityLabel("\(agent.rawValue), \(state.rawValue)")
    }
}

/// Stitchy's plain Clawd, for Macs without the Claude app.
struct SimpleClawdView: View {
    let state: MascotState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let terracotta = Color(red: 0.851, green: 0.467, blue: 0.341)

    private static let body: [String] = [
        "..XXXXXXXXX..",
        "..XXEXXXEXX..",
        "XXXXXXXXXXXXX",
        "XXXXXXXXXXXXX",
        "..XXXXXXXXX..",
    ]
    /// Claws up: the arms move from the middle rows to beside the head.
    private static let cheer: [String] = [
        "X.XXXXXXXXX.X",
        "X.XXEXXXEXX.X",
        ".XXXXXXXXXXX.",
        "..XXXXXXXXX..",
        "..XXXXXXXXX..",
    ]
    private static let blinkRow = "..XXXXXXXXX.."
    private static let eyesLeft = "..XEXXXEXXX.."
    private static let eyesRight = "..XXXEXXXEX.."
    private static let legsA = ["..X.X...X.X..", "..X.X...X.X.."]
    private static let legsB = [".X.X.....X.X.", "..X.X...X.X.."]

    private var tick: Double {
        switch state {
        case .idle, .sleeping: 0.25
        case .thinking, .planning, .reading, .searching: 0.3
        case .done, .waiting: 0.16
        case .failed: 0.4
        default: 0.12
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: tick, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let step = Int(t / tick)
            var rows = Self.body
            var legs = Self.legsA
            var hop: CGFloat = 0
            var color = Self.terracotta
            switch state {
            case .sleeping:
                rows[1] = Self.blinkRow
            case .idle:
                // A slow one-pixel breath and the odd blink.
                if Int(t * 10) % 38 == 0 { rows[1] = Self.blinkRow }
                hop = step % 8 < 4 ? 0 : -0.6
            case .thinking, .planning, .reading, .searching:
                // Glances from side to side, rocking gently.
                rows[1] = step % 6 < 3 ? Self.eyesLeft : Self.eyesRight
                hop = step % 2 == 0 ? 0 : -0.4
            case .done, .waiting:
                // Hops with its claws in the air.
                if step % 2 == 0 { rows = Self.cheer }
                hop = step % 2 == 0 ? -1.5 : 0
            case .failed:
                // Eyes shut, slumped and faded.
                rows[1] = Self.blinkRow
                color = Color(red: 0.5, green: 0.3, blue: 0.24)  // solid: opacity shows seams between pixels
                hop = 0.6
            default:
                // Scuttles in place.
                if step % 2 == 1 { legs = Self.legsB }
                hop = step % 2 == 0 ? -1 : 0
            }
            return PixelSprite(rows: rows + legs, colors: ["X": color, "E": .black])
                .offset(y: hop)
        }
        .aspectRatio(13.0 / 9.0, contentMode: .fit)
    }
}

/// The Codex pet, animated from its own sprite atlas: a pet the user hatched in ~/.codex/pets,
/// else the built-in Codex pet read from the installed ChatGPT app. Nothing is bundled with Stitchy.
/// Without either, a plain symbol.
struct CodexPetView: View {
    var state: MascotState = .idle

    var body: some View {
        Group {
            if let atlas = CodexPetAtlas.shared {
                ClipPlayer(clip: atlas.clip(state), crisp: false).id(state)
            } else {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
        .overlay { if state.rests { Snowfall() } }
        .accessibilityElement().accessibilityLabel("Codex, \(state.rawValue)")
    }
}

/// A Codex v2 pet atlas (8 columns x 11 rows of 192x208 cells).
@MainActor
struct CodexPetAtlas {
    let clips: [MascotState: MascotClip]

    func clip(_ state: MascotState) -> MascotClip { clips[state] ?? clips[.idle]! }

    static let shared: CodexPetAtlas? = autoreleasepool { load() }

    private static func load() -> CodexPetAtlas? {
        let own = userPet()
        guard let data = own ?? builtIn("codex-spritesheet"),
              let sheet = image(data), sheet.width >= 1536, sheet.height >= 1872 else { return nil }
        let stage = PetStage(sheet: sheet), acts = PetActs(looksRound: sheet.height >= 2288)
        var clips = Dictionary(uniqueKeysWithValues: MascotState.allCases.map { ($0, stage.clip(acts.poses($0))) }).filter { !$0.value.frames.isEmpty }
        // The app's own picture of its pet tangled in cables, after the panic. A pet of the user's own doesn't turn into it.
        if own == nil, let picture = builtIn("fallen-pet").flatMap(image), let tangled = stage.picture(picture) {
            let panic = clips[.failed]
            clips[.failed] = MascotClip(frames: (panic?.frames ?? []) + [tangled], durations: (panic?.durations ?? []) + [3])
        }
        guard clips[.idle] != nil else { return nil }
        return CodexPetAtlas(clips: clips)
    }

    /// Decoded once into plain pixels: a crop of a packed image would unpack all of it again.
    private static func image(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let packed = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
              let context = CGContext(data: nil, width: packed.width, height: packed.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(packed, in: CGRect(x: 0, y: 0, width: packed.width, height: packed.height))
        return context.makeImage()
    }

    /// The first pet the user hatched: ~/.codex/pets/<name>/spritesheet.(webp|png).
    private static func userPet() -> Data? {
        let root = URL(fileURLWithPath: NSHomeDirectory() + "/.codex/pets")
        let pets = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for pet in pets.sorted(by: { $0.path < $1.path }) {
            for name in ["spritesheet.webp", "spritesheet.png"] {
                if let data = try? Data(contentsOf: pet.appendingPathComponent(name)) { return data }
            }
        }
        return nil
    }

    /// Art of the default Codex pet inside the installed ChatGPT app's resource archive (app.asar):
    /// webview/assets/<name>*, read in place.
    private static func builtIn(_ name: String) -> Data? {
        let ids = ["com.openai.chat", "com.openai.codex"]
        let apps = ids.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            + [URL(fileURLWithPath: "/Applications/ChatGPT.app")]
        for app in apps {
            let asar = app.appendingPathComponent("Contents/Resources/app.asar")
            if let data = AsarArchive.file(in: asar, folder: ["webview", "assets"], prefix: name) { return data }
        }
        return nil
    }
}

/// Just enough of Electron's asar format to read one file: a little-endian size header,
/// a JSON index of { files: { name: { size, offset } } }, then the file bytes.
enum AsarArchive {
    static func file(in url: URL, folder: [String], prefix: String) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 16), head.count == 16 else { return nil }
        func u32(_ at: Int) -> Int { Int(head[at]) | Int(head[at + 1]) << 8 | Int(head[at + 2]) << 16 | Int(head[at + 3]) << 24 }
        let headerSize = u32(4), jsonSize = u32(12)
        guard jsonSize > 0, jsonSize < 64_000_000,
              let json = try? handle.read(upToCount: jsonSize),
              var node = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return nil }
        for name in folder {
            guard let files = node["files"] as? [String: Any], let next = files[name] as? [String: Any] else { return nil }
            node = next
        }
        guard let files = node["files"] as? [String: Any],
              let entry = files.first(where: { $0.key.hasPrefix(prefix) })?.value as? [String: Any],
              let size = entry["size"] as? Int, size > 0, size < 32_000_000,
              let offsetText = entry["offset"] as? String, let offset = UInt64(offsetText) else { return nil }
        do {
            try handle.seek(toOffset: UInt64(8 + headerSize) + offset)
            return try handle.read(upToCount: size)
        } catch { return nil }
    }
}

#if DEBUG
#Preview {
    HStack(spacing: 20) {
        ForEach(MascotState.allCases, id: \.self) { state in
            VStack {
                ClawdView(state: state).frame(width: 40, height: 40)
                CodexPetView(state: state).frame(width: 40, height: 40)
            }
        }
    }
    .padding().background(.black)
}
#endif
