// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// One moment of a pet's act: a cell of its own sheet, moved a little, with a small prop of ours beside it.
/// The pet itself is never redrawn. Points are in the sheet's 192x208 cells, from the top left.
struct PetPose: Hashable {
    var row: Int, col: Int
    var time: Double
    var dx: CGFloat = 0
    /// Upwards.
    var up: CGFloat = 0
    /// Degrees, clockwise.
    var turn: CGFloat = 0
    /// Below 1 crouches, above 1 stretches; the feet stay put.
    var stretch: CGFloat = 1
    var props: [Placed] = []

    struct Placed: Hashable {
        var prop: PetProp
        var x: CGFloat, y: CGFloat
        var size: CGFloat = 6
    }
}

enum PetProp: String, CaseIterable {
    case z, dot, bulb, book, page, lens, globe, globeTurned, plane, mug, steam, prompt, promptOn, code, note, notes, ask, alert, sweat, spark, confettiA, confettiB, shades

    /// A character per pixel; "." is empty.
    var rows: [String] {
        switch self {
        case .z: ["WWWW", "..W.", ".W..", "WWWW"]
        case .dot: [".W.", "WWW", ".W."]
        case .bulb: [".YYY.", "YYWYY", "YYYYY", ".YYY.", ".GGG.", "..G.."]
        case .book: [".WWWW.WWWW.", "EWGGWGWGGWE", "EWWWWGWWWWE", "EWGWWGWGGWE", "EEEEEEEEEEE"]
        case .page: [".WWWWW.....", "EWGGWWWWWWE", "EWWWWGWWWWE", "EWGWWGWGGWE", "EEEEEEEEEEE"]
        case .lens: [".WWWW...", "WCCCCW..", "WCWCCW..", "WCCCCW..", ".WWWWW..", ".....WW.", "......WW"]
        case .globe: ["..LLL..", ".LEELL.", "LEEELLL", "LLEELEL", "LLLLEEL", ".LLLEL.", "..LLL.."]
        case .globeTurned: ["..LLL..", ".LLLEL.", "LLLEEEL", "LELLEEL", "EELLLLL", ".ELLLL.", "..LLL.."]
        case .plane: ["W......", "WWWW...", ".WWWWWW", ".GGG...", "G......"]
        case .mug: ["WWWWW..", "WWWWWWW", "WWWWW.W", "WWWWWWW", ".WWW..."]
        case .steam: [".G.", "G..", ".G."]
        case .prompt: ["NNNNNNNN", "NCNNNNNN", "NNCNNNNN", "NCNNNNNN", "NNNNNNNN"]
        case .promptOn: ["NNNNNNNN", "NCNNNNNN", "NNCNNNNN", "NCNNCCNN", "NNNNNNNN"]
        case .code: [".C..C.", "C....C", ".C..C."]
        case .note: ["..C", "..C", "..C", "CCC", "CCC"]
        case .notes: [".YYYY", ".Y..Y", ".Y..Y", "YY.YY", "YY.YY"]
        case .ask: [".WWW.", "W...W", "...W.", "..W..", ".....", "..W.."]
        case .alert: ["YY", "YY", "YY", "..", "YY"]
        case .sweat: [".C.", "CCC", "CCC", ".C."]
        case .spark: ["..Y..", "..Y..", "YYWYY", "..Y..", "..Y.."]
        case .confettiA: ["C........Y........E", "...................", "....E.......W......", "...................", ".Y..............C.."]
        case .confettiB: ["....Y.......C......", "...................", ".C..............Y..", "...................", "......W......E....."]
        case .shades: ["WWWWWWWWWWW", "WKKKWWWKKKW", "WKCKW.WKCKW", ".WWW...WWW."]
        }
    }

    static let colors: [Character: CGColor] = [
        "W": rgb(1, 1, 1), "G": rgb(0.62, 0.66, 0.74), "Y": rgb(1, 0.84, 0.28), "B": rgb(0.09, 0.42, 1), "C": rgb(0.49, 0.93, 1),
        "L": rgb(0.25, 0.6, 1), "E": rgb(0.3, 0.85, 0.45), "N": rgb(0.13, 0.17, 0.42), "K": rgb(0.04, 0.05, 0.1),
    ]
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

/// Turns poses into frames, drawing each distinct pose once.
final class PetStage {
    /// The mascot is shown at 60 points or less, so frames are kept at three quarters of the sheet's size.
    private static let scale: CGFloat = 0.75
    private let sheet: CGImage
    private var drawn: [PetPose: CGImage] = [:]

    init(sheet: CGImage) { self.sheet = sheet }

    func clip(_ poses: [PetPose]) -> MascotClip {
        let frames = poses.compactMap { pose in frame(pose).map { ($0, pose.time) } }
        return MascotClip(frames: frames.map(\.0), durations: frames.map(\.1))
    }

    /// A whole picture, fitted into a cell and standing on its floor.
    func picture(_ image: CGImage) -> CGImage? {
        draw { context in
            let fit = min(192 / CGFloat(image.width), 190 / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
            context.draw(image, in: CGRect(origin: CGPoint(x: (192 - size.width) / 2, y: 6), size: size))
        }
    }

    private func frame(_ pose: PetPose) -> CGImage? {
        var key = pose
        key.time = 0
        if let done = drawn[key] { return done }
        guard let cell = sheet.cropping(to: CGRect(x: pose.col * 192, y: pose.row * 208, width: 192, height: 208)) else { return nil }
        let image = draw { context in
            context.saveGState()
            context.translateBy(x: pose.dx, y: pose.up)
            context.translateBy(x: 96, y: 95)
            context.rotate(by: -pose.turn * .pi / 180)
            context.translateBy(x: -96, y: -95)
            context.translateBy(x: 0, y: 11)
            context.scaleBy(x: 1 / sqrt(pose.stretch), y: pose.stretch)
            context.translateBy(x: 96 * (sqrt(pose.stretch) - 1), y: -11)
            context.draw(cell, in: CGRect(x: 0, y: 0, width: 192, height: 208))
            context.restoreGState()
            context.setShouldAntialias(false)
            for placed in pose.props {
                for (y, row) in placed.prop.rows.enumerated() {
                    for (x, pixel) in row.enumerated() {
                        guard let color = PetProp.colors[pixel] else { continue }
                        context.setFillColor(color)
                        context.fill(CGRect(x: placed.x + CGFloat(x) * placed.size, y: 208 - placed.y - CGFloat(y + 1) * placed.size, width: placed.size, height: placed.size))
                    }
                }
            }
        }
        drawn[key] = image
        return image
    }

    private func draw(_ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(192 * Self.scale), height: Int(208 * Self.scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: Self.scale, y: Self.scale)
        context.interpolationQuality = .high
        body(context)
        return context.makeImage()
    }
}

/// What the Codex pet does in each state, from the poses every pet's sheet has:
/// 0 rest, 1 and 2 walk right and left, 3 wave, 4 jump, 5 fail, 6 ponder, 7 laptop, 8 cheer, 9 and 10 look round in a circle.
struct PetActs {
    /// Older pets don't have the rows that look round.
    let looksRound: Bool

    func poses(_ state: MascotState) -> [PetPose] {
        switch state {
        case .idle: Array([rest, rest, look, rest, stroll, rest, dance, rest, hello, rest, spin, rest, stretch, rest, cool].joined())
        case .sleeping: sleep
        case .thinking: thinking
        case .planning: thinking + idea
        case .reading: reading
        case .searching: searching
        case .editing: laptop([.code])
        case .command: laptop([.prompt, .promptOn])
        case .browsing: browsing
        case .delegating: delegating
        case .working: laptop([]) + coffee
        case .waiting: waiting
        case .done: party + flip + party + hello
        case .failed: panic
        }
    }

    private func row(_ row: Int, _ times: [Double]) -> [PetPose] { times.enumerated().map { PetPose(row: row, col: $0.offset, time: $0.element) } }

    private var rest: [PetPose] { row(0, [0.9, 0.11, 0.11, 0.6, 0.5, 0.14]) }
    private var hello: [PetPose] { row(3, [0.14, 0.16, 0.16, 0.12]) + row(3, [0.1, 0.16, 0.16, 0.3]) }

    /// The 16 looks, clockwise from straight up.
    private func looking(_ steps: [Int], _ time: Double) -> [PetPose] {
        guard looksRound else { return steps.map { PetPose(row: 6, col: $0 % 6, time: time) } }
        return steps.map { PetPose(row: 9 + $0 / 8, col: $0 % 8, time: time) }
    }
    private var look: [PetPose] {
        Array([looking([3, 4], 0.12), looking([4], 0.6), looking([3], 0.1), row(0, [0.12]),
               looking([13, 12], 0.12), looking([12], 0.6), looking([13], 0.1)].joined())
    }

    /// Walks out to the right, over to the left and back.
    private var stroll: [PetPose] {
        func walk(_ row: Int, from: CGFloat, to: CGFloat) -> [PetPose] {
            (0..<8).map { PetPose(row: row, col: $0, time: 0.11, dx: from + (to - from) * CGFloat($0 + 1) / 8) }
        }
        return walk(1, from: 0, to: 22) + walk(2, from: 22, to: 0) + walk(2, from: 0, to: -22) + walk(1, from: -22, to: 0)
    }

    /// Sways to music, with its happy face.
    private var dance: [PetPose] {
        (0..<16).map { (beat: Int) -> PetPose in
            let right = beat / 2 % 2 == 0, low = beat % 2 == 1
            let float = CGFloat(beat % 4) * 7
            let note = right ? PetPose.Placed(prop: .notes, x: 160, y: 44 - float, size: 5) : .init(prop: .note, x: 8, y: 44 - float, size: 5)
            return PetPose(row: 8, col: 1, time: 0.17, dx: right ? 9 : -9, turn: right ? 7 : -7, stretch: low ? 0.94 : 1, props: [note])
        }
    }

    /// Looks all the way round, twice, then blinks it off.
    private var spin: [PetPose] {
        guard looksRound else { return hello }
        var act = looking(Array(0..<16), 0.055)
        act += looking(Array(0..<16), 0.07)
        act += [PetPose(row: 5, col: 2, time: 0.5, turn: 5), PetPose(row: 5, col: 2, time: 0.4, turn: -5)]
        return act + row(0, [0.2, 0.15])
    }

    private var stretch: [PetPose] {
        let amounts: [CGFloat] = [0.96, 0.92, 0.9, 1, 1.05]
        var act = amounts.map { PetPose(row: 0, col: 1, time: 0.13, stretch: $0) }
        act.append(PetPose(row: 0, col: 1, time: 0.8, stretch: 1.08))
        act.append(PetPose(row: 8, col: 1, time: 0.5))
        return act
    }

    /// Sunglasses drop on, it nods, they lift off.
    private var cool: [PetPose] {
        func shades(_ y: CGFloat, _ time: Double, up: CGFloat = 0) -> PetPose {
            PetPose(row: 0, col: 0, time: time, up: up, props: [.init(prop: .shades, x: 60, y: y - up, size: 8)])
        }
        var act = [shades(4, 0.08), shades(34, 0.08), shades(64, 0.08), shades(90, 0.8)]
        for _ in 0..<3 { act += [shades(90, 0.16, up: -5), shades(90, 0.2)] }
        return act + [shades(90, 0.8), shades(64, 0.07), shades(34, 0.07), shades(4, 0.07)]
    }

    /// Breathes with its eyes shut while Zs drift up.
    private var sleep: [PetPose] {
        (0..<12).map { (step: Int) -> PetPose in
            let breath = 0.97 + 0.025 * CGFloat(cos(Double(step) / 12 * 2 * .pi))
            let zs = (0..<2).map { n -> PetPose.Placed in
                let along = CGFloat((step + n * 6) % 12)
                return .init(prop: .z, x: 142 + along * 1.6, y: 58 - along * 4.6, size: 3 + (along / 4).rounded(.down))
            }
            return PetPose(row: 0, col: 1, time: 0.26, stretch: breath, props: zs)
        }
    }

    /// Hand to chin, with a thought growing beside it.
    private var thinking: [PetPose] {
        (0..<8).map { (step: Int) -> PetPose in
            let dots: [PetPose.Placed] = [.init(prop: .dot, x: 152, y: 44, size: 3), .init(prop: .dot, x: 160, y: 28, size: 4), .init(prop: .dot, x: 172, y: 6, size: 6)]
            return PetPose(row: 6, col: [0, 0, 1, 2, 2, 3, 4, 5][step], time: 0.24, props: Array(dots.prefix(step % 4)))
        }
    }

    private var idea: [PetPose] {
        let bulb = PetPose.Placed(prop: .bulb, x: 158, y: 2, size: 6)
        return [PetPose(row: 8, col: 1, time: 0.2, stretch: 0.93, props: [bulb]), PetPose(row: 8, col: 2, time: 0.2, props: [bulb]),
                PetPose(row: 8, col: 1, time: 0.9, props: [bulb]), PetPose(row: 0, col: 0, time: 0.4)]
    }

    /// Looks down into a book, along the lines, and turns the page.
    private var reading: [PetPose] {
        let book = PetPose.Placed(prop: .book, x: 58, y: 160, size: 7), page = PetPose.Placed(prop: .page, x: 58, y: 160, size: 7)
        func read(_ steps: [Int], _ time: Double, _ prop: PetPose.Placed) -> [PetPose] {
            looking(steps, time).map { pose in var pose = pose; pose.props = [prop]; return pose }
        }
        return read([9, 8, 7], 0.35, book) + read([9, 8, 7], 0.35, book) + read([8], 0.16, page) + read([8], 0.12, book)
    }

    /// Sweeps a magnifying glass from side to side.
    private var searching: [PetPose] {
        func sweep(_ step: Int, _ x: CGFloat, _ y: CGFloat, _ time: Double) -> PetPose {
            var pose = looking([step], time)[0]
            pose.props = [.init(prop: .lens, x: x, y: y, size: 7)]
            return pose
        }
        let across: [PetPose] = [sweep(11, 2, 104, 0.45), sweep(10, 12, 124, 0.12), sweep(9, 34, 138, 0.12), sweep(8, 68, 144, 0.12), sweep(7, 98, 138, 0.12), sweep(6, 122, 124, 0.12), sweep(5, 134, 104, 0.45)]
        return across + across.dropFirst().dropLast().reversed()
    }

    /// Types on its laptop; what it types floats up.
    private func laptop(_ typed: [PetProp]) -> [PetPose] {
        (0..<12).map { (step: Int) -> PetPose in
            var pose = PetPose(row: 7, col: [0, 0, 1, 2, 3, 3, 4, 4, 5, 2, 3, 0][step], time: 0.14, stretch: step % 2 == 0 ? 1 : 0.985)
            if typed.count > 1 {
                pose.props = [.init(prop: typed[step / 3 % 2], x: 140, y: 16, size: 6)]
            } else if let prop = typed.first {
                pose.props = (0..<2).map { (n: Int) -> PetPose.Placed in
                    let along = CGFloat((step + n * 6) % 12)
                    return PetPose.Placed(prop: prop, x: n == 0 ? 150 : 158, y: 84 - along * 7, size: 5)
                }
            }
            return pose
        }
    }

    /// A break from the laptop, with something hot.
    private var coffee: [PetPose] {
        (0..<8).map { (step: Int) -> PetPose in
            let x: CGFloat = step % 2 == 0 ? 140 : 148, y: CGFloat = 104 - CGFloat(step % 4) * 3
            let sip = step == 3 || step == 4
            return PetPose(row: 0, col: sip ? 1 : 0, time: 0.24, props: [.init(prop: .mug, x: 138, y: 128, size: 6), .init(prop: .steam, x: x, y: y, size: 5)])
        }
    }

    /// Off round the world.
    private var browsing: [PetPose] {
        stroll.enumerated().map { (step: Int, pose: PetPose) -> PetPose in
            var pose = pose
            let globe: PetProp = step / 4 % 2 == 0 ? .globe : .globeTurned
            pose.props = [.init(prop: globe, x: pose.row == 1 ? 146 : 2, y: step % 4 < 2 ? 4 : 8, size: 6)]
            return pose
        }
    }

    /// Throws a paper plane, and watches it go.
    private var delegating: [PetPose] {
        let path: [(CGFloat, CGFloat)] = [(4, 60), (30, 34), (66, 16), (106, 6), (146, 2), (180, -12)]
        func throwing(_ col: Int, _ time: Double, _ x: CGFloat, _ y: CGFloat) -> PetPose {
            PetPose(row: 3, col: col, time: time, props: [.init(prop: .plane, x: x, y: y, size: 6)])
        }
        var act = [PetPose(row: 3, col: 0, time: 0.2), throwing(1, 0.3, 0, 62)]
        for (step, at) in path.enumerated() { act.append(throwing(step < 2 ? 2 : 0, 0.11, at.0, at.1)) }
        act += looking([2], 0.6)
        act += row(8, [0.1, 0.4])
        act += row(0, [0.3])
        return act
    }

    /// Waves you over: it needs an answer.
    private var waiting: [PetPose] {
        func call(_ prop: PetProp) -> [PetPose] {
            [0, 1, 2, 1, 2, 0].enumerated().map { (step: Int, col: Int) -> PetPose in
                PetPose(row: 3, col: col, time: 0.17, props: [.init(prop: prop, x: 160, y: step % 2 == 0 ? 6 : 12, size: 6)])
            }
        }
        let alert = PetPose.Placed(prop: .alert, x: 168, y: 4, size: 7)
        let jump = (0..<4).map { PetPose(row: 4, col: $0, time: 0.14, props: [alert]) }
        return call(.ask) + jump + call(.alert)
    }

    private var party: [PetPose] {
        [0, 1, 2, 2, 1, 0, 1, 2, 2, 1].enumerated().map { (step: Int, col: Int) -> PetPose in
            let fall = CGFloat(step % 5) * 16
            return PetPose(row: 8, col: col, time: 0.13, props: [
                .init(prop: .confettiA, x: 0, y: fall - 6, size: 10), .init(prop: .confettiB, x: 0, y: fall + 74, size: 10)])
        }
    }

    /// A somersault.
    private var flip: [PetPose] {
        var act = [PetPose(row: 4, col: 0, time: 0.16, stretch: 0.9)]
        for step in 1...8 {
            let height = CGFloat(sin(Double(step) / 8 * .pi)) * 12
            act.append(PetPose(row: 4, col: 2, time: 0.07, up: height, turn: CGFloat(step) * 45))
        }
        act.append(PetPose(row: 4, col: 0, time: 0.12, stretch: 0.9))
        act.append(PetPose(row: 8, col: 1, time: 0.5, props: [.init(prop: .spark, x: 160, y: 8, size: 5), .init(prop: .spark, x: 4, y: 26, size: 4)]))
        return act
    }

    private var panic: [PetPose] {
        (0..<8).map { (col: Int) -> PetPose in
            let shake: CGFloat = col % 2 == 0 ? 0 : 2, y: CGFloat = 24 + CGFloat(col % 4) * 8
            return PetPose(row: 5, col: col, time: 0.16, dx: shake, props: [.init(prop: .sweat, x: 168 + shake * 2, y: y, size: 5)])
        }
    }
}
