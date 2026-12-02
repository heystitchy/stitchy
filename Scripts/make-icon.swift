// SPDX-License-Identifier: GPL-3.0-or-later
// Renders Stitchy's app icon into Stitchy/Resources/AppIcon.icns.
// Run: swift Scripts/make-icon.swift [preview.png]
//
// The knot logo on a light macOS tile. Geometry comes from docs/logo/geometry.json,
// written by Scripts/make-logo-svg.py (which also writes the SVG and animated
// versions), so the icon and the SVGs always match.
import AppKit

let size: CGFloat = 1024
let args = CommandLine.arguments
let root = URL(fileURLWithPath: args[0]).deletingLastPathComponent().deletingLastPathComponent()

let json = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("docs/logo/geometry.json"))) as! [String: Any]
let strands = json["strands"] as! [[String: Any]]
let radius = CGFloat((json["radius"] as! NSNumber).doubleValue)
let width = CGFloat((json["width"] as! NSNumber).doubleValue)
let gap = CGFloat((json["gap"] as! NSNumber).doubleValue)

func color(_ hex: String, _ a: CGFloat = 1) -> CGColor {
    let n = UInt32(hex.dropFirst(), radix: 16) ?? 0
    return CGColor(srgbRed: CGFloat(n >> 16 & 0xff) / 255, green: CGFloat(n >> 8 & 0xff) / 255, blue: CGFloat(n & 0xff) / 255, alpha: a)
}
func point(_ v: Any?) -> CGPoint { let a = v as! [Double]; return CGPoint(x: a[0], y: a[1]) }
func degrees(_ v: Any?) -> CGFloat { CGFloat((v as! NSNumber).doubleValue) * .pi / 180 }

func draw(_ ctx: CGContext) {
    ctx.translateBy(x: 0, y: size); ctx.scaleBy(x: 1, y: -1)   // SVG coordinates (y down)
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = CGPath(roundedRect: tileRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Light tile: white to soft grey, soft shadow, fine rim.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: color("#0B1220", 0.18))
    ctx.addPath(tile); ctx.setFillColor(color("#FFFFFF")); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    ctx.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                      colors: [color("#FFFFFF"), color("#EEF1F6")] as CFArray, locations: [0, 1])!,
                           start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    ctx.restoreGState()
    ctx.addPath(CGPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), cornerWidth: 183, cornerHeight: 183, transform: nil))
    ctx.setStrokeColor(color("#D5DAE3")); ctx.setLineWidth(4); ctx.strokePath()

    // The knot, inset in the tile. Each strand is drawn in its own layer and the
    // strands crossing over it are erased from that layer with a gap around them.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512); ctx.scaleBy(x: 1.02, y: 1.02); ctx.translateBy(x: -512, y: -512)
    for st in strands {
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        let path = CGMutablePath()
        path.addArc(center: point(st["lobe"]), radius: radius, startAngle: degrees(st["theta0"]), endAngle: degrees(st["theta1"]), clockwise: true)
        path.addLine(to: point(st["lineEnd"]))
        ctx.addPath(path)
        ctx.setStrokeColor(color(json["color"] as! String)); ctx.setLineWidth(width); ctx.setLineCap(.butt); ctx.strokePath()
        ctx.setBlendMode(.clear)
        for seg in st["cutters"] as! [[Any]] {
            ctx.move(to: point(seg[0])); ctx.addLine(to: point(seg[1]))
            ctx.setLineWidth(width + 2 * gap); ctx.strokePath()
        }
        ctx.setBlendMode(.normal)
        ctx.endTransparencyLayer()
    }
    ctx.restoreGState()
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    g.cgContext.interpolationQuality = .high
    g.cgContext.scaleBy(x: CGFloat(px) / size, y: CGFloat(px) / size)
    draw(g.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

if args.count > 1 {
    try render(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
    try render(64).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1].replacingOccurrences(of: ".png", with: "-64.png")))
    exit(0)
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try render(base * scale).representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
let out = root.appendingPathComponent("Stitchy/Resources/AppIcon.icns")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try task.run()
task.waitUntilExit()
print(task.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
