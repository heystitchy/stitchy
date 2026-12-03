// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Stitchy

@Suite struct StoreCatalogTests {
    /// Shaped like the real catalog.json (stitchy-store, schemaVersion 1).
    static func catalog(sha: String = String(repeating: "a", count: 64), size: Int = 100, min: String = "1.3.0",
                        max: String? = nil, schema: Int = 1, format: Int = 2) -> Data {
        let maxField = max.map { ", \"max\": \"\($0)\"" } ?? ""
        return Data("""
        {
          "schemaVersion": \(schema),
          "name": "Stitchy Store",
          "repository": "https://github.com/heystitchy/stitchy-store",
          "categories": [{"id": "science", "name": "Science & Space"}],
          "extensions": [
            {
              "id": "space-launches", "name": "Space Launches", "summary": "Upcoming launches",
              "description": "The next rocket launch.", "author": {"name": "kebab", "github": "kebabmario"},
              "official": true, "icon": {"symbol": "stitchy.rocket"}, "categories": ["science"], "tags": ["space"],
              "screenshots": [], "status": "published", "featured": false, "published": "2026-12-03", "updated": "2026-12-03",
              "version": "1.0.0", "stitchy": {"min": "\(min)"\(maxField)}, "formatVersion": \(format), "components": 47,
              "permissions": {"network": ["ll.thespacedevs.com"], "credentials": "none", "alerts": "island", "openLinks": true, "remoteImages": true},
              "download": {"url": "https://raw.githubusercontent.com/heystitchy/stitchy-store/main/extensions/space-launches/packages/1.0.0.stitchyext", "sha256": "\(sha)", "size": \(size)},
              "versions": [{"version": "1.0.0", "date": "2026-12-03", "notes": "First Store release.", "stitchy": {"min": "1.3.0"}, "sha256": "\(sha)", "url": "x"}],
              "somethingNew": {"ignored": true}
            },
            {"id": "gone", "status": "removed", "statusReason": "The API shut down."},
            {"id": "Bad ID", "status": "published"}
          ]
        }
        """.utf8)
    }

    @Test func parsesTheRealFormat() throws {
        let c = try StoreCatalog.parse(Self.catalog())
        #expect(c.extensions.map(\.id) == ["space-launches", "gone"])   // bad id dropped, unknown fields ignored
        let l = c.extensions[0]
        #expect(l.isInstallable && l.isListed && l.title == "Space Launches" && l.permissions?.network == ["ll.thespacedevs.com"])
        #expect(!c.extensions[1].isInstallable)
        #expect(c.categories?.first?.name == "Science & Space")
    }

    @Test func rejectsBadCatalogs() {
        #expect(throws: StoreCatalog.Failure.invalid) { try StoreCatalog.parse(Data("not json".utf8)) }
        #expect(throws: StoreCatalog.Failure.invalid) { try StoreCatalog.parse(Data("{\"schemaVersion\":1}".utf8)) }
        #expect(throws: StoreCatalog.Failure.newerSchema) { try StoreCatalog.parse(Self.catalog(schema: 2)) }
    }

    @Test func downloadsMustComeFromTheStore() throws {
        var d = try StoreCatalog.parse(Self.catalog()).extensions[0].download!
        #expect(StoreCatalog.isValid(d))
        d.url = "https://evil.example.com/x.stitchyext"
        #expect(!StoreCatalog.isValid(d))
        d.url = "https://raw.githubusercontent.com/heystitchy/stitchy-store/../../other/x"
        #expect(!StoreCatalog.isValid(d))
        let tooBig = try StoreCatalog.parse(Self.catalog(size: ExtensionShare.maxImportBytes + 1)).extensions[0]
        #expect(!tooBig.isInstallable)
        let badSha = try StoreCatalog.parse(Self.catalog(sha: "xyz")).extensions[0]
        #expect(!badSha.isInstallable)
    }

    @Test func checksumAndSize() throws {
        let data = Data("hello".utf8)
        let sha = StoreCatalog.sha256(data)
        #expect(sha == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        let ok = StoreCatalog.Download(url: "u", sha256: sha.uppercased(), size: 5)
        try StoreCatalog.verify(data, against: ok)
        #expect(throws: StoreCatalog.Failure.sizeMismatch) { try StoreCatalog.verify(data, against: .init(url: "u", sha256: sha, size: 6)) }
        #expect(throws: StoreCatalog.Failure.checksumMismatch) { try StoreCatalog.verify(Data("hellO".utf8), against: ok) }
    }

    @Test func compatibility() throws {
        func compat(min: String = "1.3.0", max: String? = nil, format: Int = 2, app: String) throws -> StoreCatalog.Compatibility {
            StoreCatalog.compatibility(of: try StoreCatalog.parse(Self.catalog(min: min, max: max, format: format)).extensions[0], appVersion: app)
        }
        #expect(try compat(app: "1.3.0") == .compatible)
        #expect(try compat(app: "1.3.0-nightly.20261126+abcdef1") == .compatible)
        #expect(try compat(app: "1.2.9") == .needsNewerStitchy("1.3.0"))
        #expect(try compat(min: "1.10.0", app: "1.9.0") == .needsNewerStitchy("1.10.0"))
        #expect(try compat(max: "1.3.5", app: "1.4.0") == .tooNewStitchy("1.3.5"))
        #expect(try compat(format: 99, app: "9.0.0") == .needsNewerStitchy("1.3.0"))
        #expect(SemVer("1.2") == nil && SemVer("1.2.x") == nil && SemVer("2.0.0")! > SemVer("1.99.99")!)
    }
}

@Suite @MainActor struct StoreInstallTests {
    func setup() -> (ExtensionStore, StoreService, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stitchy-store-\(UUID())")
        let ext = ExtensionStore(directory: dir)
        return (ext, StoreService(extensions: ext, directory: dir, appVersion: "1.3.0"), dir)
    }

    func package(named name: String) throws -> Data {
        var e = StitchyExtension(name: name)
        e.root.children = [ExtComponent(kind: .heading)]
        return try ExtensionShare.exportData(e)
    }

    func listing(for data: Data, version: String = "1.0.0", min: String = "1.3.0") throws -> StoreCatalog.Listing {
        var l = try StoreCatalog.parse(StoreCatalogTests.catalog(sha: StoreCatalog.sha256(data), size: data.count, min: min)).extensions[0]
        l.version = version
        return l
    }

    @Test func installsDisabledAndRecordsIt() throws {
        let (ext, store, dir) = setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let data = try package(named: "Space Launches")
        let l = try listing(for: data)
        try store.install(l, packageData: data)
        #expect(ext.extensions.count == 1 && ext.extensions[0].enabled == false)
        #expect(store.record(for: l.id)?.version == "1.0.0" && store.isInstalled(l.id))
        #expect(!store.hasUpdate(l))
        // A newer catalog version is an update; replacing keeps the local id.
        let oldID = ext.extensions[0].id
        let v2 = try package(named: "Space Launches")
        let l2 = try listing(for: v2, version: "1.1.0")
        #expect(store.hasUpdate(l2) && store.updates.isEmpty == true)   // `updates` reads the cached catalog, not l2
        try store.install(l2, packageData: v2, mode: .replace)
        #expect(ext.extensions.count == 1 && ext.extensions[0].id == oldID && store.record(for: l.id)?.version == "1.1.0")
        // Records survive a relaunch.
        #expect(StoreService(extensions: ext, directory: dir, appVersion: "1.3.0").record(for: l.id)?.version == "1.1.0")
        // Deleting the extension forgets the install.
        ext.delete(oldID)
        #expect(!store.isInstalled(l.id))
    }

    @Test func refusesTamperedOrIncompatiblePackages() throws {
        let (ext, store, dir) = setup()
        defer { try? FileManager.default.removeItem(at: dir) }
        let data = try package(named: "Tech Radar")
        let l = try listing(for: data)
        var tampered = data
        tampered[tampered.count - 3] = UInt8(ascii: " ")
        #expect(throws: StoreCatalog.Failure.checksumMismatch) { try store.install(l, packageData: tampered) }
        #expect(throws: StoreCatalog.Failure.self) { try store.install(try listing(for: data, min: "9.0.0"), packageData: data) }
        #expect(ext.extensions.isEmpty && store.records.isEmpty)
        // Matching bytes that aren't a Stitchy extension still go through ExtensionShare's checks.
        let junk = Data("{}".utf8)
        #expect(throws: ExtensionShare.Failure.unreadable) { try store.install(try listing(for: junk), packageData: junk) }
    }
}

@Suite struct StoreSubmissionTests {
    static let catalog = try! StoreCatalog.parse(StoreCatalogTests.catalog())

    static func ext() -> StitchyExtension {
        var e = StitchyExtension(name: "Moon Phase")
        e.summary = "Tonight's moon"
        e.dataSource = DataSource(url: "https://api.example.com/moon", refreshSeconds: 600)
        var x = ExtraSource(); x.name = "sun"; x.source = DataSource(url: "https://sun.example.org/v1?lat={lat}")
        e.extraSources = [x]
        var button = ExtComponent(kind: .button); button.linkURL = "https://example.com"
        e.root.children = [ExtComponent(kind: .heading), ExtComponent(kind: .image), button]
        var a = ExtAutomation(); a.delivery = .islandAndNotification
        e.automations = [a]
        return e
    }

    static func draft(id: String = "moon-phase", github: String = "octo") -> StoreSubmission.Draft {
        var d = StoreSubmission.Draft()
        d.id = id
        d.description = "Shows tonight's moon phase in the island."
        d.categories = ["science"]
        d.tags = ["moon", "night-sky"]
        d.author = .init(name: "Octo Cat", github: github, verified: true)
        return d
    }

    @Test func derivesPermissionsLikeTheStore() {
        let p = StoreSubmission.permissions(of: Self.ext())
        #expect(p == .init(network: ["api.example.com", "sun.example.org"], credentials: "none", alerts: "islandAndNotification",
                           openLinks: true, remoteImages: true))
        #expect(StoreSubmission.slug("  Tech Radar! 2 ") == "tech-radar-2")
        #expect(StoreSubmission.host("https://API.example.com:8443/x") == "api.example.com")
    }

    @Test func preparesAValidSubmission() throws {
        let p = StoreSubmission.prepare(Self.ext(), draft: Self.draft(), catalog: Self.catalog, existing: nil,
                                        today: Date(timeIntervalSince1970: 1_796_000_000))
        #expect(p.problems == [])
        #expect(p.files.map(\.path) == ["extensions/moon-phase/listing.json", "extensions/moon-phase/packages/1.0.0.stitchyext"])
        #expect(p.sha256 == StoreCatalog.sha256(p.package))
        #expect(try ExtensionShare.importData(p.package).name == "Moon Phase")    // Stitchy's own format
        let l = try #require(try JSONSerialization.jsonObject(with: p.listing) as? [String: Any])
        #expect(l["id"] as? String == "moon-phase" && l["status"] as? String == "published" && l["official"] == nil)
        #expect((l["author"] as? [String: String]) == ["name": "Octo Cat", "github": "octo"])
        let v = try #require((l["versions"] as? [[String: Any]])?.first)
        #expect(v["sha256"] as? String == p.sha256 && v["version"] as? String == "1.0.0" && (v["stitchy"] as? [String: String]) == ["min": "1.3.0"])
        #expect((l["permissions"] as? [String: Any])?["network"] as? [String] == ["api.example.com", "sun.example.org"])
    }

    @Test func refusesUnsafeOrInvalidSubmissions() {
        func problems(_ edit: (inout StitchyExtension) -> Void = { _ in }, draft: StoreSubmission.Draft = Self.draft(),
                      existing: [String: Any]? = nil) -> String {
            var e = Self.ext()
            edit(&e)
            return StoreSubmission.prepare(e, draft: draft, catalog: Self.catalog, existing: existing).problems.joined(separator: " | ")
        }
        let p1 = problems { $0.dataSource?.url = "http://localhost:8080/x" }
        #expect(p1.contains("https://"))
        let p2 = problems { $0.extraSources[0].source.url = "https://{host}.com/x" }
        #expect(p2.contains("host"))
        let p3 = problems { $0.extraSources[0].source.auth = .bearer }
        #expect(p3.contains("only the first API"))
        let p4 = problems { $0.summary = "mail me at someone@example.com" }
        #expect(p4.contains("email"))
        let p5 = problems { $0.summary = "ghp_" + String(repeating: "a", count: 36) }
        #expect(p5.contains("token"))
        #expect(problems(draft: Self.draft(id: "Bad Id")).contains("Store id"))
        #expect(problems(draft: Self.draft(github: "")).contains("GitHub user name"))
        var d = Self.draft(); d.categories = ["nope"]
        #expect(problems(draft: d).contains("categories"))
        // Secret header values are blanked by Stitchy's export, so they never reach the package.
        let clean = problems { $0.dataSource?.headers = [.init(key: "X-API-Key", value: "abc123")] }
        #expect(clean == "")
        // An id that belongs to someone else, or a version that doesn't go up.
        let theirs: [String: Any] = ["author": ["github": "someone"], "versions": [["version": "1.0.0"]]]
        #expect(problems(existing: theirs).contains("already belongs to @someone"))
        let mine: [String: Any] = ["author": ["github": "octo"], "versions": [["version": "1.0.0"]]]
        #expect(problems(existing: mine).contains("higher than 1.0.0"))
        let p6 = problems { $0.name = "Space Launches" }
        #expect(p6.contains("already in the Store"))
    }

    @Test func updatesAppendAVersionAndKeepTheListing() throws {
        var d = Self.draft()
        d.version = "1.1.0"
        d.notes = "Faster."
        let existing: [String: Any] = ["id": "moon-phase", "official": true, "screenshots": ["screenshots/1.png"],
                                       "author": ["name": "Old", "github": "octo", "image": "author.png"],
                                       "versions": [["version": "1.0.0", "date": "2026-01-01", "notes": "First.", "sha256": "x", "stitchy": ["min": "1.3.0"]]]]
        let p = StoreSubmission.prepare(Self.ext(), draft: d, catalog: Self.catalog, existing: existing)
        #expect(p.problems == [] && p.isUpdate)
        let l = try #require(try JSONSerialization.jsonObject(with: p.listing) as? [String: Any])
        #expect(l["official"] as? Bool == true && (l["screenshots"] as? [String]) == ["screenshots/1.png"])
        #expect((l["versions"] as? [[String: Any]])?.map { $0["version"] as? String } == ["1.0.0", "1.1.0"])
        #expect((l["author"] as? [String: String])?["image"] == "author.png")   // kept: no new picture chosen
    }
}
