// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// The iPhone's slim system alert: no taller than the island, an icon or a word on the left,
/// a battery, ring, word or symbol on the right, and the camera clear in between.
struct IslandPill: View {
    enum Trailing: Equatable { case battery(Int), ring(Double), level(Double), word(String), symbol(String) }
    var symbol: String
    /// Replaces the symbol ("Charging").
    var label: String?
    var tint: Color
    var trailing: Trailing
    @State private var appeared = false
    @Environment(AppSettings.self) private var settings

    private static let maxWord: CGFloat = 132
    /// Beside a charge ring the device itself stays white.
    private var isRing: Bool { if case .ring = trailing { true } else { false } }

    /// How far the island reaches past its resting width on each side.
    var side: CGFloat {
        func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width }
        return switch trailing {
        case .battery: max(label.map(width) ?? 0, 72) + 26
        case .level: 88
        case .word(let s): min(max(width(s) + 24, 44), Self.maxWord + 24)
        case .ring, .symbol: 44
        }
    }

    var body: some View {
        let shift: CGFloat = appeared || settings.reduceMotion || SnapshotRenderer.isRendering ? 0 : 26
        HStack(spacing: 0) {
            Group {
                if let label {
                    Text(label).foregroundStyle(.white)
                } else if case .level(let level) = trailing {
                    // The speaker's waves light up with the level; the symbol never changes width.
                    Image(systemName: symbol, variableValue: level).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace)).frame(width: 24, alignment: .leading)
                } else {
                    SymbolIcon(name: symbol, size: 19).font(.system(size: 16, weight: .semibold)).foregroundStyle(isRing ? .white : tint)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .offset(x: shift)
            Spacer(minLength: 0)
            end.offset(x: -shift)
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Both ends come out from behind the camera.
        .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { appeared = true } }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var end: some View {
        switch trailing {
        case .battery(let percent):
            HStack(spacing: 5) {
                Text("\(percent)%").monospacedDigit().foregroundStyle(tint)
                IslandBattery(percent: percent, tint: tint, height: 13)
            }
        case .ring(let fraction):
            ProgressRing(fraction: appeared || settings.reduceMotion || SnapshotRenderer.isRendering ? fraction : 0, color: tint, lineWidth: 2.6)
                .animation(.easeOut(duration: 0.7).delay(0.15), value: appeared)
                // A low level is worth reading, so it gets its number.
                .overlay { if fraction <= 0.2 { Text("\(Int((fraction * 100).rounded()))").font(.system(size: 9, weight: .bold)).foregroundStyle(tint) } }
                .frame(width: 20, height: 20)
                .accessibilityElement().accessibilityLabel("\(Int((fraction * 100).rounded())) percent")
        case .level(let level):
            // iOS's volume bar: one smooth white fill, no knob.
            Capsule().fill(.white.opacity(0.24))
                .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: 66 * min(max(level, 0), 1)) }
                .clipShape(Capsule())
                .frame(width: 66, height: 7)
                .animation(settings.reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.9), value: level)
                .accessibilityElement().accessibilityLabel("\(Int((level * 100).rounded())) percent")
        case .word(let word):
            Text(word).minimumScaleFactor(0.8).foregroundStyle(tint).frame(maxWidth: Self.maxWord, alignment: .trailing)
        case .symbol(let name):
            Image(systemName: name).font(.system(size: 17, weight: .medium)).foregroundStyle(tint).symbolEffect(.bounce, value: appeared)
        }
    }
}

/// iOS's borderless battery: a dim shell in the tint and a bright level.
struct IslandBattery: View {
    let percent: Int
    let tint: Color
    let height: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: height * 0.33, style: .continuous), width = height * 2
        HStack(spacing: height * 0.08) {
            shape.fill(tint.opacity(0.38))
                .overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: max(width * CGFloat(min(max(percent, 0), 100)) / 100, height * 0.2)) }
                .clipShape(shape)
                .frame(width: width, height: height)
            Capsule().fill(tint.opacity(0.5)).frame(width: height * 0.12, height: height * 0.36)
        }
        .accessibilityHidden(true)
    }
}

/// The low battery alert's right end: a tinted capsule whose battery sends out a pulse.
private struct BatteryCapsule: View {
    let percent: Int
    let tint: Color
    @State private var pulsing = false
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let still = settings.reduceMotion || SnapshotRenderer.isRendering
        Capsule().fill(tint.opacity(0.24))
            .overlay {
                Circle().stroke(tint.opacity(0.7), lineWidth: 1.5)
                    .frame(width: 58, height: 58)
                    .scaleEffect(pulsing ? 1.5 : 0.1).opacity(pulsing ? 0 : 1)
                    .offset(x: -16)   // from the level, not the middle
                    .animation(.easeOut(duration: 1.5).repeatForever(autoreverses: false), value: pulsing)
                    .opacity(still ? 0 : 1)
            }
            .clipShape(Capsule())
            .overlay { IslandBattery(percent: percent, tint: tint, height: 20) }
            .frame(width: 74, height: 48)
            .onAppear { if !still { pulsing = true } }
    }
}

/// The iPhone's tall alert: a picture or symbol, two lines, and something to read or press on the right.
struct AlertIslandView: View {
    let event: ActivityEvent
    /// Height of the camera to stay under; 0 when the island floats.
    var cameraHeight: CGFloat = 0
    @State private var appeared = false
    @Environment(AppSettings.self) private var settings
    @Environment(IslandModel.self) private var model

    var body: some View {
        if let pill = event.pillView { pill.accessibilityLabel([event.title, event.detail].compactMap(\.self).joined(separator: ", ")) } else { card }
    }

    private var card: some View {
        HStack(spacing: 11) {
            if event.battery == nil { leading.scaleEffect(appeared || settings.reduceMotion || SnapshotRenderer.isRendering ? 1 : 0.6) }
            VStack(alignment: .leading, spacing: 2) {
                if event.answer != nil, let detail = event.detail { subtitle(detail) }   // calls: "mobile" over the name
                Text(event.title).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                if event.answer == nil, let detail = event.detail, !detail.isEmpty { subtitle(detail) }
            }
            .lineLimit(1)
            .padding(.leading, event.battery == nil ? 0 : 10)
            Spacer(minLength: 4)
            trailing
        }
        .padding(.leading, 16).padding(.trailing, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, cameraHeight)
        .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { appeared = true } }
    }

    private func subtitle(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
    }

    @ViewBuilder private var leading: some View {
        if let agent = event.mascot {
            AgentMascot(agent: agent, state: event.mascotState).frame(width: 42, height: 42)
                .offset(y: agent == .claude ? -7 : 0)   // its clips keep headroom for jumps
        } else if let artwork = event.artwork {
            ArtworkView(image: artwork, size: 44, radius: 10)
        } else {
            SymbolIcon(name: event.symbol, size: 32).font(.system(size: 26, weight: .medium)).foregroundStyle(event.tint)
                .symbolEffect(.bounce, value: appeared)
                .frame(width: 40, height: 44)
        }
    }

    @ViewBuilder private var trailing: some View {
        if let battery = event.battery {
            BatteryCapsule(percent: battery, tint: event.tint)
        } else if let answer = event.answer {
            HStack(spacing: 10) {
                callButton("phone.down.fill", .red, "Decline") { answer(false) }
                callButton("phone.fill", .green, "Accept") { answer(true) }
            }
        } else if let symbol = event.trailingSymbol {
            Image(systemName: symbol).font(.system(size: 30, weight: .regular)).foregroundStyle(event.tint).symbolEffect(.bounce, value: appeared)
        } else if let fraction = event.percent {
            ProgressRing(fraction: fraction, color: event.tint, lineWidth: 4)
                .overlay { Text("\(Int((fraction * 100).rounded()))").font(.system(size: 12, weight: .bold)).foregroundStyle(event.tint) }
                .frame(width: 38, height: 38)
        } else if let text = event.trailing {
            // Clock's big thin digits; longer values stay readable.
            Text(text).font(.system(size: text.count <= 5 ? 32 : 17, weight: text.count <= 5 ? .light : .medium)).monospacedDigit()
                .foregroundStyle(event.tint).lineLimit(1).fixedSize()
        }
    }

    private func callButton(_ symbol: String, _ color: Color, _ title: String, action: @escaping () -> Void) -> some View {
        Button { model.dismissAlert(event.id); action() } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 42, height: 42).background(Circle().fill(color)).contentShape(Circle())
        }
        .buttonStyle(PressableStyle()).help(title).accessibilityLabel(title)
    }
}
