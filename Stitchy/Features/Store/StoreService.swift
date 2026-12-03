// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Observation

/// Browses the Stitchy Store and installs from it. The catalog is fetched only
/// when the Store is opened (or refreshed), and the last good copy is kept for
/// offline use. Installs go through `ExtensionShare.importData`, exactly like
/// importing a file, after the download's size and SHA-256 match the catalog.
@MainActor @Observable
final class StoreService {
    /// Where a local extension came from, so updates can be offered.
    struct InstallRecord: Codable, Equatable {
        var storeID: String
        var version: String
        var sha256: String
        var extensionID: UUID
        var installed: Date
    }

    enum Phase: Equatable { case idle, loading, failed(String) }

    private(set) var catalog: StoreCatalog.Catalog?
    private(set) var lastUpdated: Date?
    private(set) var phase: Phase = .idle
    private(set) var records: [InstallRecord] = []
    /// Store ids being downloaded or installed right now.
    private(set) var busy: Set<String> = []

    @ObservationIgnored private let extensions: ExtensionStore
    @ObservationIgnored private let cacheFile: URL
    @ObservationIgnored private let recordsFile: URL
    @ObservationIgnored let appVersion: String
    @ObservationIgnored private var fetchTask: Task<Void, Never>?

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 40
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    init(extensions: ExtensionStore, directory: URL? = nil, appVersion: String = StoreCatalog.appVersion) {
        self.extensions = extensions
        self.appVersion = appVersion
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stitchy", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheFile = dir.appendingPathComponent("store-catalog.json")
        recordsFile = dir.appendingPathComponent("store-installs.json")
        if let data = try? Data(contentsOf: cacheFile), let c = try? StoreCatalog.parse(data) {
            catalog = c
            lastUpdated = (try? cacheFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        if let data = try? Data(contentsOf: recordsFile) {
            records = (try? JSONDecoder.extensions.decode([InstallRecord].self, from: data)) ?? []
        }
    }

    // MARK: Catalog

    /// Fetches unless a fetch is running or the catalog is fresher than `maxAge`.
    func refresh(maxAge: TimeInterval = 0) {
        if fetchTask != nil { return }
        if maxAge > 0, let lastUpdated, Date().timeIntervalSince(lastUpdated) < maxAge, catalog != nil { return }
        phase = .loading
        fetchTask = Task { [weak self] in
            let result: Result<Data, StoreCatalog.Failure>
            do { result = .success(try await Self.get(StoreCatalog.catalogURL, limit: StoreCatalog.maxCatalogBytes)) } catch let f as StoreCatalog.Failure { result = .failure(f) } catch { result = .failure(.network(error.localizedDescription)) }
            self?.finishFetch(result)
        }
    }

    private func finishFetch(_ result: Result<Data, StoreCatalog.Failure>) {
        fetchTask = nil
        switch result {
        case .success(let data):
            do {
                catalog = try StoreCatalog.parse(data)
                lastUpdated = Date()
                phase = .idle
                try? data.write(to: cacheFile, options: .atomic)
            } catch let f as StoreCatalog.Failure {
                phase = .failed(f.message)
            } catch {
                phase = .failed(StoreCatalog.Failure.invalid.message)
            }
        case .failure(let f):
            phase = .failed(f.message)
        }
    }

    /// A GET with a hard size limit; anything else (redirects to http, huge bodies) fails.
    nonisolated private static func get(_ url: URL, limit: Int) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(from: url) } catch { throw StoreCatalog.Failure.network((error as NSError).localizedDescription) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw StoreCatalog.Failure.http(http.statusCode)
        }
        guard response.url?.scheme == "https" else { throw StoreCatalog.Failure.unavailable }
        guard data.count <= limit else { throw StoreCatalog.Failure.tooLarge }
        return data
    }

    // MARK: Lists

    var listings: [StoreCatalog.Listing] { catalog?.extensions ?? [] }

    /// Listings people can browse: published, complete and well formed.
    var browsable: [StoreCatalog.Listing] { listings.filter { $0.isListed && $0.isInstallable } }

    func listing(_ id: String) -> StoreCatalog.Listing? { listings.first { $0.id == id } }

    /// The install record, if its extension still exists (the user may have deleted it).
    func record(for storeID: String) -> InstallRecord? {
        records.last { $0.storeID == storeID && extensions.extensionNamed($0.extensionID) != nil }
    }

    func isInstalled(_ storeID: String) -> Bool { record(for: storeID) != nil }

    func hasUpdate(_ l: StoreCatalog.Listing) -> Bool {
        guard let r = record(for: l.id), l.isInstallable, let new = l.version.flatMap(SemVer.init), let old = SemVer(r.version) else { return false }
        return new > old
    }

    var installed: [InstallRecord] {
        records.filter { extensions.extensionNamed($0.extensionID) != nil }
    }

    var updates: [StoreCatalog.Listing] { listings.filter(hasUpdate) }

    func compatibility(_ l: StoreCatalog.Listing) -> StoreCatalog.Compatibility {
        StoreCatalog.compatibility(of: l, appVersion: appVersion)
    }

    /// Whether the user changed their copy since installing it (edits bump `modified`; toggling on/off doesn't).
    func isEdited(_ storeID: String) -> Bool {
        guard let r = record(for: storeID), let e = extensions.extensionNamed(r.extensionID) else { return false }
        return e.modified.timeIntervalSince(r.installed) > 2
    }

    // MARK: Install

    enum Mode { case install, replace, keepBoth }

    /// Downloads, verifies and installs. Throws `StoreCatalog.Failure` or `ExtensionShare.Failure`.
    func install(_ l: StoreCatalog.Listing, mode: Mode = .install) async throws {
        guard l.isInstallable, let d = l.download, let url = URL(string: d.url) else { throw StoreCatalog.Failure.unavailable }
        busy.insert(l.id)
        defer { busy.remove(l.id) }
        let data = try await Self.get(url, limit: d.size)
        try install(l, packageData: data, mode: mode)
    }

    /// Verifies already-downloaded bytes against the listing and installs them.
    /// `.install` adds a new extension; `.replace` swaps the recorded copy for the new version
    /// keeping its local id (so its Keychain token stays); `.keepBoth` adds the new version beside it.
    /// Every path ends disabled, with automations off, as all imports do.
    func install(_ l: StoreCatalog.Listing, packageData data: Data, mode: Mode = .install) throws {
        guard l.isInstallable, let d = l.download, let version = l.version else { throw StoreCatalog.Failure.unavailable }
        if let m = compatibility(l).message { throw StoreCatalog.Failure.incompatible(m) }
        try StoreCatalog.verify(data, against: d)
        var ext = try ExtensionShare.importData(data)

        let installedID: UUID
        if mode == .replace, let r = record(for: l.id), let old = extensions.extensionNamed(r.extensionID) {
            ext.id = old.id
            ext.created = old.created
            extensions.update(ext)
            installedID = old.id
        } else {
            installedID = extensions.add(imported: ext).id
        }
        records.removeAll { $0.storeID == l.id || $0.extensionID == installedID }
        // shortcut: one record per Store id; with .keepBoth the older copy stops getting update offers.
        records.append(InstallRecord(storeID: l.id, version: version, sha256: d.sha256.lowercased(), extensionID: installedID,
                                     installed: Date()))
        saveRecords()
    }

    private func saveRecords() {
        guard let data = try? JSONEncoder.extensions.encode(records) else { return }
        try? data.write(to: recordsFile, options: .atomic)
    }
}
