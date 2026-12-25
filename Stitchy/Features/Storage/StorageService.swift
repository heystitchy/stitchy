// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Disk space: the startup volume's capacity, what fills it by category, the
/// largest files in the user's folders, and things that are safe to clear.
/// Reads sizes only when the user asks for a scan (the user folders prompt for
/// access). Nothing is ever deleted: cleaning moves items to the Trash.
@MainActor @Observable
final class StorageService {
    struct Category: Identifiable, Equatable {
        let id: String
        let name: String
        let symbol: String
        let color: Color
        var bytes: Int64
        var urls: [URL] = []
    }

    struct Item: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        let bytes: Int64
        let modified: Date?
        var name: String { url.lastPathComponent }
    }

    struct Suggestion: Identifiable, Equatable {
        enum Action: Equatable { case trash, reveal }
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let color: Color
        let bytes: Int64
        let urls: [URL]
        var action: Action = .trash
        /// Ticked for cleaning from the start: only things apps rebuild by themselves.
        var rebuildable = false
    }

    struct App: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        let name: String
        let bundleID: String?
        let lastUsed: Date?
        var bytes: Int64?
    }

    /// The app itself, or something it left in the Library.
    struct AppFile: Identifiable, Equatable {
        var id: URL { url }
        let url: URL
        let place: String
        let bytes: Int64
        /// Named exactly after the app's bundle identifier. The rest only share the app's
        /// name, so they start unticked.
        let certain: Bool
    }

    enum Phase: Equatable { case idle, scanning(String), done(Date) }

    private(set) var volumeName = "Macintosh HD"
    private(set) var total: Int64 = 0
    private(set) var free: Int64 = 0
    private(set) var categories: [Category] = []
    private(set) var largest: [Item] = []
    private(set) var suggestions: [Suggestion] = []
    private(set) var phase: Phase = .idle
    private(set) var lastError: String?
    /// What the last clean moved, so it can be put back.
    private(set) var lastMoved: (bytes: Int64, items: [(from: URL, to: URL)])?
    private(set) var isMoving = false
    private(set) var apps: [App] = []

    var used: Int64 { max(total - free, 0) }
    var isScanning: Bool { if case .scanning = phase { true } else { false } }

    private let home: URL
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
        refreshVolume()
    }

    /// Capacity and free space of the startup volume (no file access needed).
    func refreshVolume() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeLocalizedNameKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return }
        total = Int64(v.volumeTotalCapacity ?? 0)
        free = v.volumeAvailableCapacityForImportantUsage ?? 0
        if let name = v.volumeLocalizedName { volumeName = name }
    }

    /// The categories Stitchy measures, in the order they're drawn.
    nonisolated static func plan(home: URL) -> [Category] {
        func h(_ p: String) -> URL { home.appendingPathComponent(p) }
        return [
            Category(id: "apps", name: "Apps", symbol: "app.fill", color: .accent, bytes: 0,
                     urls: [URL(fileURLWithPath: "/Applications"), h("Applications")]),
            Category(id: "documents", name: "Documents", symbol: "doc.fill", color: Color(red: 0.6, green: 0.78, blue: 1), bytes: 0, urls: [h("Documents")]),
            Category(id: "downloads", name: "Downloads", symbol: "arrow.down.circle.fill", color: .cyan, bytes: 0, urls: [h("Downloads")]),
            Category(id: "desktop", name: "Desktop", symbol: "menubar.dock.rectangle", color: .teal, bytes: 0, urls: [h("Desktop")]),
            Category(id: "media", name: "Media", symbol: "photo.fill", color: .yellow, bytes: 0,
                     urls: [h("Pictures"), h("Movies"), h("Music")]),
            Category(id: "developer", name: "Developer", symbol: "hammer.fill", color: .indigo, bytes: 0, urls: [h("Library/Developer")]),
            Category(id: "caches", name: "Caches", symbol: "shippingbox.fill", color: .mint, bytes: 0, urls: [h("Library/Caches")]),
            Category(id: "trash", name: "Trash", symbol: "trash.fill", color: .green, bytes: 0, urls: [h(".Trash")]),
        ]
    }

    /// Measures every category, then finds the largest files and the cleanup suggestions.
    func scan() async {
        guard !isScanning else { return }
        refreshVolume()
        lastError = nil
        var plan = Self.plan(home: home)
        categories = plan
        var found: [Item] = []
        for i in plan.indices {
            phase = .scanning(plan[i].name)
            let urls = plan[i].urls
            let userFolder = ["documents", "downloads", "desktop", "media"].contains(plan[i].id)
            let (bytes, big) = await Task.detached(priority: .utility) {
                Self.measure(urls, collectFilesOver: userFolder ? 50_000_000 : nil)
            }.value
            plan[i].bytes = bytes
            found += big
            categories = plan
        }
        largest = Array(found.sorted { $0.bytes > $1.bytes }.prefix(40))
        phase = .scanning("cleanup")
        let home = home
        suggestions = await Task.detached(priority: .utility) { Self.findSuggestions(home: home) }.value
        phase = .done(Date())
    }

    /// Space the scan couldn't attribute: macOS, other users, app data in Library.
    var otherBytes: Int64 { max(used - categories.reduce(0) { $0 + $1.bytes }, 0) }

    /// Moves items to the Trash, off the main thread. Failures are reported in `lastError`.
    func trash(_ urls: [URL]) async {
        guard !isMoving, !urls.isEmpty else { return }
        isMoving = true
        defer { isMoving = false }
        let (moved, items) = await Task.detached(priority: .userInitiated) {
            var moved: Int64 = 0
            var items: [(from: URL, to: URL)] = []
            for url in urls {
                let bytes = Self.measure([url], collectFilesOver: nil).bytes
                var result: NSURL?
                if (try? FileManager.default.trashItem(at: url, resultingItemURL: &result)) != nil, let to = result as URL? {
                    moved += bytes
                    items.append((url, to))
                }
            }
            return (moved, items)
        }.value
        let gone = Set(items.map(\.from))
        largest.removeAll { gone.contains($0.url) }
        apps.removeAll { gone.contains($0.url) }
        suggestions = suggestions.compactMap { s in
            let left = s.urls.filter { !gone.contains($0) }
            if left.isEmpty, s.action == .trash { return nil }
            return left.count == s.urls.count ? s : Suggestion(id: s.id, title: s.title, detail: s.detail, symbol: s.symbol, color: s.color,
                                                              bytes: max(s.bytes - moved, 0), urls: left, action: s.action, rebuildable: s.rebuildable)
        }
        if !items.isEmpty { lastMoved = (moved, items) }
        let failed = urls.count - items.count
        lastError = failed == 0 ? nil : "\(failed) item\(failed == 1 ? "" : "s") couldn't be moved. macOS protects \(failed == 1 ? "it" : "them"); use Finder instead."
        refreshVolume()
    }

    /// Moves everything from the last clean back where it was. Never replaces something that's there now.
    func putBack() async {
        guard let last = lastMoved, !isMoving else { return }
        isMoving = true
        defer { isMoving = false }
        let left = await Task.detached(priority: .userInitiated) {
            last.items.filter { (try? FileManager.default.moveItem(at: $0.to, to: $0.from)) == nil }
        }.value
        lastMoved = nil
        lastError = left.isEmpty ? nil : "\(left.count) item\(left.count == 1 ? " is" : "s are") still in the Trash: something new is in the old place."
        if !apps.isEmpty { await loadApps() }
        if case .done = phase { await scan() }
    }

    func forgetLastMoved() { lastMoved = nil }

    // MARK: Apps

    /// Lists installed apps at once, then fills in their sizes.
    func loadApps() async {
        let home = home
        apps = await Task.detached(priority: .userInitiated) {
            Self.installedApps(in: [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")])
        }.value
        for app in apps where app.bytes == nil {
            guard !Task.isCancelled else { return }
            let bytes = await Task.detached(priority: .utility) { Self.measure([app.url], collectFilesOver: nil).bytes }.value
            if let i = apps.firstIndex(where: { $0.url == app.url }) { apps[i].bytes = bytes }
        }
    }

    /// Apps the user can remove: not Stitchy, not Safari (part of macOS).
    nonisolated static func installedApps(in folders: [URL]) -> [App] {
        let fm = FileManager.default
        func apps(in folder: URL) -> [URL] {
            let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return items.filter { $0.pathExtension == "app" }
        }
        return folders.flatMap { folder in
            // One level of subfolders too ("Adobe Photoshop 2026/…app", "Utilities").
            let inner = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return apps(in: folder) + inner.filter { $0.pathExtension.isEmpty }.flatMap(apps(in:))
        }.compactMap { url in
            let id = Bundle(url: url)?.bundleIdentifier
            guard id != Bundle.main.bundleIdentifier || id == nil, id != "com.apple.Safari" else { return nil }
            let used = NSMetadataItem(url: url)?.value(forAttribute: "kMDItemLastUsedDate") as? Date
            return App(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id, lastUsed: used)
        }
    }

    func files(for app: App) async -> [AppFile] {
        let home = home
        let files = await Task.detached(priority: .userInitiated) { Self.leftovers(of: app, home: home) }.value
        // Another copy of the same app still uses these files.
        guard let id = app.bundleID, apps.contains(where: { $0.bundleID == id && $0.url != app.url }) else { return files }
        return files.map { $0.url == app.url ? $0 : AppFile(url: $0.url, place: $0.place, bytes: $0.bytes, certain: false) }
    }

    /// The app first, then its files in the user's Library, largest first.
    nonisolated static func leftovers(of app: App, home: URL) -> [AppFile] {
        let places = [("Application Support", "App data"), ("Caches", "Cache"), ("Containers", "Container"), ("Preferences", "Settings"),
                      ("HTTPStorages", "Web data"), ("WebKit", "Web data"), ("Logs", "Logs"), ("Saved Application State", "Window state"),
                      ("Application Scripts", "Scripts"), ("LaunchAgents", "Login helper"), ("Cookies", "Cookies")]
        var found: [AppFile] = []
        for (folder, place) in places {
            let items = (try? FileManager.default.contentsOfDirectory(at: home.appendingPathComponent("Library/\(folder)"), includingPropertiesForKeys: nil)) ?? []
            for url in items {
                guard let certain = isLeftover(url.lastPathComponent, bundleID: app.bundleID, name: app.name) else { continue }
                found.append(AppFile(url: url, place: place, bytes: measure([url], collectFilesOver: nil).bytes, certain: certain))
            }
        }
        let own = AppFile(url: app.url, place: "The app", bytes: app.bytes ?? measure([app.url], collectFilesOver: nil).bytes, certain: true)
        return [own] + found.sorted { $0.bytes > $1.bytes }
    }

    /// true: named after the bundle identifier. false: only shares the app's name. nil: not this app's.
    nonisolated static func isLeftover(_ file: String, bundleID: String?, name: String) -> Bool? {
        var base = file
        for ending in [".plist", ".savedState", ".binarycookies"] where base.hasSuffix(ending) { base = String(base.dropLast(ending.count)) }
        if let bundleID, !bundleID.isEmpty, base.caseInsensitiveCompare(bundleID) == .orderedSame { return true }
        return name.count > 2 && base.caseInsensitiveCompare(name) == .orderedSame ? false : nil
    }

    nonisolated static func isRunning(_ app: App) -> Bool {
        app.bundleID.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? false
    }

    /// Sample data for design snapshots.
    func loadPreview(sizes: [String: Int64], suggestions: [Suggestion], apps: [App], largest: [Item] = [], moved: Int64? = nil) {
        self.largest = largest
        lastMoved = moved.map { ($0, []) }
        categories = Self.plan(home: home).map { var c = $0; c.bytes = sizes[c.id] ?? 0; return c }
        (self.suggestions, self.apps, phase) = (suggestions, apps, .done(Date()))
    }

    func reveal(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    // MARK: - Measuring (off the main actor)

    /// Allocated size of everything under `urls`, plus files above `collectFilesOver`
    /// that aren't inside an app or library package.
    nonisolated static func measure(_ urls: [URL], collectFilesOver threshold: Int64?) -> (bytes: Int64, big: [Item]) {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey, .contentModificationDateKey]
        var total: Int64 = 0
        var big: [Item] = []
        for root in urls {
            if let v = try? root.resourceValues(forKeys: Set(keys)), v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                continue
            }
            guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
            else { continue }
            for case let url as URL in walker {
                guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
                let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                total += size
                if let threshold, size >= threshold, !insidePackage(url, root: root) {
                    big.append(Item(url: url, bytes: size, modified: v.contentModificationDate))
                }
            }
        }
        return (total, big)
    }

    /// shortcut: judged by extension, not the package bit; good enough for the common libraries.
    nonisolated static func insidePackage(_ url: URL, root: URL) -> Bool {
        let packages: Set<String> = ["app", "photoslibrary", "musiclibrary", "tvlibrary", "photolibrary", "bundle", "framework", "logicx", "fcpbundle"]
        return url.pathComponents.dropFirst(root.pathComponents.count).dropLast().contains { packages.contains(($0 as NSString).pathExtension.lowercased()) }
    }

    nonisolated static func findSuggestions(home: URL, now: Date = Date()) -> [Suggestion] {
        let fm = FileManager.default
        func children(_ path: String) -> [URL] {
            (try? fm.contentsOfDirectory(at: home.appendingPathComponent(path), includingPropertiesForKeys: nil)) ?? []
        }
        func size(_ urls: [URL]) -> Int64 { measure(urls, collectFilesOver: nil).bytes }
        var out: [Suggestion] = []

        let derived = children("Library/Developer/Xcode/DerivedData")
        let derivedBytes = size(derived)
        if derivedBytes > 50_000_000 {
            out.append(Suggestion(id: "derived", title: "Xcode build data", detail: "Xcode makes it again",
                                  symbol: "hammer.fill", color: .indigo, bytes: derivedBytes, urls: derived, rebuildable: true))
        }
        let support = children("Library/Developer/Xcode/iOS DeviceSupport")
        let supportBytes = size(support)
        if supportBytes > 200_000_000 {
            out.append(Suggestion(id: "devicesupport", title: "iOS device support", detail: "Fetched again when needed",
                                  symbol: "iphone", color: .indigo, bytes: supportBytes, urls: support, rebuildable: true))
        }
        // Per-app caches big enough to matter; apps recreate them.
        let caches = children("Library/Caches").map { ($0, size([$0])) }.filter { $0.1 > 100_000_000 }
        if !caches.isEmpty {
            out.append(Suggestion(id: "caches", title: "App caches",
                                  detail: caches.sorted { $0.1 > $1.1 }.prefix(3).map { $0.0.lastPathComponent }.joined(separator: ", "),
                                  symbol: "shippingbox.fill", color: .mint, bytes: caches.reduce(0) { $0 + $1.1 }, urls: caches.map(\.0), rebuildable: true))
        }
        let downloads = children("Downloads")
        let installers = downloads.filter { ["dmg", "pkg", "xip", "iso"].contains($0.pathExtension.lowercased()) }
        let installerBytes = size(installers)
        if installerBytes > 20_000_000 {
            out.append(Suggestion(id: "installers", title: "Installers in Downloads",
                                  detail: "\(installers.count) disk image\(installers.count == 1 ? "" : "s") and packages",
                                  symbol: "opticaldiscdrive.fill", color: .cyan, bytes: installerBytes, urls: installers))
        }
        let cutoff = now.addingTimeInterval(-90 * 86_400)
        let old = downloads.filter { url in
            !installers.contains(url) && !url.lastPathComponent.hasPrefix(".")
                && ((try? url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate) ?? now) < cutoff
        }
        let oldBytes = size(old)
        if oldBytes > 50_000_000 {
            out.append(Suggestion(id: "olddownloads", title: "Old downloads", detail: "\(old.count) unopened for 3 months",
                                  symbol: "clock.arrow.circlepath", color: .teal, bytes: oldBytes, urls: old))
        }
        let trash = home.appendingPathComponent(".Trash")
        let trashBytes = size([trash])
        if trashBytes > 50_000_000 {
            // Emptying is permanent, so Stitchy only shows the Trash; the user empties it in Finder.
            out.append(Suggestion(id: "trash", title: "Trash", detail: "Empty it in Finder",
                                  symbol: "trash.fill", color: .green, bytes: trashBytes, urls: [trash], action: .reveal))
        }
        return out.sorted { $0.bytes > $1.bytes }
    }
}

extension Int64 {
    /// "1.2 GB", as Finder writes file sizes.
    var fileSize: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
