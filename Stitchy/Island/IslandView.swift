// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Fills the transparent panel and pins the island to its top centre.
struct IslandRootView: View {
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings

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
/// controls like the Notes editor to re-render every frame; so did an offset.)
struct IslandContentPhase: ViewModifier, @preconcurrency Animatable {
    var progress: Double
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // Opacity only. No blur (dropped frames) and no scale: a scale moves AppKit-backed views
        // (the Notes editor) away from where SwiftUI draws the page around them.
        content.opacity(progress)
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
                    // Opening: gone at once, so it doesn't ride the growing edge outward.
                    removal: model.isExpanded ? .opacity.animation(.linear(duration: 0.06))
                        : .scale(scale: 0.3, anchor: side > 0 ? .leading : .trailing)
                            .combined(with: .offset(x: -side * 14)).combined(with: .opacity)))
                .id(bubbles[index].id)
        }
    }
}

extension IslandView {
    /// A glance wing just outside the island, beyond any bubble on that side (bubble 0 is right, 1 left).
    @ViewBuilder func wing(side: CGFloat, geometry: IslandGeometry, mode: IslandGeometry.Mode) -> some View {
        if settings.islandWings, [.compact, .hover, .live, .liveLyrics].contains(mode), !model.isScreenLocked {
            let hasBubble = services.bubbleActivities.indices.contains(side > 0 ? 0 : 1)
            let push = IslandWing.gap + (hasBubble ? IslandBubble.size(for: geometry).width + IslandBubble.gap : 0)
            IslandWing(side: side, geometry: geometry, push: push)
                // Gone at once when the island opens, or it rides the growing edge outward while it fades.
                .transition(.asymmetric(insertion: .scale(scale: 0.6, anchor: side > 0 ? .leading : .trailing).combined(with: .opacity)
                                            .animation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.4)),
                                        removal: .opacity.animation(.linear(duration: 0.06))))
                .allowsHitTesting(false)
        }
    }
}

/// Horizontal and vertical stretch of the island for the squeeze on open and close.
struct Squeeze {
    var x: CGFloat = 1
    var y: CGFloat = 1

    /// Opening (like Droppy) has no distortion: the island just grows. Closing shrinks the island to its
    /// pill, which keeps going down to a small pill and springs back out: a squeeze into the notch.
    static func plan(opening: Bool, enabled: Bool) -> (x: CGFloat, y: CGFloat, hold: Double, dip: Double, back: Double) {
        guard enabled, !opening else { return (1, 1, 0.01, 0.01, 0.01) }
        return (0.62, 0.86, 0.16, 0.12, 0.34)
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
    /// The open page has been built. The glass waits for it, so opening never shows an empty grey pane.
    @State private var contentReady = false
    /// The closing squeeze: the island's width and height factors (1 at rest).
    @State private var squeeze = Squeeze()

    var body: some View {
        island(squeeze: squeeze)
            .onChange(of: model.isExpanded) { _, open in
                // Closing: once the island is nearly back to its pill, it squeezes into a small one
                // and springs back out. Opening has no squeeze (it just grows, like Droppy's).
                let plan = Squeeze.plan(opening: open, enabled: !settings.reduceMotion && settings.animationStyle != .minimal)
                guard plan.x < 1 else { squeeze = Squeeze(); return }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(plan.hold))
                    guard !model.isExpanded else { return }
                    withAnimation(.smooth(duration: plan.dip)) { squeeze = Squeeze(x: plan.x, y: plan.y) } completion: {
                        withAnimation(.bouncy(duration: plan.back, extraBounce: 0.12)) { squeeze = Squeeze() }
                    }
                }
            }
    }

    @ViewBuilder private func island(squeeze: Squeeze) -> some View {
        let activities = services.compactActivities
        let mode = services.islandMode
        let geometry = model.geometry
        // The shape itself narrows and stretches (closing squeeze, trackpad pull); its page and
        // glass stay laid out at full size and are only cropped, so nothing inside moves apart.
        let base = services.islandSize(mode)
        let pull = model.pull
        let size = CGSize(width: base.width * squeeze.x + max(0, pull) * 14,
                          height: base.height * squeeze.y + pull * (pull > 0 ? 22 : 36))
        let shape = NotchShape(shoulder: geometry.shoulder(mode), bottomRadius: geometry.bottomRadius(mode), topRadius: geometry.topRadius(mode))
        let inset = max(geometry.shoulder(mode), geometry.style == .island && mode == .expanded ? 6 : 0)
        let glass: Bool = mode == .expanded && settings.dynamicGlass && contentReady
        let outlineOpacity: Double = mode == .expanded ? 0.16 : 0.11
        let outlineTopCut: CGFloat = geometry.style == .notch ? 2 : 0

        let expanded = mode == .expanded
        // Built while the pointer is on the island, invisible until it opens: building this tree
        // took ~35 ms, and doing it on the first frame of the open spring made it stutter.
        let showsExpandedLayer = expanded || (model.isHovering && !model.isScreenLocked)
        let open = services.islandSize(.expanded)

        ZStack(alignment: .top) {
            switch mode {
            case .expanded:
                EmptyView()
            case .alert:
                if let alert = model.alert {
                    AlertIslandView(event: alert, cameraHeight: geometry.style == .island ? 0 : geometry.notchHeight)
                        .padding(.horizontal, inset)
                        .id(alert.id)
                        .transition(settings.contentTransition)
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
                    hud.pillView
                        .accessibilityLabel(hud.title)
                        .padding(.horizontal, inset)
                        .transition(settings.contentTransition)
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
                // A new top activity morphs in place of the old one.
                .id(activities.first?.id)
                .transition(settings.contentTransition)
            case .compact, .hover:
                Color.clear
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .overlay(alignment: .top) {
            if showsExpandedLayer {
                ExpandedIslandView()
                    .onAppear { contentReady = true }
                    .onDisappear { contentReady = false }
                    .padding(.horizontal, max(geometry.shoulder(.expanded), geometry.style == .island ? 6 : 0))
                    // Laid out once at the open size and cropped by the shape: a new height on
                    // every frame of the spring relaid out AppKit pages (Notes) and halved the frame rate.
                    .frame(width: open.width, height: open.height, alignment: .top)
                    // Opening: content arrives with the shape (no grey empty island to wait through).
                    // Closing: the content fades first so the shape shrinks around nothing.
                    .modifier(IslandContentPhase(progress: expanded ? 1 : 0))
                    // Like Droppy: the page lands as the shape reaches its size; on close it's gone first.
                    .animation(expanded ? .easeOut(duration: 0.16).delay(0.07) : .easeIn(duration: 0.08), value: expanded)
                    .allowsHitTesting(expanded)
                    .accessibilityHidden(!expanded)
                    .transition(.asymmetric(
                        insertion: .modifier(active: IslandContentPhase(progress: 0), identity: IslandContentPhase(progress: 1))
                            .animation(.easeOut(duration: 0.16).delay(0.07)),
                        removal: .modifier(active: IslandContentPhase(progress: 0), identity: IslandContentPhase(progress: 1))
                            .animation(.easeIn(duration: 0.08))))
            }
        }
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                // Solid black while the shape grows, so opening never shows an empty grey pane;
                // the glass shows through only once the content is landing.
                Color.black.opacity(glass ? 0 : 1)
                    .animation(glass ? .easeOut(duration: 0.15).delay(0.3) : nil, value: glass)
                // The frosted glass is mounted with the expanded layer and kept at the open
                // size: the shape only crops it. Resizing a behind-window blur on every frame
                // of the spring dropped frames, and creating it on the first frame hitched.
                if showsExpandedLayer, settings.dynamicGlass {
                    IslandSurface(glass: true, fullGlass: settings.islandBackground == .clear, cornerRadius: geometry.bottomRadius(.expanded))
                        .frame(width: open.width, height: open.height)
                        .opacity(glass ? 1 : 0)
                        // The blur is an AppKit view the moving shape doesn't crop: show it only once the
                        // shape has finished opening and drop it at once on close, or it shows as a grey box.
                        .animation(glass ? .easeOut(duration: 0.15).delay(0.3) : nil, value: glass)
                }
                if showsExpandedLayer, settings.islandBackground == .image, let picture = NSImage(contentsOfFile: settings.islandImagePath) {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: open.width, height: open.height).clipped()
                        // Black at the top so the island still meets the notch; darker overall so text stays readable.
                        .overlay(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.55), location: 0.2),
                                                        .init(color: .black.opacity(0.35), location: 1)], startPoint: .top, endPoint: .bottom))
                        .opacity(expanded ? 1 : 0)
                        .animation(.easeInOut(duration: 0.25), value: expanded)
                }
                if showsExpandedLayer, settings.islandTint != .none {
                    LinearGradient(colors: [.clear, settings.islandTint.color.opacity(0.32)], startPoint: .init(x: 0.5, y: 0.25), endPoint: .bottom)
                        .frame(width: open.width, height: open.height)
                        .opacity(expanded ? 1 : 0)
                        .animation(.easeInOut(duration: 0.25), value: expanded)
                }
            }
        }
        .clipShape(shape)
        // Shadow from the bare shape, not the whole content tree: a shadow on the content
        // re-renders every page offscreen on each frame of the open/close spring.
        // Always present and faded, not inserted: an inserted or removed view keeps its final
        // size, so it showed as a full-size dark box while the island grew or shrank.
        .background {
            // Liquid Glass bends what's behind it: a solid fill here would leave it nothing but black to show.
            shape.fill(.black.opacity(settings.islandBackground == .clear && mode == .expanded ? 0 : 1))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                .opacity(mode == .expanded ? 1 : 0)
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
        .overlay(alignment: .topTrailing) { wing(side: 1, geometry: geometry, mode: mode) }
        .overlay(alignment: .topLeading) { wing(side: -1, geometry: geometry, mode: mode) }
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: services.bubbleActivities.map(\.id))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stitchy")
    }
}
