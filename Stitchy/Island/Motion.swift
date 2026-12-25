// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// How pages move. A page leaves towards the side you came from, softening as it goes, and the next
/// one sharpens in from the other side while the island changes shape around them.
struct PageMove: ViewModifier {
    enum Edge { case entering, leaving, settled }
    let edge: Edge
    // Read live: a leaving page keeps the transition it was built with, and would remember an old direction.
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings

    func body(content: Content) -> some View {
        let away = edge != .settled
        let still = !away || settings.reduceMotion
        content
            .blur(radius: still ? 0 : 9)
            .scaleEffect(still ? 1 : 0.965, anchor: .top)
            .offset(x: still ? 0 : model.pageDirection * (edge == .entering ? 44 : -44))
            .opacity(away ? 0 : 1)
    }

    static let transition = AnyTransition.asymmetric(
        insertion: .modifier(active: PageMove(edge: .entering), identity: PageMove(edge: .settled)),
        removal: .modifier(active: PageMove(edge: .leaving), identity: PageMove(edge: .settled))
            .animation(.easeOut(duration: 0.14)))
}

extension EnvironmentValues {
    /// True while the island is open, so parts of a page you switch to arrive one after another.
    /// Opening the island never staggers: that left it empty for a moment.
    @Entry var cascades = false
}

/// One part of a page arriving just after the part before it.
private struct Cascade: ViewModifier {
    let index: Int
    @Environment(\.cascades) private var cascades
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    func body(content: Content) -> some View {
        let shown = arrived || !cascades || reduceMotion || SnapshotRenderer.isRendering
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .scaleEffect(shown ? 1 : 0.96)
            .onAppear {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82).delay(0.03 + Double(min(index, 8)) * 0.03)) { arrived = true }
            }
    }
}

/// Cards ease down in size and light as they scroll off an edge, instead of being cut.
private struct ScrollEdge: ViewModifier {
    let axis: Axis
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion || SnapshotRenderer.isRendering {
            content
        } else {
            content.scrollTransition(.interactive, axis: axis) { view, phase in
                view.scaleEffect(phase.isIdentity ? 1 : 0.9).opacity(phase.isIdentity ? 1 : 0.35)
            }
        }
    }
}

extension View {
    func cascade(_ index: Int) -> some View { modifier(Cascade(index: index)) }
    func scrollEdge(_ axis: Axis) -> some View { modifier(ScrollEdge(axis: axis)) }
}

/// The numbers behind a two-finger swipe between pages.
enum PageSwipe {
    static let threshold: CGFloat = 60

    /// The page follows the fingers, and pulls back progressively when there is no page that way.
    static func offset(_ total: CGFloat, canMove: Bool) -> CGFloat {
        let limit: CGFloat = canMove ? 130 : 36
        return total * limit / (limit + abs(total))
    }

    /// 1 for the next page, -1 for the previous one, 0 to spring back. A flick counts for where it was heading.
    static func step(_ total: CGFloat, lastDelta: CGFloat) -> Int {
        let heading = total + lastDelta * 6
        guard abs(heading) > threshold, heading * total > 0 else { return 0 }
        return heading < 0 ? 1 : -1
    }
}
