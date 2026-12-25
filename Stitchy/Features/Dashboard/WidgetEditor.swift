// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The widget being dragged in the editor, and the place on the board it would take.
@MainActor @Observable
final class WidgetDrag {
    static let space = "homeEditor"
    var widget: HomeWidget?
    var size = WidgetSize.small
    /// Its place among the other widgets; nil while it is off the board.
    var slot: Int?
    /// The widget under it, which it replaces when the board is full.
    var over: Int?
    /// It came from the board, so letting go off the board removes it.
    var onBoard = false
    /// Pointer position. Only the ghost reads it, so the board isn't redrawn on every move.
    var location = CGPoint.zero
}

/// The dragged widget under the pointer.
struct WidgetDragGhost: View {
    let drag: WidgetDrag
    let scale: CGFloat

    var body: some View {
        if let widget = drag.widget {
            WidgetPreview(widget: widget, size: drag.size, scale: scale)
                .scaleEffect(drag.slot == nil ? 0.85 : 1)
                .overlay(alignment: .top) {
                    if drag.onBoard, drag.slot == nil {
                        Label("Remove", systemImage: "minus.circle.fill").font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(Color(white: 0.26)))
                            .fixedSize().offset(y: -16).transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                .position(drag.location)
                .allowsHitTesting(false)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        }
    }
}

/// The real widget drawn at board size and shrunk, so the preview is exactly what lands on Home.
struct WidgetPreview: View {
    let widget: HomeWidget
    let size: WidgetSize
    let scale: CGFloat
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings

    static func natural(_ size: WidgetSize, unit: CGFloat) -> CGSize {
        CGSize(width: WidgetBoard.span(CGFloat(size.sub.w), unit: unit),
               height: WidgetBoard.span(CGFloat(size.sub.h), unit: WidgetBoard.unitHeight))
    }

    var body: some View {
        let full = Self.natural(size, unit: model.geometry.homeUnitWidth)
        let bare = WidgetBoard.isBare(widget.id, size)
        WidgetFace(widget: widget, size: size)
        .frame(width: full.width, height: full.height)
        .background {
            if !bare { RoundedRectangle(cornerRadius: settings.widgetCorner, style: .continuous).fill(Color(white: 0.12)) }
        }
        .scaleEffect(scale)
        .frame(width: full.width * scale, height: full.height * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The board's free cells, drawn as soft outlines behind the widgets.
struct EmptyCells: View {
    let sizes: [WidgetSize]
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let w = model.geometry.homeColumnWidth, h = WidgetBoard.rowHeight, g = WidgetBoard.gap
        let shape = RoundedRectangle(cornerRadius: settings.widgetCorner, style: .continuous)
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(HomeWidget.emptyCells(sizes, columns: WidgetBoard.columns, rows: WidgetBoard.rows).map { $0.row * WidgetBoard.columns + $0.column }, id: \.self) { i in
                shape.fill(.white.opacity(0.025))
                    .overlay(shape.strokeBorder(.white.opacity(0.13), style: StrokeStyle(lineWidth: 1.2, dash: [5, 5])))
                    .overlay(Image(systemName: "plus").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.25)))
                    .frame(width: w, height: h)
                    .offset(x: CGFloat(i % WidgetBoard.columns) * (w + g), y: CGFloat(i / WidgetBoard.columns) * (h + g))
                    .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Every widget as a card with a live preview. Click one to add it or take it off; drag it to choose its place.
struct WidgetGallery<Drag: Gesture>: View {
    let widgets: [HomeWidget]
    let placed: [(widget: HomeWidget, size: WidgetSize)]
    let toggle: (HomeWidget, WidgetSize) -> Void
    let drag: (HomeWidget, WidgetSize) -> Drag
    @Environment(IslandModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(Launcher.self) private var launcher
    @State private var category = WidgetCategory.all
    @State private var query = ""
    private static var columns: Int { 4 }
    private static var spacing: CGFloat { 10 }

    var body: some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        let found = widgets.filter { w in
            words.isEmpty ? category.contains(w.id) : (w.title + " " + w.summary).localizedCaseInsensitiveContains(words)
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Segmented(options: WidgetCategory.allCases.filter { c in widgets.contains { c.contains($0.id) } }.map { ($0, $0.rawValue) },
                          selection: Binding(get: { category }, set: { category = $0; query = "" }))
                    .opacity(words.isEmpty ? 1 : 0.4)
                Spacer()
                if !widgets.contains(where: { w in w.sizes.contains { WidgetBoard.fits(placed.map(\.size) + [$0]) } }) {
                    Text("Home is full. Drag a widget onto one to swap.").font(DS.caption).foregroundStyle(Color.secondaryText)
                        .padding(.trailing, 6).transition(.opacity)
                }
                search
            }
            .frame(height: 28)
            IslandScroll(axis: .vertical) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: Self.columns), spacing: Self.spacing) {
                    ForEach(found) { card($0) }
                    if settings.launcherEnabled, words.isEmpty, category == .all || category == .tools { addApp }
                }
                .padding(.bottom, 40)   // the last row scrolls clear of the fade
                .overlay(alignment: .top) {
                    if found.isEmpty {
                        Text("No widget called “\(words)”").font(DS.body).foregroundStyle(Color.secondaryText).fixedSize().padding(.top, 60)
                    }
                }
                .frame(minHeight: found.isEmpty ? 100 : nil, alignment: .top)
            }
            .frame(minHeight: 0, alignment: .top).clipped()
            // Cards fade out where they run off the bottom.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: found.map(\.id))
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondaryText)
            TextField("Search", text: $query).textFieldStyle(.plain).font(.system(size: 12))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondaryText) }
                    .buttonStyle(.plainHit).help("Clear").accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 11).frame(width: 180, height: 28)
        .background(Capsule().fill(.white.opacity(0.08)))
    }

    private func card(_ widget: HomeWidget) -> some View {
        let current = placed.first { $0.widget.id == widget.id }?.size
        let fits = widget.sizes.first { WidgetBoard.fits(placed.map(\.size) + [$0]) }
        let size = current ?? fits ?? widget.sizes[0]
        return GalleryCard(widget: widget, size: size, added: current != nil, full: current == nil && fits == nil) { toggle(widget, size) }
            // The drag wins over the click once the pointer moves.
            .highPriorityGesture(drag(widget, size))
    }

    /// Puts any app on Home as its own icon.
    private var addApp: some View {
        Button { AppIconWidget.chooseApps(launcher: launcher, settings: settings, model: model) } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 20, weight: .medium))
                Text("Add an App").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity).frame(height: GalleryCard.height)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Choose apps to put on Home")
    }
}

/// One widget in the gallery: its icon and name over a live preview, with a plus or a check.
private struct GalleryCard: View {
    static let height: CGFloat = 138
    let widget: HomeWidget
    let size: WidgetSize
    let added: Bool
    let full: Bool
    let action: () -> Void
    @Environment(IslandModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: action) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    WidgetIcon(widget: widget, size: 26)
                    Text(widget.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: added ? "checkmark" : full ? "arrow.left.arrow.right" : "plus")
                        .font(.system(size: 9, weight: .heavy))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(added ? .black : .white.opacity(hovering ? 1 : 0.7))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(added ? Color.accent : .white.opacity(hovering ? 0.22 : 0.1)))
                }
                GeometryReader { box in
                    let natural = WidgetPreview.natural(size, unit: model.geometry.homeUnitWidth)
                    WidgetPreview(widget: widget, size: size,
                                  scale: min(box.size.width / natural.width, box.size.height / natural.height, 0.62))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .scaleEffect(hovering ? 1.04 : 1)
            }
            .padding(10)
            .frame(maxWidth: .infinity).frame(height: Self.height)
            .background(shape.fill(.white.opacity(hovering ? 0.1 : 0.055)))
            .overlay { if added { shape.strokeBorder(Color.accent.opacity(0.7), lineWidth: 1.5) } }
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(.spring(duration: 0.28, bounce: 0.3), value: hovering)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: added)
        .help(full ? "Home is full: drag \(widget.title) onto a widget to replace it" : added ? "Remove \(widget.title)" : "\(widget.summary) Click to add, or drag it to its place.")
        .accessibilityLabel("\(added ? "Remove" : "Add") \(widget.title). \(widget.summary)")
    }
}

/// The gallery's filters.
enum WidgetCategory: String, CaseIterable {
    case all = "All", music = "Music", time = "Time", weather = "Weather", info = "Mac", tools = "Tools"

    func contains(_ id: String) -> Bool {
        switch self {
        case .all: true
        case .music: ["music", "musicVinyl", "musicPoster", "waveform", "lyrics"].contains(id)
        case .time: ["upNext", "day", "nextEvent", "progress", "month", "dots", "time", "clock", "worldClock", "flipClock", "countdown"].contains(id)
        case .weather: ["weather", "weatherSky", "temperature", "forecast", "weatherWords", "sun", "rain"].contains(id)
        case .info: ["battery", "system", "network", "devices", "drives", "controls", "focus", "ai", "live", "stocks", "messages", "meeting", "sliders", "appVolume"].contains(id)
        case .tools: ![Self.music, .time, .weather, .info].contains { $0.contains(id) }
        }
    }
}
