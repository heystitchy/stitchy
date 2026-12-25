// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore
import SwiftUI

/// The weather outside, moving: rain and snow fall, clouds drift, stars twinkle, the sun breathes.
/// Core Animation runs it in the render server, so it costs the app almost nothing while it's on screen.
struct SkyView: View {
    enum Scene: Equatable { case sun, stars, clouds, fog, rain, storm, snow }
    let scene: Scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !SnapshotRenderer.isRendering { SkyLayer(scene: scene, moving: !reduceMotion).allowsHitTesting(false).accessibilityHidden(true) }
    }

    /// WMO weather codes, as Open-Meteo reports them.
    static func scene(_ code: Int, isDay: Bool) -> Scene {
        switch code {
        case 0, 1: isDay ? .sun : .stars
        case 45, 48: .fog
        case 51...67, 80...82: .rain
        case 71...77, 85, 86: .snow
        case 95...99: .storm
        default: .clouds
        }
    }
}

private struct SkyLayer: NSViewRepresentable {
    let scene: SkyView.Scene
    let moving: Bool
    func makeNSView(context: Context) -> SkyNSView { SkyNSView() }
    func updateNSView(_ view: SkyNSView, context: Context) { view.show(scene, moving: moving) }
}

final class SkyNSView: NSView {
    private var shown: (scene: SkyView.Scene, moving: Bool, size: CGSize)?
    private var wanted: (scene: SkyView.Scene, moving: Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ scene: SkyView.Scene, moving: Bool) { wanted = (scene, moving); rebuild() }
    override func layout() { super.layout(); rebuild() }

    private func rebuild() {
        guard let wanted, let root = layer, bounds.width > 0, bounds.height > 0 else { return }
        if let shown, shown.scene == wanted.scene, shown.moving == wanted.moving, shown.size == bounds.size { return }
        shown = (wanted.scene, wanted.moving, bounds.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        for layer in layers(wanted.scene) { root.addSublayer(layer) }
        if !wanted.moving { root.sublayers?.forEach { $0.removeAllAnimations(); $0.sublayers?.forEach { $0.removeAllAnimations() } } }
        CATransaction.commit()
    }

    private func layers(_ scene: SkyView.Scene) -> [CALayer] {
        switch scene {
        case .sun: [glow()]
        case .stars: stars()
        case .clouds: clouds(opacity: 0.2)
        case .fog: clouds(opacity: 0.3)
        // Falling weather is all movement; without motion only its clouds stay.
        case .rain: clouds(opacity: 0.12) + (wanted?.moving == true ? [falling(rain: true)] : [])
        case .storm: clouds(opacity: 0.12) + (wanted?.moving == true ? [falling(rain: true), flash()] : [])
        case .snow: clouds(opacity: 0.12) + (wanted?.moving == true ? [falling(rain: false)] : [])
        }
    }

    private func blob(_ size: CGSize, _ color: NSColor) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.type = .radial
        g.colors = [color.cgColor, color.withAlphaComponent(color.alphaComponent * 0.4).cgColor, color.withAlphaComponent(0).cgColor]
        g.locations = [0, 0.5, 1]
        g.startPoint = CGPoint(x: 0.5, y: 0.5)
        g.endPoint = CGPoint(x: 1, y: 1)
        g.bounds = CGRect(origin: .zero, size: size)
        return g
    }

    private func loop(_ key: String, _ values: [CGFloat], _ duration: CFTimeInterval, offset: CFTimeInterval = 0) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: key)
        a.values = values
        a.duration = duration
        a.repeatCount = .infinity
        a.timeOffset = offset
        a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: max(values.count - 1, 1))
        return a
    }

    private func glow() -> CALayer {
        let sun = blob(CGSize(width: 190, height: 190), NSColor(calibratedRed: 1, green: 0.93, blue: 0.7, alpha: 0.75))
        sun.position = CGPoint(x: bounds.maxX - 26, y: bounds.maxY - 30)
        sun.add(loop("transform.scale", [1, 1.16, 1], 7), forKey: "breathe")
        return sun
    }

    private func stars() -> [CALayer] {
        // Fixed places, so the same night sky comes back each time.
        (0..<22).map { i in
            let star = CALayer()
            let d: CGFloat = i % 5 == 0 ? 2.2 : 1.3
            star.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            star.cornerRadius = d / 2
            star.backgroundColor = NSColor.white.cgColor
            star.opacity = 0.5
            star.position = CGPoint(x: bounds.width * CGFloat((i * 37) % 97) / 97, y: bounds.height * (0.25 + 0.75 * CGFloat((i * 61) % 89) / 89))
            star.add(loop("opacity", [0.15, 0.9, 0.15], 2.6 + Double(i % 7) * 0.5, offset: Double(i) * 0.7), forKey: "twinkle")
            return star
        }
    }

    private func clouds(opacity: CGFloat) -> [CALayer] {
        let shapes: [(w: CGFloat, h: CGFloat, y: CGFloat, time: CFTimeInterval)] = [(170, 70, 0.86, 38), (130, 52, 0.62, 29), (200, 80, 0.34, 47)]
        return shapes.enumerated().map { i, s in
            let cloud = blob(CGSize(width: s.w, height: s.h), NSColor.white.withAlphaComponent(opacity))
            cloud.position = CGPoint(x: bounds.midX, y: bounds.height * s.y)
            // In from one side, out of the other; both ends are off the card, so the loop never shows.
            let drift = CABasicAnimation(keyPath: "position.x")
            drift.fromValue = -s.w / 2
            drift.toValue = bounds.width + s.w / 2
            drift.duration = s.time
            drift.repeatCount = .infinity
            drift.timeOffset = s.time * (0.2 + 0.3 * Double(i))
            cloud.add(drift, forKey: "drift")
            return cloud
        }
    }

    private func falling(rain: Bool) -> CALayer {
        let emitter = CAEmitterLayer()
        emitter.frame = bounds
        emitter.emitterShape = .line
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 8)
        emitter.emitterSize = CGSize(width: bounds.width * 1.3, height: 1)
        let cell = CAEmitterCell()
        cell.contents = Self.dot(rain ? CGSize(width: 1, height: 11) : CGSize(width: 3, height: 3))
        cell.color = NSColor.white.withAlphaComponent(rain ? 0.38 : 0.8).cgColor
        cell.birthRate = rain ? 42 : 13
        cell.velocity = rain ? 260 : 30
        cell.velocityRange = rain ? 50 : 14
        cell.lifetime = Float((bounds.height + 20) / (cell.velocity - cell.velocityRange))
        cell.emissionLongitude = -.pi / 2
        cell.emissionRange = rain ? 0 : 0.5
        cell.scaleRange = rain ? 0.2 : 0.5
        emitter.emitterCells = [cell]
        emitter.beginTime = CACurrentMediaTime() - 8   // already falling when the page opens
        return emitter
    }

    private func flash() -> CALayer {
        let light = CALayer()
        light.frame = bounds
        light.backgroundColor = NSColor.white.cgColor
        light.opacity = 0
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = [0, 0, 0.28, 0.05, 0.16, 0]
        a.keyTimes = [0, 0.9, 0.915, 0.93, 0.945, 1]
        a.duration = 9
        a.repeatCount = .infinity
        light.add(a, forKey: "flash")
        return light
    }

    private static func dot(_ size: CGSize) -> CGImage? {
        let scale: CGFloat = 2
        guard let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        c.setFillColor(.white)
        c.addPath(CGPath(roundedRect: r, cornerWidth: r.width / 2, cornerHeight: r.width / 2, transform: nil))
        c.fillPath()
        return c.makeImage()
    }
}
