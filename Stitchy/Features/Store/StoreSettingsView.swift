// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Settings → Store: browse the community catalog, see details and permissions, install and update.
struct StoreSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: Tab = .discover
    @State private var query = ""
    @State private var category = ""
    @State private var selected: Selection?
    @State private var submitting = false

    enum Tab: Hashable { case discover, installed, updates }
    struct Selection: Identifiable { let id: String }

    private var store: StoreService { services.store }

    var body: some View {
        SettingsPage(.store) {
            Section {
                Picker("Show", selection: $tab) {
                    Text("Discover").tag(Tab.discover)
                    Text("Installed").tag(Tab.installed)
                    Text(store.updates.isEmpty ? "Updates" : "Updates (\(store.updates.count))").tag(Tab.updates)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if tab == .discover {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search", text: $query, prompt: Text("Name or description"))
                            .textFieldStyle(.plain)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                        }
                    }
                    if let cats = store.catalog?.categories, !cats.isEmpty {
                        Picker("Category", selection: $category) {
                            Text("All Categories").tag("")
                            Divider()
                            ForEach(cats.filter { c in store.browsable.contains { $0.categories?.contains(c.id) == true } }) { c in
                                Text(c.name).tag(c.id)
                            }
                        }
                    }
                }
            }

            switch tab {
            case .discover: discover
            case .installed: installed
            case .updates: updates
            }

            Section {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Share Your Extension")
                        Text("Submit one of your extensions for review. It's added to the Store once a maintainer approves it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Submit an Extension…") { submitting = true }
                }
            }

            statusSection
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: tab)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: store.catalog)
        .task { store.refresh(maxAge: 60 * 60) }
        .sheet(item: $selected) { StoreDetailView(storeID: $0.id) }
        .sheet(isPresented: $submitting) { StoreSubmitView() }
    }

    // MARK: Tabs

    private var filtered: [StoreCatalog.Listing] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return store.browsable
            .filter { category.isEmpty || $0.categories?.contains(category) == true }
            .filter { l in q.isEmpty || [l.title, l.summary ?? "", l.description ?? ""].contains { $0.localizedCaseInsensitiveContains(q) } }
            .sorted { ($0.updated ?? "", $1.title) > ($1.updated ?? "", $0.title) }
    }

    @ViewBuilder private var discover: some View {
        if store.catalog == nil {
            Section { placeholder }
        } else {
            let items = filtered
            let featured = items.filter { $0.featured == true }
            if !featured.isEmpty, query.isEmpty, category.isEmpty {
                Section("Featured") { ForEach(featured) { row($0) } }
            }
            Section {
                if items.isEmpty {
                    Text(query.isEmpty ? "No extensions in this category yet." : "No extensions match “\(query)”.")
                        .foregroundStyle(.secondary)
                }
                ForEach(items) { row($0) }
            } header: {
                Text(category.isEmpty ? "Extensions" : store.catalog?.categories?.first { $0.id == category }?.name ?? "Extensions")
            }
        }
    }

    @ViewBuilder private var installed: some View {
        Section {
            if store.installed.isEmpty {
                Text("Extensions you install from the Store appear here.").foregroundStyle(.secondary)
            }
            ForEach(store.installed, id: \.extensionID) { r in
                if let l = store.listing(r.storeID), l.isInstallable {
                    row(l, detail: "Version \(r.version)" + (l.isListed ? "" : " · \(l.statusReason ?? l.status.capitalized)"))
                } else {
                    let name = services.extensions.extensionNamed(r.extensionID)?.name ?? r.storeID
                    let reason = store.listing(r.storeID)?.statusReason
                    HStack(spacing: 10) {
                        StoreIconTile(symbol: services.extensions.extensionNamed(r.extensionID)?.icon ?? "puzzlepiece.extension.fill", size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name)
                            Text(reason.map { "Removed from the Store: \($0)" } ?? "No longer in the Store. Your copy keeps working.")
                                .font(.caption).foregroundStyle(.orange).lineLimit(2)
                        }
                    }
                }
            }
        } footer: {
            Text("Manage, turn on and edit installed extensions in Extensions.")
        }
    }

    @ViewBuilder private var updates: some View {
        Section {
            if store.updates.isEmpty {
                Label("Everything is up to date.", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            ForEach(store.updates) { l in
                row(l, detail: "\(store.record(for: l.id)?.version ?? "?") → \(l.version ?? "?")")
            }
        }
    }

    // MARK: Rows

    private func row(_ l: StoreCatalog.Listing, detail: String? = nil) -> some View {
        HStack(spacing: 10) {
            Button { selected = Selection(id: l.id) } label: {
                HStack(spacing: 10) {
                    StoreIconTile(symbol: l.symbol, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(l.title)
                            if l.official == true {
                                Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(.blue)
                                    .accessibilityLabel("Official")
                            }
                        }
                        Text(detail ?? l.summary ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows details and permissions")
            trailing(l)
        }
    }

    @ViewBuilder private func trailing(_ l: StoreCatalog.Listing) -> some View {
        if store.busy.contains(l.id) {
            ProgressView().controlSize(.small)
        } else if store.hasUpdate(l) {
            Button("Update…") { selected = Selection(id: l.id) }
        } else if store.isInstalled(l.id) {
            Text("Installed").font(.callout).foregroundStyle(.secondary)
        } else if !store.compatibility(l).isCompatible {
            Text("Needs Update").font(.callout).foregroundStyle(.secondary)
        } else {
            Button("Install…") { selected = Selection(id: l.id) }
        }
    }

    @ViewBuilder private var placeholder: some View {
        switch store.phase {
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text("The Store isn't available").font(.headline)
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { store.refresh() }.padding(.top, 2)
            }
            .padding(.vertical, 4)
        default:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading the Store…").foregroundStyle(.secondary)
            }
        }
    }

    private var statusSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if case .failed(let message) = store.phase, store.catalog != nil {
                        Text("Couldn't refresh. Showing the saved catalog.").font(.callout)
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    } else if let date = store.lastUpdated {
                        Text("Updated \(date, format: .relative(presentation: .named))").font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("Not loaded yet").font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if store.phase == .loading {
                    ProgressView().controlSize(.small)
                } else {
                    Button { store.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                }
            }
        } footer: {
            Text("Store extensions are data, not code: they can't run programs, read files or change settings. They arrive turned off, so you can look before turning them on.")
        }
    }
}

/// Details, permissions and install/update for one listing.
struct StoreDetailView: View {
    let storeID: String
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmUpdate = false
    @State private var error: String?
    @State private var justInstalled = false

    private var store: StoreService { services.store }

    var body: some View {
        Group {
            if let l = store.listing(storeID), l.isInstallable {
                content(l)
            } else {
                ContentUnavailableView("Not Available", systemImage: "bag", description: Text("This extension is no longer in the Store."))
            }
        }
        // Fits inside the Settings window's minimum size (720×480) with room for the title bar.
        .frame(minWidth: 480, idealWidth: 540, maxWidth: 640, minHeight: 360, idealHeight: 440, maxHeight: 900)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .alert("Couldn't Install", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func content(_ l: StoreCatalog.Listing) -> some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    StoreIconTile(symbol: l.symbol, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l.title).font(.title2.weight(.semibold))
                        HStack(spacing: 4) {
                            Text("by \(l.author?.name ?? "Unknown")")
                            if l.official == true {
                                Label("Official", systemImage: "checkmark.seal.fill").labelStyle(.titleAndIcon)
                                    .foregroundStyle(.blue)
                            }
                        }
                        .font(.callout).foregroundStyle(.secondary)
                        if let s = l.summary, !s.isEmpty { Text(s).font(.callout).padding(.top, 2) }
                    }
                    Spacer(minLength: 8)
                    action(l)
                }
                .padding(.vertical, 4)
                if let m = store.compatibility(l).message {
                    Label(m, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                if !l.isListed, let reason = l.statusReason {
                    Label(reason, systemImage: "info.circle").foregroundStyle(.secondary)
                }
                if justInstalled {
                    Label("Installed. It's off until you turn it on in Extensions.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }

            if let d = l.description, !d.isEmpty {
                Section("About") { Text(d).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }

            if let p = l.permissions {
                Section {
                    LabeledContent { Text(p.network.isEmpty ? "Nothing" : p.network.joined(separator: "\n")).multilineTextAlignment(.trailing).textSelection(.enabled) } label: {
                        Label("Connects to", systemImage: "network")
                    }
                    LabeledContent { Text(credentials(p.credentials)) } label: { Label("Token", systemImage: "key.fill") }
                    LabeledContent { Text(alerts(p.alerts)) } label: { Label("Alerts", systemImage: "bell.badge.fill") }
                    LabeledContent { Text(p.openLinks ? "Yes, https only" : "No") } label: { Label("Opens links", systemImage: "link") }
                    LabeledContent { Text(p.remoteImages ? "Yes, https only" : "No") } label: { Label("Loads images", systemImage: "photo") }
                } header: {
                    Text("Permissions")
                } footer: {
                    Text("Checked by the Store against the package. Extensions can't run code, read files or change settings.")
                }
            }

            Section("Information") {
                LabeledContent("Version", value: l.version ?? "–")
                if let r = store.record(for: l.id) { LabeledContent("Installed", value: r.version) }
                if let u = l.updated { LabeledContent("Updated", value: Self.day(u)) }
                if let s = l.stitchy { LabeledContent("Compatibility", value: s.max.map { "Stitchy \(s.min) – \($0)" } ?? "Stitchy \(s.min) or later") }
                let names = (l.categories ?? []).compactMap { id in store.catalog?.categories?.first { $0.id == id }?.name ?? id }
                if !names.isEmpty { LabeledContent("Category", value: names.joined(separator: ", ")) }
                if let tags = l.tags, !tags.isEmpty { LabeledContent("Tags", value: tags.joined(separator: ", ")) }
                if let d = l.download { LabeledContent("Size", value: d.size.formatted(.byteCount(style: .file))) }
                if let c = l.components { LabeledContent("Components", value: "\(c)") }
                if let gh = l.author?.github, let url = URL(string: "https://github.com/\(gh)") {
                    LabeledContent("Author") { Link("@\(gh)", destination: url) }
                }
            }

            if let versions = l.versions, !versions.isEmpty {
                Section("Version History") {
                    ForEach(versions.reversed()) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(v.version).font(.body.weight(.medium))
                                Spacer()
                                Text(Self.day(v.date)).foregroundStyle(.secondary)
                            }
                            if !v.notes.isEmpty { Text(v.notes).font(.callout).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: justInstalled)
        .confirmationDialog("Update \(l.title) to \(l.version ?? "")?", isPresented: $confirmUpdate) {
            Button("Replace My Copy") { run(l, .replace) }
            Button("Keep Both") { run(l, .keepBoth) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text((store.isEdited(l.id) ? "You've changed your copy since installing it. Replacing it loses those changes. " : "")
                 + "The new version arrives turned off, like every install. Your saved token is kept.")
        }
    }

    @ViewBuilder private func action(_ l: StoreCatalog.Listing) -> some View {
        if store.busy.contains(l.id) {
            ProgressView().controlSize(.small)
        } else if store.hasUpdate(l) {
            Button("Update…") { confirmUpdate = true }.buttonStyle(.borderedProminent)
                .disabled(!store.compatibility(l).isCompatible)
        } else if store.isInstalled(l.id) {
            Label("Installed", systemImage: "checkmark").foregroundStyle(.secondary)
        } else {
            Button("Install") { run(l, .install) }.buttonStyle(.borderedProminent)
                .disabled(!store.compatibility(l).isCompatible)
        }
    }

    private func run(_ l: StoreCatalog.Listing, _ mode: StoreService.Mode) {
        Task {
            do {
                try await store.install(l, mode: mode)
                justInstalled = true
            } catch let f as StoreCatalog.Failure {
                error = f.message
            } catch let f as ExtensionShare.Failure {
                error = f.message
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func credentials(_ c: String) -> String {
        switch c {
        case "none": "Not needed"
        case "bearer": "Bearer token (you add it)"
        case "apiKeyHeader", "apiKeyQuery": "API key (you add it)"
        default: c
        }
    }

    private func alerts(_ a: String) -> String {
        switch a {
        case "none": "None"
        case "island": "Island alerts"
        case "islandAndNotification": "Island alerts and notifications"
        default: a
        }
    }

    static func day(_ s: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f.date(from: s)?.formatted(date: .abbreviated, time: .omitted) ?? s
    }
}

/// An extension icon in the same tile the Extensions list uses.
struct StoreIconTile: View {
    let symbol: String
    var size: CGFloat

    var body: some View {
        ExtSymbol(name: symbol, size: size * 0.54)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Color.accentColor.gradient))
            .accessibilityHidden(true)
    }
}
