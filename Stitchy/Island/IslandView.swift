// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Fills the transparent panel and pins the island to its top centre.
struct IslandRootView: View {
    var body: some View {
        VStack(spacing: 0) {
            IslandView()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

extension Task where Success == Never, Failure == Never {
    /// Waits out the open spring so synchronous system reads (Wi-Fi, audio,
    /// EventKit) don't drop frames while the island is growing.
    static func afterIslandOpens() async { try? await sleep(for: .milliseconds(800)) }
}

/// How far the open island's content has appeared: a short drop and
/// opacity, driven by one value. (No scale or blur: both forced AppKit-backed
/// controls like the Notes editor to re-render every frame.)
struct IslandContentPhase: ViewModifier, @preconcurrency Animatable {
    var progress: Double
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(progress)
    }
}

extension IslandView {
    /// Bubble `index` (0 = right, 1 = left), pushed just outside the island.
    @ViewBuilder func bubble(at index: Int, side: CGFloat, geometry: IslandGeometry) -> some View {
        let bubbles = services.bubbleActivities
        if bubbles.indices.contains(index) {
            IslandBubble(activity: bubbles[index], geometry: geometry, side: side)
                .offset(x: side * (IslandBubble.size(for: geometry).width + IslandBubble.gap))
                .transition(.asymmetric(
                    // Buds out of the island's side, then the neck snaps (see IslandBubble).
                    insertion: .scale(scale: 0.2, anchor: side > 0 ? .leading : .trailing)
                        .combined(with: .offset(x: -side * 18)).combined(with: .opacity),
                    removal: .scale(scale: 0.3, anchor: side > 0 ? .leading : .trailing)
                        .combined(with: .offset(x: -side * 14)).combined(with: .opacity)))
                .id(bubbles[index].id)
        }
    }
}

/// The single black notch that morphs between compact, live activity,
/// alert, HUD and expanded.
///
/// One view owns one `NotchShape` whose size and radii animate; content is
/// swapped inside it and clipped by it. Its top edge never moves, so every
/// state reads as the same surface growing down from the display edge.
struct IslandView: View {
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(AppServices.self) private var services

    var body: some View {
        let activities = services.compactActivities
        let mode = services.islandMode
        let geometry = model.geometry
        let size = services.islandSize(mode)
        let shape = NotchShape(shoulder: geometry.shoulder(mode), bottomRadius: geometry.bottomRadius(mode), topRadius: geometry.topRadius(mode))
        let inset = max(geometry.shoulder(mode), geometry.style == .island && mode == .expanded ? 6 : 0)
        let glass: Bool = mode == .expanded && settings.dynamicGlass
        let outlineOpacity: Double = mode == .expanded ? 0.16 : 0.11
        let outlineTopCut: CGFloat = geometry.style == .notch ? 2 : 0

        let expanded = mode == .expanded
        // Built while the pointer is on the island, invisible until it opens: building this tree
        // took ~35 ms, and doing it on the first frame of the open spring made it stutter.
        let showsExpandedLayer = expanded || (model.isHovering && !model.isScreenLocked)

        ZStack(alignment: .top) {
            if showsExpandedLayer {
                ExpandedIslandView()
                    .padding(.horizontal, max(geometry.shoulder(.expanded), geometry.style == .island ? 6 : 0))
                    // Opening: the shape leads and the content fades in after it.
                    // Closing: the content fades first so the shape shrinks around nothing.
                    .modifier(IslandContentPhase(progress: expanded ? 1 : 0))
                    .animation(expanded ? .spring(response: 0.42, dampingFraction: 0.84).delay(0.07) : .easeIn(duration: 0.13), value: expanded)
                    .allowsHitTesting(expanded)
                    .accessibilityHidden(!expanded)
                    .transition(.asymmetric(
                        insertion: .modifier(active: IslandContentPhase(progress: 0), identity: IslandContentPhase(progress: 1))
                            .animation(.spring(response: 0.42, dampingFraction: 0.84).delay(0.07)),
                        removal: .modifier(active: IslandContentPhase(progress: 0), identity: IslandContentPhase(progress: 1))
                            .animation(.easeIn(duration: 0.13))))
            }
            switch mode {
            case .expanded:
                EmptyView()
            case .alert:
                if let alert = model.alert {
                    AlertIslandView(event: alert)
                        .padding(.horizontal, inset)
                        .id(alert.id)
                        .transition(.blurReplace.animation(.easeOut(duration: 0.22)))
                }
            case .auth:
                if let card = model.authCard {
                    AuthCardView(card: card, geometry: geometry)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.7)).animation(.spring(response: 0.42, dampingFraction: 0.7).delay(0.05)),
                            removal: .opacity.combined(with: .scale(scale: 0.85)).animation(.easeIn(duration: 0.14))))
                }
            case .hud:
                if let hud = model.hud {
                    HUDIslandView(event: hud, notchWidth: geometry.notchWidth)
                        .padding(.horizontal, inset)
                        .transition(.blurReplace.animation(.easeOut(duration: 0.18)))
                }
            case .live, .liveLyrics:
                VStack(spacing: 0) {
                    CompactIslandView(activities: activities, notchWidth: geometry.notchWidth)
                        .frame(height: geometry.notchHeight)
                    if mode == .liveLyrics {
                        CompactLyricLine()
                            .frame(height: IslandGeometry.lyricStrip, alignment: .top)
                    }
                }
                .padding(.horizontal, inset)
                .transition(.blurReplace.animation(.easeOut(duration: 0.2)))
            case .compact, .hover:
                Color.clear
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background { IslandSurface(glass: glass) }
        .clipShape(shape)
        // Shadow from the bare shape, not the whole content tree: a shadow on the content
        // re-renders every page offscreen on each frame of the open/close spring.
        .background {
            if mode == .expanded {
                shape.fill(.black).shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                    .transition(.opacity)
            }
        }
        // Fine grey hairline around the island, a little brighter when open. In notch style the
        // top edge meets the screen edge, so it gets no line.
        .overlay {
            shape.stroke(Color.white.opacity(outlineOpacity), lineWidth: 1)
                .mask(alignment: .bottom) { Rectangle().padding(.top, outlineTopCut) }
                .allowsHitTesting(false)
        }
        .contentShape(shape)
        .onTapGesture {
            if !model.isExpanded { model.handleCompactClick() }
        }
        .overlay(alignment: .topTrailing) { bubble(at: 0, side: 1, geometry: geometry) }
        .overlay(alignment: .topLeading) { bubble(at: 1, side: -1, geometry: geometry) }
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: services.bubbleActivities.map(\.id))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stitchy")
    }
}
