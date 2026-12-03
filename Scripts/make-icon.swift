// SPDX-License-Identifier: GPL-3.0-or-later
// Renders Stitchy's app icon and its seasonal versions.
// Run: swift -O Scripts/make-icon.swift [preview-dir]
//
// A black glass island with two eyes and a cap of snow, centred on a blue
// Liquid Glass tile (#176BFF). Two seasonal versions: Christmas (a Santa hat
// over most of the snow) and Halloween (the island peeking out of a pumpkin,
// with a little snow on and in it).
//
// Everything is drawn per pixel with signed distance fields and procedural
// noise at 1024 px with 4x4 supersampling. Each version is also written as an
// animated SVG: the moving parts are rendered as separate transparent layers
// and animated with CSS, with vector eyes on top.
//
// Writes Stitchy/Resources/AppIcon.icns, docs/icon.png and docs/logo/*. With a
// directory argument it writes only preview PNGs there.
import AppKit

let size = 1024
let args = CommandLine.arguments
let root = URL(fileURLWithPath: args[0]).deletingLastPathComponent().deletingLastPathComponent()

// MARK: Maths

struct RGB { var r, g, b: Float
    init(_ r: Float, _ g: Float, _ b: Float) { self.r = r; self.g = g; self.b = b }
    init(_ hex: UInt32) { r = Float(hex >> 16 & 0xff) / 255; g = Float(hex >> 8 & 0xff) / 255; b = Float(hex & 0xff) / 255 }
    static func + (a: RGB, b: RGB) -> RGB { RGB(a.r + b.r, a.g + b.g, a.b + b.b) }
    static func * (a: RGB, k: Float) -> RGB { RGB(a.r * k, a.g * k, a.b * k) }
}
@inline(__always) func mix(_ a: RGB, _ b: RGB, _ t: Float) -> RGB { a * (1 - t) + b * t }
@inline(__always) func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }
@inline(__always) func smooth(_ e0: Float, _ e1: Float, _ x: Float) -> Float { let t = clamp01((x - e0) / (e1 - e0)); return t * t * (3 - 2 * t) }

// Gradient noise with a fixed gradient table, so the icon renders the same every time.
let grads: [(Float, Float)] = (0..<256).map { i in let a = Float(i) * 2.399963; return (cos(a), sin(a)) }
@inline(__always) func hash(_ x: Int32, _ y: Int32) -> Int {
    var h = UInt32(bitPattern: x &* 374_761_393 &+ y &* 668_265_263)
    h = (h ^ (h >> 13)) &* 1_274_126_177
    return Int((h ^ (h >> 16)) & 255)
}
@inline(__always) func noise(_ x: Float, _ y: Float) -> Float {
    let x0 = x.rounded(.down), y0 = y.rounded(.down)
    let fx = x - x0, fy = y - y0, ix = Int32(x0), iy = Int32(y0)
    @inline(__always) func g(_ i: Int32, _ j: Int32, _ dx: Float, _ dy: Float) -> Float { let v = grads[hash(i, j)]; return v.0 * dx + v.1 * dy }
    let u = fx * fx * fx * (fx * (fx * 6 - 15) + 10), v = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
    let a = mix(g(ix, iy, fx, fy), g(ix + 1, iy, fx - 1, fy), u)
    let b = mix(g(ix, iy + 1, fx, fy - 1), g(ix + 1, iy + 1, fx - 1, fy - 1), u)
    return mix(a, b, v) * 1.4   // about -1...1
}
func fbm(_ x: Float, _ y: Float, _ octaves: Int) -> Float {
    var sum: Float = 0, amp: Float = 0.5, f: Float = 1
    for _ in 0..<octaves { sum += amp * noise(x * f, y * f); f *= 2.03; amp *= 0.5 }
    return sum
}

// Signed distances (negative inside).
func roundedRect(_ px: Float, _ py: Float, cx: Float, cy: Float, hw: Float, hh: Float, r: Float) -> Float {
    let qx = abs(px - cx) - hw + r, qy = abs(py - cy) - hh + r
    return min(max(qx, qy), 0) + (max(qx, 0) * max(qx, 0) + max(qy, 0) * max(qy, 0)).squareRoot() - r
}
func ellipse(_ px: Float, _ py: Float, cx: Float, cy: Float, a: Float, b: Float) -> Float {
    let dx = (px - cx) / a, dy = (py - cy) / b
    return ((dx * dx + dy * dy).squareRoot() - 1) * min(a, b)
}

// MARK: Versions, layers and layout (1024 canvas, y down)

enum Variant: String, CaseIterable { case standard, christmas, halloween }
enum Layer: CaseIterable { case background, island, hatCone, pompom, hatBand, pumpkinFront }

var variant = Variant.standard
var layers = Set(Layer.allCases)
var drawEyes = true
var eyeSize: (a: Float, b: Float) = (30, 50)

let tile = (cx: Float(512), cy: Float(512), hw: Float(412), hh: Float(412), r: Float(185))
var island = (cx: Float(512), cy: Float(540), hw: Float(250), hh: Float(92))
let blue = RGB(0x176BFF)

func setVariant(_ v: Variant) {
    variant = v
    island.cy = v == .halloween ? 534 : 540
    eyeSize = v == .halloween ? (a: 26, b: 42) : (a: 30, b: 50)
}

/// Top edge of the island at x (nil outside it).
func islandTop(_ x: Float) -> Float? {
    let dx = abs(x - island.cx), flat = island.hw - island.hh
    if dx <= flat { return island.cy - island.hh }
    let e = dx - flat
    guard e < island.hh else { return nil }
    return island.cy - (island.hh * island.hh - e * e).squareRoot()
}

// MARK: Snow pile

/// Clumps of snow along the pile: (offset from centre, width, height).
let clumps: [(Float, Float, Float)] = [(-194, 30, 14), (-140, 38, 30), (-84, 22, 10), (-42, 34, 24), (20, 44, 38), (78, 26, 8),
                                       (116, 36, 26), (172, 28, 18), (-226, 22, 8), (210, 20, 9)]
func clumpHeight(_ x: Float) -> Float {
    clumps.reduce(0) { sum, c in let d = (x - island.cx - c.0) / c.1; return sum + c.2 * exp(-d * d) }
}

/// Snow pile on the island: top and bottom edge at x.
func snowSpan(_ x: Float) -> (top: Float, bottom: Float)? {
    guard let base = islandTop(x) else { return nil }
    let u = (x - island.cx) / island.hw
    guard abs(u) < 0.98 else { return nil }
    let scale: Float = variant == .halloween ? 0.42 : 1
    // Lopsided heap that tapers to nothing before the rounded ends, so the
    // snow settles onto the shoulders instead of stopping in a cut edge.
    let w = max(0, 1 - pow(abs(u + 0.12) / 1.05, 2.2)) * smooth(0.96, 0.7, abs(u))
    let dip = 10 * smooth(48, 108, x - island.cx) * smooth(148, 98, x - island.cx)
    let heap = 50 * pow(w, 0.6) - dip
    let detail = 14 * fbm(x * 0.013 + 3.1, 0.7, 4) + 7 * fbm(x * 0.045, 5.5, 3) + 3 * noise(x * 0.15, 2.4)
    let height = (heap + clumpHeight(x) * w + detail * pow(w, 0.8)) * scale
    guard height > 0.5 else { return nil }
    // Irregular overhang with a few drips, thinning out with the heap.
    let lip = (10 + 6 * fbm(x * 0.03, 1.7, 3)) * (0.5 + 0.5 * scale)
    let n1 = noise(x * 0.034, 9.3), n2 = noise(x * 0.09, 4.1)
    var drip: Float = 0
    if n1 > 0.42 { drip += 24 * ((n1 - 0.42) / 0.58).squareRoot() }
    if n2 > 0.62 { drip += 9 * ((n2 - 0.62) / 0.38).squareRoot() }
    return (base - height, base + (lip + drip * w * scale) * smooth(0, 0.35, w))
}

/// Snow shading shared by the pile, drifts and fur: a lumpy surface lit from
/// the upper left, crevices in blue shade, a little sparkle.
func snowColor(_ x: Float, _ y: Float, t: Float, dome: Float, grain: Float = 1) -> RGB {
    func surface(_ px: Float, _ py: Float) -> Float {
        dome * (max(0, 1 - pow(t * 1.05, 2))).squareRoot() + 10 * fbm(px * 0.024 * grain, py * 0.03 * grain, 5) + 1.2 * fbm(px * 0.12, py * 0.12, 3)
    }
    let e: Float = 1.5
    let sx = (surface(x + e, y) - surface(x - e, y)) / (2 * e)
    let sy = (surface(x, y + e) - surface(x, y - e)) / (2 * e) + dome * 0.02 * t
    let nl = (sx * sx + sy * sy + 1).squareRoot()
    let diffuse = max(0, (-sx * -0.45 - sy * -0.72 + 0.53) / nl)
    let crevice = smooth(0.1, -0.35, fbm(x * 0.024 * grain, y * 0.03 * grain, 5))
    let light = clamp01(0.2 + 0.95 * diffuse - 0.25 * crevice - 0.3 * smooth(0.7, 1, t))
    let shade = RGB(0x7E9FD9), mid = RGB(0xD9E6FB), lit = RGB(0xFFFFFF)
    var c = light < 0.6 ? mix(shade, mid, light / 0.6) : mix(mid, lit, (light - 0.6) / 0.4)
    c = c * (0.965 + 0.035 * noise(x * 0.5, y * 0.5))
    if noise(x * 0.8, y * 0.8) > 0.8 && diffuse > 0.6 { c = RGB(1, 1, 1) * 1.05 }
    return c
}

// MARK: Santa hat

/// Cubic spine of the hat, from under the fur band up and over to the tip.
let hatP = [(Float(512), Float(610)), (Float(518), Float(330)), (Float(646), Float(196)), (Float(752), Float(316))]
struct SpinePoint { let x, y, r, nx, ny, t: Float }
let spine: [SpinePoint] = (0...140).map { i in
    let t = Float(i) / 140, u = 1 - t
    let x = u * u * u * hatP[0].0 + 3 * u * u * t * hatP[1].0 + 3 * u * t * t * hatP[2].0 + t * t * t * hatP[3].0
    let y = u * u * u * hatP[0].1 + 3 * u * u * t * hatP[1].1 + 3 * u * t * t * hatP[2].1 + t * t * t * hatP[3].1
    let dx = 3 * u * u * (hatP[1].0 - hatP[0].0) + 6 * u * t * (hatP[2].0 - hatP[1].0) + 3 * t * t * (hatP[3].0 - hatP[2].0)
    let dy = 3 * u * u * (hatP[1].1 - hatP[0].1) + 6 * u * t * (hatP[2].1 - hatP[1].1) + 3 * t * t * (hatP[3].1 - hatP[2].1)
    let l = (dx * dx + dy * dy).squareRoot()
    return SpinePoint(x: x, y: y, r: 214 * pow(1 - t, 0.9) + 13 * t, nx: -dy / l, ny: dx / l, t: t)
}
let pompomCentre = (x: hatP[3].0 + 8, y: hatP[3].1 + 26)

/// Fur band along the island's top edge.
func bandSpan(_ x: Float) -> (top: Float, bottom: Float)? {
    guard let base = islandTop(x) else { return nil }
    let u = (x - island.cx) / island.hw
    guard abs(u) < 0.91 else { return nil }
    let w = smooth(0.91, 0.6, abs(u))
    // Soft rolled fur: lumpy top with fine tufts, a fuller roll below.
    let fluff = 6 * fbm(x * 0.04, 2.2, 3) + 3 * noise(x * 0.16, 7.7) + 1.6 * noise(x * 0.45, 1.1)
    let under = 18 + 4 * fbm(x * 0.05, 4.4, 2) + 1.5 * noise(x * 0.4, 9.9)
    return (base - (52 + fluff) * w, base + under * w)
}

/// Fur: a rolled band lit from above, made of fine strands with soft blue shade.
func furColor(_ x: Float, _ y: Float, t: Float) -> RGB {
    let roll = cos((t - 0.38) * 2.4)
    let tufts = fbm(x * 0.07, y * 0.07, 4)
    let strands = noise(x * 0.32, y * 0.05) * 0.5 + noise(x * 0.7, y * 0.12) * 0.25
    var light = 0.25 + 0.7 * roll + 0.28 * tufts + 0.12 * strands
    light -= 0.3 * smooth(0.82, 1, t) + 0.15 * smooth(0.12, 0, t)
    light = clamp01(light)
    let shade = RGB(0x8E9DBD), mid = RGB(0xE4E9F3), lit = RGB(0xFFFEFA)
    return light < 0.55 ? mix(shade, mid, light / 0.55) : mix(mid, lit, (light - 0.55) / 0.45)
}

/// Distance to the hat's cone (no shading), for its shadow.
func hatConeDistance(_ x: Float, _ y: Float) -> Float {
    guard x > 230, x < 850, y > 130, y < 660 else { return .infinity }
    var best = Float.infinity
    for p in spine { let dx = x - p.x, dy = y - p.y; best = min(best, (dx * dx + dy * dy).squareRoot() - p.r) }
    return best
}

func hatCone(_ x: Float, _ y: Float) -> (RGB, Float)? {
    guard x > 260, x < 820, y > 150, y < 640 else { return nil }
    if let top = islandTop(x), y > top + 6 { return nil }        // the fur band hides the base
    var best = Float.infinity, bi = 0
    for (i, p) in spine.enumerated() {
        let dx = x - p.x, dy = y - p.y
        let d = (dx * dx + dy * dy).squareRoot() - p.r
        if d < best { best = d; bi = i }
    }
    guard best < 1 else { return nil }
    let p = spine[bi]
    let off = (x - p.x) * p.nx + (y - p.y) * p.ny
    let across = clamp01(abs(off / p.r)) * (off < 0 ? -1 : 1)
    let depth = (max(0, 1 - across * across)).squareRoot()
    // Velvet: a soft cylinder lit from the upper left, deep in the core, with
    // a bright sheen where the nap turns away at the silhouette.
    let lx: Float = -0.5, ly: Float = -0.62, lz: Float = 0.6
    var light = max(0, (across * p.nx) * lx + (across * p.ny) * ly + depth * lz)
    // Creases: radiating up from the band, and one where the tip folds over.
    let base = smooth(0.32, 0.02, p.t)
    let creases = sin(across * 13 + 2.5 * fbm(x * 0.012, y * 0.012, 2)) * 0.5 + 0.5
    light *= 1 - 0.28 * base * (1 - creases)
    light *= 0.95 + 0.05 * fbm(x * 0.05, y * 0.05, 3)
    var c = mix(RGB(0x4A0510), RGB(0xC0182A), clamp01(light * 1.2))
    c = c + RGB(1.0, 0.42, 0.32) * (pow(1 - depth, 3) * 0.32 * (0.5 + 0.5 * light))   // velvet sheen at the edges
    c = c + RGB(1.0, 0.55, 0.5) * (pow(light, 9) * 0.25)
    c = c * (0.965 + 0.035 * noise(x * 0.9, y * 0.9))                                // pile
    if let band = bandSpan(x) { c = c * (1 - 0.4 * smooth(band.top - 22, band.top + 2, y)) }   // shade above the fur
    return (c, smooth(1, -1, best))
}

func pompom(_ x: Float, _ y: Float) -> (RGB, Float)? {
    let dx = x - pompomCentre.x, dy = y - pompomCentre.y
    let d = (dx * dx + dy * dy).squareRoot()
    guard d < 66 else { return nil }
    let angle = atan2(dy, dx)
    let edge = 42 + 4 * fbm(angle * 3 + 10, 1, 3) + 2.4 * noise(angle * 16, 3) + 1.4 * noise(angle * 40, 7)
    guard d < edge + 1 else { return nil }
    let nz = (max(0, 1 - (d / edge) * (d / edge))).squareRoot()
    var light = 0.3 + 0.7 * ((dx / edge) * -0.5 + (dy / edge) * -0.62 + nz * 0.6)
    light += 0.22 * fbm(x * 0.09, y * 0.09, 4) + 0.08 * noise(x * 0.4, y * 0.4)
    light = clamp01(light)
    let c = light < 0.55 ? mix(RGB(0x8E9DBD), RGB(0xE4E9F3), light / 0.55) : mix(RGB(0xE4E9F3), RGB(0xFFFEFA), (light - 0.55) / 0.45)
    return (c, smooth(edge + 1, edge - 1.5, d))
}

// MARK: Pumpkin

// A whole pumpkin with the island inside: only its eyes show, through two
// carved holes lit from within. The ribs are meridians on the body, so they
// curve together at the top and bottom like a real pumpkin's.
let pumpkin = (cx: Float(512), cy: Float(566), a: Float(318), b: Float(246))
let ribs: Float = 5
let holeA: Float = 56, holeB: Float = 74

func pumpkinTop(_ x: Float) -> Float? {
    let u = (x - pumpkin.cx) / pumpkin.a
    guard abs(u) < 1 else { return nil }
    return pumpkin.cy - pumpkin.b * (1 - u * u).squareRoot()
}

func pumpkinCoords(_ x: Float, _ y: Float) -> (lx: Float, ly: Float, lon: Float, q: Float) {
    let lx = (x - pumpkin.cx) / pumpkin.a, ly = (y - pumpkin.cy) / pumpkin.b
    let lon = lx / max(0.12, (1 - min(ly * ly, 0.99)).squareRoot())
    let phase = (clamp01(lon * 0.5 + 0.5)) * ribs
    let f = phase - phase.rounded(.down)
    return (lx, ly, lon, (f - 0.5) * 2)
}

func pumpkinBody(_ x: Float, _ y: Float) -> Float? {
    guard x > 150, x < 874, y > 300, y < 840 else { return nil }
    let k = pumpkinCoords(x, y)
    let side = (max(0, 1 - k.ly * k.ly)).squareRoot()
    return ellipse(x, y, cx: pumpkin.cx, cy: pumpkin.cy, a: pumpkin.a, b: pumpkin.b) - 7 * (1 - k.q * k.q) * side + 3
}

func pumpkinWall(_ x: Float, _ y: Float) -> RGB {
    let k = pumpkinCoords(x, y)
    let side = (max(0, 1 - k.ly * k.ly)).squareRoot()
    let nx = k.lx + 0.42 * k.q * side, ny = k.ly * 0.9
    let nz = (max(0, 1 - nx * nx - ny * ny)).squareRoot()
    var light = clamp01(0.22 + 0.8 * (nx * -0.5 + ny * -0.55 + nz * 0.66))
    light *= 1 - 0.5 * exp(-(1 - abs(k.q)) / 0.09) * side                 // grooves
    let dx = x - pumpkin.cx, dy = y - (pumpkin.cy - pumpkin.b + 18)
    light *= 1 - 0.35 * exp(-(dx * dx + dy * dy).squareRoot() / 46)         // dimple under the stem
    var c = light < 0.55 ? mix(RGB(0x6A2604), RGB(0xE06A14), light / 0.55) : mix(RGB(0xE06A14), RGB(0xFFB13E), (light - 0.55) / 0.45)
    c = c + RGB(1, 0.85, 0.6) * (pow(light, 14) * 0.4)
    c = c * (0.94 + 0.06 * fbm(k.lon * 9, k.ly * 30, 3))
    return c
}

func eyeCentres() -> [(x: Float, y: Float)] { [(island.cx - 86, island.cy + 6), (island.cx + 86, island.cy + 6)] }

/// Distance to the nearer carved hole, with a slightly hand-cut edge.
func holeDistance(_ x: Float, _ y: Float) -> (d: Float, cy: Float) {
    var best = Float.infinity, cy: Float = 0
    for e in eyeCentres() {
        let d = ellipse(x, y, cx: e.x, cy: e.y, a: holeA, b: holeB) + 2.2 * fbm(x * 0.06, y * 0.06, 2)
        if d < best { best = d; cy = e.y }
    }
    return (best, cy)
}

/// Snow on top of the pumpkin, around the stem.
func pumpkinSnow(_ x: Float) -> (top: Float, bottom: Float)? {
    guard let base = pumpkinTop(x) else { return nil }
    let u = (x - pumpkin.cx - 6) / 190
    guard abs(u) < 1 else { return nil }
    let w = pow(1 - u * u, 0.8)
    let h = (26 + 9 * fbm(x * 0.02 + 2, 0.5, 4) + 4 * noise(x * 0.09, 3.3)) * w
    let n = noise(x * 0.04, 6.1)
    let drip: Float = n > 0.4 ? 16 * ((n - 0.4) / 0.6).squareRoot() : 0
    return (base - h, base + (9 + drip) * smooth(0, 0.4, w))
}

let stemP = [(Float(512), Float(338)), (Float(506), Float(282)), (Float(552), Float(252))]
let stemPoints: [(x: Float, y: Float, r: Float, t: Float)] = (0...40).map { i in
    let t = Float(i) / 40, u = 1 - t
    return (u * u * stemP[0].0 + 2 * u * t * stemP[1].0 + t * t * stemP[2].0,
            u * u * stemP[0].1 + 2 * u * t * stemP[1].1 + t * t * stemP[2].1, 24 - 8 * t, t)
}
func stem(_ x: Float, _ y: Float) -> (RGB, Float)? {
    guard x > 470, x < 590, y > 220, y < 360 else { return nil }
    var best = Float.infinity, bt: Float = 0, across: Float = 0
    for p in stemPoints {
        let dx = x - p.x, dy = y - p.y, d = (dx * dx + dy * dy).squareRoot() - p.r
        if d < best { best = d; bt = p.t; across = dx / p.r }
    }
    guard best < 1 else { return nil }
    let light = clamp01(0.55 - 0.45 * across + 0.15 * (1 - bt))
    var c = mix(RGB(0x2F3A18), RGB(0x8A9550), light)
    c = c * (0.82 + 0.18 * (0.5 + 0.5 * sin(across * 9 + bt * 2)))       // ridges
    if bt > 0.93 { c = mix(c, RGB(0xC9C08A), 0.6) }                         // cut end
    return (c, smooth(1, -1, best))
}

// MARK: Composite

func sample(_ x: Float, _ y: Float) -> (RGB, Float) {
    var col = RGB(0, 0, 0), alpha: Float = 0
    func over(_ c: RGB, _ cov: Float) {
        guard cov > 0 else { return }
        col = c * cov + col * (1 - cov); alpha = cov + alpha * (1 - cov)
    }
    let d = roundedRect(x, y, cx: tile.cx, cy: tile.cy, hw: tile.hw, hh: tile.hh, r: tile.r)

    if layers.contains(.background) {
        if d > 0.75 {
            let s = roundedRect(x, y - 12, cx: tile.cx, cy: tile.cy, hw: tile.hw, hh: tile.hh, r: tile.r)
            over(RGB(0.02, 0.05, 0.12), 0.22 * exp(-max(0, s) / 14))
        } else {
            over(glass(x, y, d), smooth(0.75, -0.75, d))
        }
    }

    if layers.contains(.island), variant != .halloween {
        let di = roundedRect(x, y, cx: island.cx, cy: island.cy, hw: island.hw, hh: island.hh, r: island.hh)
        if di < 1 { over(islandGlass(x, y, di), smooth(1, -1, di)) }
        if let span = snowSpan(x), y > span.top - 1.5, y < span.bottom + 1.5 {
            let a = smooth(span.top - 1.5, span.top + 1.5, y) * smooth(span.bottom + 1.5, span.bottom - 1.5, y)
            let t = clamp01((y - span.top) / max(span.bottom - span.top, 1))
            over(snowColor(x, y, t: t, dome: min(span.bottom - span.top, 60) * 0.5), a)
        }
    }

    if variant == .christmas {
        if layers.contains(.hatCone), let (c, a) = hatCone(x, y) { over(c, a) }
        if layers.contains(.pompom), let (c, a) = pompom(x, y) { over(c, a) }
        if layers.contains(.hatBand), let span = bandSpan(x), y > span.top - 1.5, y < span.bottom + 1.5 {
            let a = smooth(span.top - 1.5, span.top + 1.5, y) * smooth(span.bottom + 1.5, span.bottom - 1.5, y)
            over(furColor(x, y, t: clamp01((y - span.top) / max(span.bottom - span.top, 1))), a)
        }
    }

    if variant == .halloween, layers.contains(.pumpkinFront) {
        if let bd = pumpkinBody(x, y), bd < 1 {
            var c = pumpkinWall(x, y)
            let (hd, hcy) = holeDistance(x, y)
            c = c * (1 - 0.18 * exp(-max(0, hd) / 2))                        // shade around the cut
            if hd < 1 {
                // Through the hole: the dark island lit by a candle, the cut
                // flesh glowing along the lower inside edge, and his eye.
                let inside = max(0, -hd)
                var inner = mix(RGB(0x07080D), RGB(0xFF8A1F), 0.5 * exp(-inside / 10))
                let lower = smooth(hcy - 10, hcy + 40, y)
                inner = mix(inner, RGB(0xFFC46A) * (0.8 + 0.2 * smooth(10, 0, inside)), smooth(13, 4, inside) * lower)
                if drawEyes {
                    for e in eyeCentres() {
                        let de = ellipse(x, y, cx: e.x, cy: e.y, a: eyeSize.a, b: eyeSize.b)
                        if de < 1 { inner = mix(inner, mix(RGB(0xFFFFFF), RGB(0xFFE2B8), clamp01((y - e.y + eyeSize.b) / (2 * eyeSize.b))), smooth(1, -1, de)) }
                    }
                }
                c = mix(c, inner, smooth(1, -1, hd))
            }
            over(c, smooth(1, -1, bd))
        }
        if let span = pumpkinSnow(x), y > span.top - 1.5, y < span.bottom + 1.5 {
            let a = smooth(span.top - 1.5, span.top + 1.5, y) * smooth(span.bottom + 1.5, span.bottom - 1.5, y)
            over(snowColor(x, y, t: clamp01((y - span.top) / max(span.bottom - span.top, 1)), dome: 14), a)
        }
        if let (c, a) = stem(x, y) { over(c, a) }
    }
    return (col, alpha)
}

/// The blue Liquid Glass tile: one smooth gradient from pale blue at the top
/// to deep saturated blue at the bottom, a thick rounded bevel that catches
/// light all the way round (brightest at the upper left), a fine bright edge,
/// and a soft deep-blue shadow under whatever sits on it.
func glass(_ x: Float, _ y: Float, _ d: Float) -> RGB {
    let depth = -d
    let e: Float = 1
    var nx = roundedRect(x + e, y, cx: tile.cx, cy: tile.cy, hw: tile.hw, hh: tile.hh, r: tile.r) - roundedRect(x - e, y, cx: tile.cx, cy: tile.cy, hw: tile.hw, hh: tile.hh, r: tile.r)
    var ny = roundedRect(x, y + e, cx: tile.cx, cy: tile.cy, hw: tile.hw, hh: tile.hh, r: tile.r) - roundedRect(x, y - e, cx: tile.cx, cy: tile.cy, hw: tile.hw, hh: tile.hh, r: tile.r)
    let nl = max((nx * nx + ny * ny).squareRoot(), 1e-4); nx /= nl; ny /= nl

    let t = clamp01((y - 100) / 824)
    let top = RGB(0x93BEFF), mid = RGB(0x2F78FF), deep = RGB(0x0038E6)
    var c = t < 0.45 ? mix(top, mid, smooth(0, 0.45, t)) : mix(mid, deep, smooth(0.45, 1, t))
    c = mix(c, RGB(0xBFD6FF), 0.10 * smooth(0.22, 0, t))                    // soft band of light across the top

    // Shadow under the object, deep blue rather than grey.
    let shade = RGB(0x0024A8)
    if variant == .halloween {
        let sh = ellipse(x, y, cx: 512, cy: pumpkin.cy + pumpkin.b - 30, a: 280, b: 48)
        c = mix(c, shade, 0.45 * exp(-max(0, sh) / 40))
    } else {
        if variant == .christmas {
            let hs = hatConeDistance(x - 14, y - 24)
            c = mix(c, shade, 0.3 * exp(-max(0, hs) / 26) * smooth(650, 560, y - 24) * smooth(240, 300, x - 14) * smooth(840, 780, x - 14))
        }
        let sh = roundedRect(x, y - 34, cx: island.cx, cy: island.cy, hw: island.hw + 6, hh: island.hh + 14, r: island.hh + 14)
        c = mix(c, shade, 0.5 * exp(-max(0, sh) / 42))
    }

    // The bevel: a rounded edge about 26 px wide that lightens towards the rim.
    let toLight = max(0, -nx * 0.6 - ny * 0.8), back = max(0, nx * 0.6 + ny * 0.8)
    let w: Float = 34
    let k = clamp01(1 - depth / w)
    let bevel = k * k * (3 - 2 * k)
    c = mix(c, RGB(0xD6E6FF), bevel * (0.36 + 0.5 * toLight + 0.16 * back))
    c = c * (1 - 0.10 * exp(-pow((depth - w) / 6, 2)) * (0.6 + 0.4 * back))   // seam where bevel meets the face
    c = c + RGB(1, 1, 1) * (exp(-depth / 1.8) * (0.35 + 0.65 * toLight) * 0.7)  // fine bright edge
    return c
}

/// The island as dark glass: a soft reflection across the top, a fine
/// specular edge, blue light refracted along the bottom, and the eyes.
func islandGlass(_ x: Float, _ y: Float, _ di: Float) -> RGB {
    let inside = -di
    let v = clamp01((y - (island.cy - island.hh)) / (2 * island.hh))
    let u = (x - island.cx) / island.hw
    var body = mix(RGB(0x121725), RGB(0x020308), pow(v, 0.8))
    let refl = smooth(0.5, 0.08, v) * smooth(2, 16, inside) * (1 - smooth(0.72, 0.98, abs(u)))
    body = mix(body, RGB(0.72, 0.8, 0.95), 0.13 * refl)
    let up = clamp01((island.cy - y) / island.hh)
    body = body + RGB(1, 1, 1) * (exp(-inside / 1.6) * (0.2 + 0.8 * up) * 0.8)
    body = body + RGB(0.75, 0.85, 1) * (exp(-inside / 7) * 0.12)              // soft glow all round the edge
    let down = clamp01((y - island.cy) / island.hh)
    body = body + RGB(0.35, 0.6, 1.0) * (exp(-inside / 14) * pow(down, 1.5) * 0.6)  // light gathering at the bottom
    // Diagonal streak of light on the upper left, like curved glass.
    let rx = (x - (island.cx - 150)) * 0.94 + (y - (island.cy - 52)) * 0.34
    let ry = -(x - (island.cx - 150)) * 0.34 + (y - (island.cy - 52)) * 0.94
    let streak = exp(-(rx * rx) / (2 * 46 * 46) - (ry * ry) / (2 * 9 * 9))
    body = body + RGB(0.8, 0.88, 1) * (streak * 0.22)
    if variant == .halloween { body = body + RGB(1, 0.45, 0.08) * (exp(-inside / 22) * down * 0.55) }
    if drawEyes {
        for ex in [island.cx - 86, island.cx + 86] {
            let de = ellipse(x, y, cx: ex, cy: island.cy + 6, a: 30, b: 50)
            if de < 1 {
                let ev = clamp01((y - (island.cy - 44)) / 100)
                var eye = mix(RGB(0xFFFFFF), RGB(0xD5E4FF), ev * ev)
                let gl = ellipse(x, y, cx: ex - 9, cy: island.cy - 18, a: 8, b: 11)
                eye = mix(eye, RGB(1, 1, 1), 0.6 * smooth(1, -1, gl))
                body = mix(body, eye, smooth(1, -1, de))
            }
        }
    }
    return body
}

// MARK: Output

func render() -> [UInt8] {
    var out = [UInt8](repeating: 0, count: size * size * 4)
    let ss = 4
    DispatchQueue.concurrentPerform(iterations: size) { py in
        var row = [UInt8](repeating: 0, count: size * 4)
        for px in 0..<size {
            var r: Float = 0, g: Float = 0, b: Float = 0, a: Float = 0
            for j in 0..<ss { for i in 0..<ss {
                let (c, alpha) = sample(Float(px) + (Float(i) + 0.5) / Float(ss), Float(py) + (Float(j) + 0.5) / Float(ss))
                r += min(max(c.r, 0), alpha); g += min(max(c.g, 0), alpha); b += min(max(c.b, 0), alpha); a += alpha   // premultiplied
            } }
            let n = Float(ss * ss)
            row[px * 4] = UInt8(r / n * 255 + 0.5); row[px * 4 + 1] = UInt8(g / n * 255 + 0.5)
            row[px * 4 + 2] = UInt8(b / n * 255 + 0.5); row[px * 4 + 3] = UInt8(a / n * 255 + 0.5)
        }
        out.withUnsafeMutableBufferPointer { buf in
            for k in 0..<row.count { buf[py * size * 4 + k] = row[k] }
        }
    }
    return out
}

func image(_ pixels: [UInt8]) -> CGImage {
    let data = CFDataCreate(nil, pixels, pixels.count)!
    return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

func png(_ img: CGImage, _ px: Int) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: px, height: px))
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

/// A transparent layer, cropped to what it draws, as a positioned <image>.
func layerImage(_ set: Set<Layer>, cls: String = "") -> String {
    layers = set; drawEyes = false
    let px = render()
    layers = Set(Layer.allCases); drawEyes = true
    var minX = size, minY = size, maxX = 0, maxY = 0
    for y in 0..<size { for x in 0..<size where px[(y * size + x) * 4 + 3] > 0 {
        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
    } }
    guard maxX >= minX else { return "" }
    let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    let crop = image(px).cropping(to: rect)!
    let data = NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])!
    let c = cls.isEmpty ? "" : " class=\"\(cls)\""
    return "<image\(c) x=\"\(minX)\" y=\"\(minY)\" width=\"\(Int(rect.width))\" height=\"\(Int(rect.height))\" href=\"data:image/png;base64,\(data.base64EncodedString())\"/>"
}

/// The tile and everything that never moves, as a JPEG clipped to the tile.
func baseImage(_ set: Set<Layer>) -> String {
    layers = set; drawEyes = false
    let px = render()
    layers = Set(Layer.allCases); drawEyes = true
    let crop = image(px).cropping(to: CGRect(x: 100, y: 100, width: 824, height: 824))!
    let ctx = CGContext(data: nil, width: 824, height: 824, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0.09, green: 0.42, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 824, height: 824))
    ctx.draw(crop, in: CGRect(x: 0, y: 0, width: 824, height: 824))
    let jpeg = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.86])!
    return "<image x=\"100\" y=\"100\" width=\"824\" height=\"824\" clip-path=\"url(#tile)\" href=\"data:image/jpeg;base64,\(jpeg.base64EncodedString())\"/>"
}

func eyes() -> String {
    let cy = Int(island.cy + 6)
    return [island.cx - 86, island.cx + 86].map { cx in
        """
          <g class="look" style="transform-origin: \(Int(cx))px \(cy)px"><g class="blink" style="transform-origin: \(Int(cx))px \(cy)px">
            <ellipse cx="\(Int(cx))" cy="\(cy)" rx="\(Int(eyeSize.a))" ry="\(Int(eyeSize.b))" fill="url(\(variant == .halloween ? "#eyeWarm" : "#eye"))"/>
          </g></g>
        """
    }.joined(separator: "\n")
}

/// A few snowflakes drifting down inside the tile.
func snowfall() -> String {
    let flakes: [(x: Int, r: Double, d: Double, delay: Double, dx: Int)] = [
        (180, 4, 9, 0, 30), (300, 3, 11, -4, -20), (420, 5, 8.5, -2, 25), (560, 3, 12, -7, -30), (690, 4, 10, -1, 20),
        (820, 3, 9.5, -5, -25), (240, 2.5, 13, -9, 15), (630, 5, 9, -3.5, -15), (760, 2.5, 12.5, -6, 30), (370, 3.5, 10.5, -8, -10)]
    let items = flakes.map { f in
        "<circle class=\"flake\" cx=\"\(f.x)\" cy=\"60\" r=\"\(f.r)\" style=\"--d: \(f.d)s; --delay: \(f.delay)s; --dx: \(f.dx)px\"/>"
    }.joined(separator: "\n    ")
    return "<g clip-path=\"url(#tile)\" fill=\"#FFFFFF\" filter=\"url(#soft)\">\n    \(items)\n  </g>"
}

/// Eye movement shared by every version: quick saccades with a slight
/// overshoot, uneven holds, a squash while looking up, a blink on the way back.
let eyeCSS = """
    .look { animation: look 8s infinite; }
    .blink { animation: blink 8s infinite; }
    @keyframes blink {
      0%, 10% { transform: scaleY(1); animation-timing-function: cubic-bezier(0.5, 0, 1, 0.6); }
      11.5% { transform: scaleY(0.06); animation-timing-function: cubic-bezier(0, 0.4, 0.4, 1); }
      13.5%, 67% { transform: scaleY(1); animation-timing-function: cubic-bezier(0.5, 0, 1, 0.6); }
      68.5% { transform: scaleY(0.08); animation-timing-function: cubic-bezier(0, 0.4, 0.4, 1); }
      71%, 100% { transform: scaleY(1); }
    }
    @keyframes look {
      0%, 21% { transform: translate(0, 0) scale(1, 1); animation-timing-function: cubic-bezier(0.35, 0, 0.15, 1); }
      24% { transform: translate(1px, -23px) scale(1.01, 0.93); animation-timing-function: ease-out; }
      26.5% { transform: translate(0, -20px) scale(1, 0.95); }
      35% { transform: translate(-1px, -21px) scale(1, 0.95); animation-timing-function: cubic-bezier(0.35, 0, 0.15, 1); }
      37.5% { transform: translate(-24px, -19px) scale(1, 0.95); animation-timing-function: ease-out; }
      39.5% { transform: translate(-20px, -20px) scale(1, 0.95); }
      46% { transform: translate(-21px, -21px) scale(1, 0.95); animation-timing-function: cubic-bezier(0.4, 0, 0.1, 1); }
      50% { transform: translate(24px, -19px) scale(1, 0.95); animation-timing-function: ease-out; }
      52% { transform: translate(20px, -20px) scale(1, 0.95); }
      59% { transform: translate(19px, -21px) scale(1, 0.95); animation-timing-function: cubic-bezier(0.35, 0, 0.15, 1); }
      61.5% { transform: translate(-2px, -20px) scale(1, 0.95); animation-timing-function: ease-out; }
      63% { transform: translate(0, -20px) scale(1, 0.95); animation-timing-function: cubic-bezier(0.45, 0, 0.2, 1); }
      68% { transform: translate(0, 2px) scale(1, 1.02); animation-timing-function: ease-out; }
      71% { transform: translate(0, 0) scale(1, 1); }
      85% { transform: translate(1px, 0) scale(1, 1); }
      100% { transform: translate(0, 0) scale(1, 1); }
    }
    .flake { animation: fall var(--d) linear infinite; animation-delay: var(--delay); opacity: 0; }
    @keyframes fall {
      0% { transform: translate(0, 0); opacity: 0; }
      8%, 88% { opacity: 0.85; }
      100% { transform: translate(var(--dx), 880px); opacity: 0; }
    }
"""

func animatedSVG() -> String {
    var body = "", css = eyeCSS, defs = ""
    switch variant {
    case .standard:
        body = "\(baseImage([.background, .island]))\n\(eyes())"
    case .christmas:
        let p3 = hatP[3]
        body = """
        \(baseImage([.background, .island]))
        \(eyes())
          <g class="cone">
            \(layerImage([.hatCone]))
            <g class="pompom">\(layerImage([.pompom]))</g>
          </g>
          \(layerImage([.hatBand]))
          \(snowfall())
        """
        css += """
            .cone { transform-origin: 512px 440px; animation: sway 5.2s ease-in-out infinite; }
            .pompom { transform-origin: \(Int(p3.0))px \(Int(p3.1))px; animation: swing 5.2s ease-in-out infinite; animation-delay: -0.7s; }
            @keyframes sway { 0%, 100% { transform: rotate(-1.6deg); } 50% { transform: rotate(2deg); } }
            @keyframes swing { 0%, 100% { transform: rotate(-9deg); } 50% { transform: rotate(10deg); } }

        """
    case .halloween:
        let holes = eyeCentres().map { "<ellipse cx=\"\(Int($0.x))\" cy=\"\(Int($0.y))\" rx=\"\(Int(holeA - 1))\" ry=\"\(Int(holeB - 1))\"/>" }.joined()
        let glows = eyeCentres().map { "<ellipse cx=\"\(Int($0.x))\" cy=\"\(Int($0.y + 10))\" rx=\"\(Int(holeA + 26))\" ry=\"\(Int(holeB + 24))\" fill=\"url(#glow)\"/>" }.joined()
        defs = """
            <radialGradient id="glow" cx="0.5" cy="0.5" r="0.5">
              <stop offset="0" stop-color="#FFB547" stop-opacity="0.55"/><stop offset="0.6" stop-color="#FF8A1F" stop-opacity="0.22"/><stop offset="1" stop-color="#FF8A1F" stop-opacity="0"/>
            </radialGradient>
            <linearGradient id="eyeWarm" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#FFE2B8"/></linearGradient>
            <clipPath id="holes">\(holes)</clipPath>
        """
        body = """
        \(baseImage([.background]))
          <g class="wobble">
            \(layerImage([.pumpkinFront]))
            <g clip-path="url(#holes)">
        \(eyes())
              <g class="flicker" style="mix-blend-mode: screen">\(glows)</g>
            </g>
          </g>
          \(snowfall())
        """
        css += """
            .wobble { transform-origin: 512px 818px; animation: wobble 4.4s ease-in-out infinite; }
            @keyframes wobble {
              0%, 100% { transform: rotate(0deg) scale(1, 1); }
              22% { transform: rotate(-1.4deg) scale(1.006, 0.994); }
              50% { transform: rotate(0.4deg) scale(0.996, 1.006); }
              74% { transform: rotate(1.3deg) scale(1.005, 0.995); }
            }
            .flicker { animation: flicker 2.7s linear infinite; }
            @keyframes flicker {
              0% { opacity: 0.7; } 6% { opacity: 0.45; } 11% { opacity: 0.9; } 19% { opacity: 0.62; } 27% { opacity: 1; }
              36% { opacity: 0.55; } 44% { opacity: 0.82; } 57% { opacity: 0.6; } 69% { opacity: 0.95; } 81% { opacity: 0.66; } 100% { opacity: 0.7; }
            }

        """
    }
    return """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="Stitchy">
      <title>Stitchy</title>
      <defs>
        <clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>
        <linearGradient id="eye" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stop-color="#FFFFFF"/><stop offset="0.55" stop-color="#F7FAFF"/><stop offset="1" stop-color="#D5E4FF"/>
        </linearGradient>
        <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">
          <feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#050C1F" flood-opacity="0.28"/>
        </filter>
        <filter id="soft"><feGaussianBlur stdDeviation="0.8"/></filter>
    \(defs)
      </defs>
      <style>
    \(css)
        @media (prefers-reduced-motion: reduce) { * { animation: none !important; } .flake { display: none; } }
      </style>
      <g filter="url(#shadow)">
      \(body)
      </g>
    </svg>

    """
}

func write(_ data: Data, _ path: String) throws { try data.write(to: root.appendingPathComponent(path)) }

if args.count > 1 {
    // Preview: one PNG per version.
    for v in Variant.allCases {
        setVariant(v)
        try png(image(render()), 1024).write(to: URL(fileURLWithPath: args[1]).appendingPathComponent("icon-\(v.rawValue).png"))
    }
    exit(0)
}

for v in Variant.allCases {
    setVariant(v)
    let full = image(render())
    let suffix = v == .standard ? "" : "-\(v.rawValue)"
    try write(png(full, 1024), "docs/logo/stitchy-icon\(suffix)-1024.png")
    try animatedSVG().write(to: root.appendingPathComponent("docs/logo/stitchy-icon\(suffix)-animated.svg"), atomically: true, encoding: .utf8)
    guard v == .standard else { continue }
    try write(png(full, 256), "docs/icon.png")
    let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
    try? FileManager.default.removeItem(at: iconset)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            try png(full, base * scale).write(to: iconset.appendingPathComponent(name))
        }
    }
    let out = root.appendingPathComponent("Stitchy/Resources/AppIcon.icns")
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    task.arguments = ["-c", "icns", iconset.path, "-o", out.path]
    try task.run()
    task.waitUntilExit()
    print(task.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
}
print("Wrote docs/logo")
