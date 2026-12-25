// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The island's Extensions tab: enabled user extensions, one at a time.
struct ExtensionsTabView: View {
    @Environment(ExtensionStore.self) private var store
    @Environment(ExtensionDataService.self) private var data
    @AppStorage("extensions.selected") private var selectedID = ""

    private var enabled: [StitchyExtension] { store.extensions.filter(\.enabled) }
    private var current: StitchyExtension? { enabled.first { $0.id.uuidString == selectedID } ?? enabled.first }

    var body: some View {
        if let ext = current {
            VStack(alignment: .leading, spacing: 8) {
                header(ext)
                IslandScroll(axis: .vertical) {
                    page(ext)
                }
                .id(ext.id)
                .transition(.blurReplace)
            }
        } else {
            EmptyState(symbol: "puzzlepiece.extension.fill", tint: .accent, title: "No extensions",
                       message: "Create one in Settings › Extensions.")
        }
    }

    /// Until the first data arrives the layout shows as grey blocks, not as rows of dashes.
    @ViewBuilder private func page(_ ext: StitchyExtension) -> some View {
        let entry = data.entry(ext.id)
        if ext.sourceSet != nil, entry.doc == nil, let error = entry.error {
            EmptyState(symbol: "wifi.exclamationmark", title: "Couldn't load \(ext.name)", message: error, actionTitle: "Try Again") {
                if let source = ext.sourceSet { Task { await data.refresh(ext.id, source) } }
            }
            .padding(.top, 12)
        } else {
            let waiting = ext.sourceSet != nil && entry.doc == nil
            ExtensionView(ext: ext, doc: entry.doc)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .redacted(reason: waiting ? .placeholder : [])
                .opacity(waiting ? 0.5 : 1)
                .animation(.easeOut(duration: 0.3), value: waiting)
        }
    }

    private func header(_ ext: StitchyExtension) -> some View {
        let entry = data.entry(ext.id)
        return HStack(spacing: 6) {
            if enabled.count > 1 {
                ForEach(enabled) { e in
                    Button { withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { selectedID = e.id.uuidString } } label: {
                        HStack(spacing: 4) {
                            ExtIcon(ext: e, size: 10)
                            if e.id == ext.id { Text(e.name).font(.system(size: 11, weight: .semibold)).lineLimit(1) }
                        }
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Capsule().fill(.white.opacity(e.id == ext.id ? 0.18 : 0.07)))
                    }
                    .buttonStyle(.plainHit)
                }
            } else {
                HStack(spacing: 5) { ExtIcon(ext: ext, size: 10); Text(ext.name) }.font(DS.label).foregroundStyle(Color.secondaryText)
            }
            Spacer(minLength: 4)
            if let error = entry.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.system(size: 10)).help(error)
            }
            if let updated = entry.updated {
                Text(updated, style: .relative).font(DS.caption).foregroundStyle(Color.secondaryText).lineLimit(1)
            }
            if let source = ext.sourceSet {
                Button { Task { await data.refresh(ext.id, source) } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(entry.loading ? 180 : 0)).animation(.easeInOut, value: entry.loading)
                }
                .buttonStyle(.plainHit).disabled(entry.loading).help("Refresh")
            }
        }
    }
}
