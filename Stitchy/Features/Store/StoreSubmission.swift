// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Prepares a Stitchy Store submission from a local extension: the package
/// (Stitchy's own `.stitchyext` export), its SHA-256, the derived permissions
/// and `listing.json` in the stitchy-store schema. The checks mirror the Store's
/// validator (`tools/store.py` in heystitchy/stitchy-store), which CI runs again
/// on the pull request. Pure data: nothing here touches the network.
enum StoreSubmission {
    static let upstream = "heystitchy/stitchy-store"
    static let rawBase = "https://raw.githubusercontent.com/heystitchy/stitchy-store/main/"
    /// The first Stitchy release that reads each extension format (store.py `FORMAT_MIN_STITCHY`).
    static let formatMinStitchy = [1: "1.3.0", 2: "1.3.0"]

    struct Permissions: Equatable {
        var network: [String]
        var credentials: String
        var alerts: String
        var openLinks: Bool
        var remoteImages: Bool

        var json: [String: Any] {
            ["network": network, "credentials": credentials, "alerts": alerts, "openLinks": openLinks, "remoteImages": remoteImages]
        }
    }

    struct Author: Equatable {
        var name: String
        /// GitHub user name. `verified` is true only when it came from a signed-in GitHub account.
        var github: String
        var verified: Bool
        /// A 128×128 PNG, already re-encoded (`ExtIconImage.normalized`), so only pixels are included.
        var image: Data?
    }

    struct Draft: Equatable {
        var id = ""
        var version = "1.0.0"
        var description = ""
        var notes = ""
        var categories: [String] = []
        var tags: [String] = []
        var author = Author(name: "", github: "", verified: false)
    }

    struct File: Identifiable, Equatable {
        let path: String
        let data: Data
        var id: String { path }
    }

    struct Prepared: Equatable {
        let extensionName: String
        let package: Data
        let sha256: String
        let permissions: Permissions
        let listing: Data
        let files: [File]
        let isUpdate: Bool
        let problems: [String]
        var isValid: Bool { problems.isEmpty }
    }

    // MARK: Prepare

    /// `existing` is the listing.json already in the Store for `draft.id` (nil for a new extension).
    static func prepare(_ ext: StitchyExtension, draft: Draft, catalog: StoreCatalog.Catalog?,
                        existing: [String: Any]?, today: Date = Date()) -> Prepared {
        var problems: [String] = []
        let package: Data
        do { package = try ExtensionShare.exportData(ext) } catch {
            return Prepared(extensionName: ext.name, package: Data(), sha256: "", permissions: permissions(of: ext), listing: Data(),
                            files: [], isUpdate: existing != nil, problems: ["Stitchy couldn't export this extension."])
        }
        // Check exactly what ships: the sanitized export, decoded back.
        let shipped = (try? JSONDecoder.extensions.decode(ExtensionShare.Package.self, from: package))?.extension ?? ExtensionShare.sanitized(ext)
        problems += packageProblems(package, ext: shipped)
        problems += listingProblems(draft, name: shipped.name, catalog: catalog, existing: existing)

        let perms = permissions(of: shipped)
        let sha = StoreCatalog.sha256(package)
        let listing = listingJSON(draft, permissions: perms, sha256: sha, formatVersion: shipped.formatVersion,
                                  existing: existing, today: today)
        let dir = "extensions/\(draft.id)/"
        var files = [File(path: dir + "listing.json", data: listing),
                     File(path: dir + "packages/\(draft.version).stitchyext", data: package)]
        if let image = draft.author.image { files.append(File(path: dir + "author.png", data: image)) }
        return Prepared(extensionName: shipped.name, package: package, sha256: sha, permissions: perms, listing: listing,
                        files: files, isUpdate: existing != nil, problems: problems)
    }

    // MARK: Derived facts (same rules as store.py)

    static func permissions(of ext: StitchyExtension) -> Permissions {
        var hosts = Set<String>()
        for url in ([ext.dataSource] + ext.extraSources.map { Optional($0.source) }).compactMap({ $0?.url }) {
            if let h = host(url) { hosts.insert(h) }
        }
        var links = false, images = false
        func walk(_ c: ExtComponent) {
            if !c.linkURL.isEmpty || c.kind == .button { links = true }
            if c.kind == .image { images = true }
            c.children.forEach(walk)
        }
        walk(ext.root)
        let alerts = ext.automations.contains { $0.delivery == .islandAndNotification } ? "islandAndNotification"
            : ext.automations.isEmpty ? "none" : "island"
        return Permissions(network: hosts.sorted(), credentials: ext.dataSource?.auth.rawValue ?? "none",
                           alerts: alerts, openLinks: links, remoteImages: images)
    }

    /// The host of `scheme://host[:port]/…`, lowercased, or nil when the address isn't absolute.
    static func host(_ url: String) -> String? {
        guard let r = url.range(of: "://") else { return nil }
        let authority = url[r.upperBound...].prefix { $0 != "/" }
        guard !authority.isEmpty else { return nil }
        if authority.hasPrefix("[") { return String(authority).lowercased() }
        return String(authority.split(separator: ":", maxSplits: 1).first ?? authority).lowercased()
    }

    static func slug(_ name: String) -> String {
        var out = ""
        for ch in name.lowercased() {
            if ch.isASCII, ch.isLetter || ch.isNumber { out.append(ch) } else if !out.hasSuffix("-") { out.append("-") }
        }
        return String(out.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    // MARK: Package checks

    static func packageProblems(_ data: Data, ext: StitchyExtension) -> [String] {
        var p: [String] = []
        if data.count > ExtensionShare.maxImportBytes { p.append("The package is larger than 1 MB.") }
        if (try? ExtensionShare.importData(data)) == nil { p.append("Stitchy can't import the exported package.") }
        let name = ext.name
        if name.isEmpty || name.count > 60 || name != name.trimmingCharacters(in: .whitespacesAndNewlines) {
            p.append("The extension's name must be 1–60 characters with no spaces at the start or end. Rename it in Extensions.")
        }
        if ext.summary.count > 200 { p.append("The extension's summary must be at most 200 characters.") }
        if let img = ext.iconImage, img.count > ExtIconImage.maxBytes || pngSize(img).map({ $0 == (128, 128) }) != true {
            p.append("The extension's icon image must be a 128×128 PNG of at most 200 KB.")
        }
        if let ds = ext.dataSource { p += sourceProblems(ds, label: "The first API", primary: true) }
        if !ext.extraSources.isEmpty, ext.dataSource == nil { p.append("Extra APIs need a first API.") }
        if ext.extraSources.count > ExtraSource.maxCount { p.append("At most \(ExtraSource.maxCount) extra APIs.") }
        var names = Set<String>()
        for x in ext.extraSources {
            if x.name.isEmpty || x.name.count > 20 || !x.name.allSatisfy({ ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "_" }) {
                p.append("Extra API “\(x.name)” needs a name of lowercase letters, digits or _.")
            } else if !names.insert(x.name).inserted {
                p.append("Two extra APIs are called “\(x.name)”.")
            }
            p += sourceProblems(x.source, label: "Extra API “\(x.name)”", primary: false)
        }
        if ext.root.kind != .container { p.append("The canvas must be a container.") }
        if ext.root.count > ExtensionShare.maxComponents { p.append("At most \(ExtensionShare.maxComponents) components.") }
        func walk(_ c: ExtComponent) {
            if !c.children.isEmpty, !c.kind.isContainer { p.append("A \(c.kind.title) can't contain other components.") }
            if !c.linkURL.isEmpty, !c.linkURL.hasPrefix("https://"), !c.linkURL.hasPrefix("{") {
                p.append("Links must start with https:// (found “\(c.linkURL.prefix(60))”).")
            }
            c.children.forEach(walk)
        }
        walk(ext.root)
        if ext.automations.count > ExtAutomation.maxPerExtension { p.append("At most \(ExtAutomation.maxPerExtension) automations.") }
        if ext.automations.contains(where: { $0.cooldownMinutes < ExtAutomation.minimumCooldown }) {
            p.append("Automation cooldowns must be at least \(ExtAutomation.minimumCooldown) minute.")
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) { p += secretProblems(obj) }
        return p
    }

    static func sourceProblems(_ s: DataSource, label: String, primary: Bool) -> [String] {
        var p: [String] = []
        if s.method != "GET" { p.append("\(label) must use GET.") }
        if !primary, s.auth != .none { p.append("\(label) uses a token; only the first API can.") }
        if s.refreshSeconds < DataSource.minimumRefresh { p.append("\(label) refreshes more often than every \(DataSource.minimumRefresh) seconds.") }
        guard let r = s.url.range(of: "://"), s.url[..<r.lowerBound].lowercased() == "https" else {
            p.append("\(label) must use an https:// address. The Store doesn't accept http, even for localhost.")
            return p
        }
        let authority = String(s.url[r.upperBound...].prefix { $0 != "/" })
        let h = host(s.url) ?? ""
        if authority.contains("{") || authority.contains("}") { p.append("\(label) can't use {templates} in its host.") }
        if authority.contains("@") { p.append("\(label) contains a user name or password.") }
        if h.isEmpty || ["localhost", "127.0.0.1", "[::1]"].contains(h) || h.hasSuffix(".local") || h.hasSuffix(".localhost") {
            p.append("\(label) must use a public host, not “\(h)”.")
        }
        if primary, s.url.contains("{") { p.append("\(label) can't use {templates} in its address.") }
        for pair in s.query + s.headers where ExtensionShare.isSensitive(pair.key) && !pair.value.isEmpty {
            p.append("\(label): “\(pair.key)” looks like a secret and must be empty.")
        }
        return p
    }

    /// Same patterns as store.py: tokens, private keys, email addresses and local paths.
    nonisolated(unsafe) private static let secretPatterns: [NSRegularExpression] = [
        #"gh[pousr]_[A-Za-z0-9]{30,}"#, #"github_pat_[A-Za-z0-9_]{40,}"#, #"\bsk-[A-Za-z0-9_-]{20,}"#,
        #"\bAKIA[0-9A-Z]{16}\b"#, #"\bxox[abprs]-[A-Za-z0-9-]{10,}"#, #"\bAIza[0-9A-Za-z_-]{35}\b"#,
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#, #"(?i)\bbearer\s+[A-Za-z0-9._~+/-]{16,}"#,
        #"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#,
        #"/Users/[^/\s]+/"#, #"/home/[^/\s]+/"#, #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func secretProblems(_ value: Any, path: String = "") -> [String] {
        switch value {
        case let d as [String: Any]:
            return d.filter { $0.key != "iconImage" }.sorted { $0.key < $1.key }.flatMap { secretProblems($0.value, path: path + "." + $0.key) }
        case let a as [Any]:
            return a.flatMap { secretProblems($0, path: path) }
        case let s as String:
            let range = NSRange(s.startIndex..., in: s)
            guard secretPatterns.contains(where: { $0.firstMatch(in: s, range: range) != nil }) else { return [] }
            return ["Something in \(path.split(separator: ".").last.map(String.init) ?? "the package") looks like a key, token, email address or file path. Remove it in the editor."]
        default:
            return []
        }
    }

    static func pngSize(_ d: Data) -> (Int, Int)? {
        let b = [UInt8](d.prefix(24))
        guard b.count == 24, b[0..<8] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], b[12..<16] == [0x49, 0x48, 0x44, 0x52] else { return nil }
        let w = b[16..<20].reduce(0) { $0 << 8 | Int($1) }, h = b[20..<24].reduce(0) { $0 << 8 | Int($1) }
        return (w, h)
    }

    // MARK: Listing checks

    static func listingProblems(_ d: Draft, name: String, catalog: StoreCatalog.Catalog?, existing: [String: Any]?) -> [String] {
        var p: [String] = []
        if !StoreCatalog.isValidID(d.id) { p.append("The Store id must be lowercase letters, digits and hyphens, at most 40 characters.") }
        let desc = d.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if desc.count < 20 || desc.count > 4000 { p.append("The description must be 20–4000 characters.") }
        let known = Set(catalog?.categories?.map(\.id) ?? [])
        if known.isEmpty { p.append("Load the Store catalog first, so categories can be checked.") }
        if d.categories.isEmpty || d.categories.count > 3 || d.categories.contains(where: { !known.isEmpty && !known.contains($0) }) {
            p.append("Choose 1–3 categories.")
        }
        if d.tags.count > 10 || Set(d.tags).count != d.tags.count || d.tags.contains(where: { $0.count > 24 || !StoreCatalog.isValidID($0) }) {
            p.append("Tags: up to 10 unique lowercase words joined by hyphens, each at most 24 characters.")
        }
        let author = d.author.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if author.isEmpty || author.count > 60 { p.append("Enter an author name of 1–60 characters.") }
        if !isGitHubLogin(d.author.github) { p.append("Enter a GitHub user name, or sign in with GitHub.") }
        guard let new = SemVer(d.version), d.version.split(separator: ".").count == 3, !d.version.contains("-"), !d.version.contains("+") else {
            p.append("The version must be MAJOR.MINOR.PATCH, like 1.0.0.")
            return p
        }
        let key = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber } }
        if let other = catalog?.extensions.first(where: { $0.id != d.id && $0.name.map(key) == key(name) }) {
            p.append("“\(name)” is already in the Store (\(other.id)). Rename your extension.")
        }
        if let existing {
            let owner = (existing["author"] as? [String: Any])?["github"] as? String ?? ""
            if owner.lowercased() != d.author.github.lowercased() {
                p.append("The id “\(d.id)” already belongs to @\(owner). Choose another id.")
            }
            let last = (existing["versions"] as? [[String: Any]])?.last?["version"] as? String
            if let last, let old = SemVer(last), !(new > old) { p.append("The version must be higher than \(last), the latest in the Store.") }
            if existing["status"] as? String == "removed" { p.append("This extension was removed from the Store.") }
        }
        return p
    }

    static func isGitHubLogin(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 39 && !s.hasPrefix("-") && s.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
    }

    // MARK: listing.json

    static func listingJSON(_ d: Draft, permissions: Permissions, sha256: String, formatVersion: Int,
                            existing: [String: Any]?, today: Date) -> Data {
        var l = existing ?? [:]
        let oldAuthor = existing?["author"] as? [String: Any]
        var author: [String: Any] = ["name": d.author.name.trimmingCharacters(in: .whitespacesAndNewlines), "github": d.author.github]
        if let url = oldAuthor?["url"] { author["url"] = url }
        // A new picture replaces author.png; without one, keep the picture already in the Store.
        if d.author.image != nil { author["image"] = "author.png" } else if let img = oldAuthor?["image"] { author["image"] = img }
        let day = { () -> String in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(identifier: "UTC")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: today)
        }()
        let notes = d.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let version: [String: Any] = ["version": d.version, "date": day,
                                      "notes": notes.isEmpty ? (existing == nil ? "First release." : "Update.") : notes,
                                      "stitchy": ["min": formatMinStitchy[formatVersion] ?? "1.3.0"], "sha256": sha256]
        l["id"] = d.id
        l["description"] = d.description.trimmingCharacters(in: .whitespacesAndNewlines)
        l["author"] = author
        l["categories"] = d.categories
        l["tags"] = d.tags
        l["status"] = existing?["status"] ?? "published"
        l["permissions"] = permissions.json
        l["screenshots"] = existing?["screenshots"] ?? [String]()
        l["versions"] = ((existing?["versions"] as? [Any]) ?? []) + [version]
        let data = (try? JSONSerialization.data(withJSONObject: l, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return data + Data("\n".utf8)
    }
}
