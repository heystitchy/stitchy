// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Tools ▸ Prompter: a script that scrolls up just under the camera, so you can read while
/// looking at the lens. Edit, then press Play; speed is adjustable while it runs.
struct TeleprompterView: View {
    @AppStorage("teleprompterScript") private var script = ""
    @AppStorage("teleprompterSpeed") private var speed = 28.0   // points per second
    @State private var playing = false
    @State private var editing = true
    /// Scroll distance banked before the current run, and when that run started.
    @State private var banked: Double = 0
    @State private var runStart: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if editing {
                    TextEditor(text: $script)
                        .font(.system(size: 13, weight: .medium))
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if script.isEmpty {
                                Text("Paste or type your script…").font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Color.tertiaryText).padding(.leading, 5).allowsHitTesting(false)
                            }
                        }
                } else {
                    TimelineView(.animation(paused: !playing)) { context in
                        Text(script)
                            .font(.system(size: 22, weight: .bold))
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .offset(y: 60 - offset(at: context.date))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()
                    // Fade the top and bottom so lines slide in and out softly.
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                                 .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .contentShape(Rectangle())
                    .onTapGesture { toggle() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            HStack(spacing: 6) {
                Button { editing = false; toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 13, weight: .bold)).contentTransition(.symbolEffect(.replace))
                        Text(playing ? "Pause" : "Play").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.black).frame(width: 104, height: 34).background(Capsule().fill(Color.accent)).contentShape(Capsule())
                }
                .buttonStyle(PressableStyle()).disabled(script.isEmpty).opacity(script.isEmpty ? 0.4 : 1)
                DockButton(symbol: "backward.end.fill", help: "Back to the start") { banked = 0; runStart = playing ? .now : nil }
                DockButton(symbol: "pencil", help: "Edit the script", active: editing) { pause(); editing = true }
                Spacer(minLength: 12)
                Image(systemName: "tortoise.fill").font(.system(size: 12)).foregroundStyle(Color.secondaryText)
                FatSlider(value: Binding(get: { (speed - 10) / 70 }, set: { new in rebank(); speed = 10 + new * 70 }))
                    .frame(width: 120, height: 16)
                    .accessibilityElement().accessibilityLabel("Speed").accessibilityValue("\(Int(speed))")
                    .accessibilityAdjustableAction { rebank(); speed = min(max(speed + ($0 == .increment ? 7 : -7), 10), 80) }
                Image(systemName: "hare.fill").font(.system(size: 12)).foregroundStyle(Color.secondaryText)
            }
        }
        .onDisappear { pause() }
    }

    private func offset(at date: Date) -> Double {
        banked + (runStart.map { date.timeIntervalSince($0) * speed } ?? 0)
    }

    /// Folds the running stretch into `banked`, so a speed change doesn't jump the text.
    private func rebank() {
        guard let start = runStart else { return }
        banked += Date.now.timeIntervalSince(start) * speed
        runStart = .now
    }

    private func pause() { rebank(); runStart = nil; playing = false }

    private func toggle() {
        if playing { pause() } else { runStart = .now; playing = true }
    }
}
