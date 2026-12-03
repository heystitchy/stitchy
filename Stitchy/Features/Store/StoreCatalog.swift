// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation

/// The Stitchy Store catalog (`catalog.json` in github.com/heystitchy/stitchy-store).
/// Pure data and checks: nothing here touches the network or runs package content.
/// Packages are ordinary `.stitchyext` exports and install through `ExtensionShare.importData`.
enum StoreCatalog {
    static let schemaVersion = 1
    static let catalogURL = URL(string: "https://raw.githubusercontent.com/heystitchy/stitchy-store/main/catalog.json")!
    /// Packages are only downloaded from the Store repository itself.
    static let downloadPrefix = "https://raw.githubusercontent.com/heystitchy/stitchy-store/"
    static let maxCatalogBytes = 5_000_000

    struct Catalog: Decodable, Equatable {
        var schemaVersion: Int
        var name: String?
        var repository: String?
        var categories: [Category]?
        var extensions: [Listing]
    }

    struct Category: Decodable, Equatable, Identifiable, Hashable {
        var id: String
        var name: String
    }

    struct Author: Decodable, Equatable {
        var name: String
        var github: String?
        var url: String?
    }

    struct Icon: Decodable, Equatable {
        var symbol: String?
        var image: String?
    }

    struct Compat: Decodable, Equatable {
        var min: String
        var max: String?
    }

    struct Permissions: Decodable, Equatable {
        var network: [String]
        var credentials: String
        var alerts: String
        var openLinks: Bool
        var remoteImages: Bool
    }

    struct Download: Decodable, Equatable {
        var url: String
        var sha256: String
        var size: Int
    }

    struct Version: Decodable, Equatable, Identifiable {
        var version: String
        var date: String
        var notes: String
        var stitchy: Compat?
        var id: String { version }
    }

    /// One extension. Fields are optional because a removed listing is just `{id, status, statusReason}`;
    /// `isInstallable` says whether everything needed to install is present and well formed.
    struct Listing: Decodable, Equatable, Identifiable {
        var id: String
        var status: String
        var statusReason: String?
        var name: String?
        var summary: String?
        var description: String?
        var author: Author?
        var official: Bool?
        var icon: Icon?
        var categories: [String]?
        var tags: [String]?
        var featured: Bool?
        var published: String?
        var updated: String?
        var version: String?
        var stitchy: Compat?
        var formatVersion: Int?
        var components: Int?
        var permissions: Permissions?
        var download: Download?
        var versions: [Version]?

        var title: String { name ?? id }
        var symbol: String { icon?.symbol ?? "puzzlepiece.extension.fill" }
        var isListed: Bool { status == "published" }

        var isInstallable: Bool {
            guard status != "removed", name?.isEmpty == false, let version, SemVer(version) != nil,
                  let stitchy, SemVer(stitchy.min) != nil, permissions != nil, let download else { return false }
            return StoreCatalog.isValid(download)
        }
    }

    enum Failure: Error, Equatable {
        case invalid, newerSchema, tooLarge, http(Int), network(String)
        case unavailable, sizeMismatch, checksumMismatch, incompatible(String), rejected(String)

        var message: String {
            switch self {
            case .invalid: "The Store catalog couldn't be read."
            case .newerSchema: "The Store needs a newer version of Stitchy."
            case .tooLarge: "The download is larger than expected."
            case .http(let code): "The Store answered \(code)."
            case .network(let m): m
            case .unavailable: "This extension isn't available to install."
            case .sizeMismatch: "The download doesn't match the Store's size. Nothing was installed."
            case .checksumMismatch: "The download doesn't match the Store's checksum. Nothing was installed."
            case .incompatible(let m): m
            case .rejected(let m): m
            }
        }
    }

    // MARK: Parsing

    /// Decodes and checks a catalog. Listings with a malformed id are dropped; unknown fields are ignored.
    static func parse(_ data: Data) throws -> Catalog {
        guard data.count <= maxCatalogBytes else { throw Failure.tooLarge }
        guard let schema = try? JSONDecoder().decode(Schema.self, from: data) else { throw Failure.invalid }
        guard schema.schemaVersion <= schemaVersion else { throw Failure.newerSchema }
        guard var catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { throw Failure.invalid }
        var seen = Set<String>()
        catalog.extensions = catalog.extensions.filter { isValidID($0.id) && seen.insert($0.id).inserted }
        return catalog
    }

    private struct Schema: Decodable { var schemaVersion: Int }

    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 40 && id.allSatisfy { ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "-" }
            && !id.hasPrefix("-") && !id.hasSuffix("-")
    }

    static func isValid(_ d: Download) -> Bool {
        d.url.hasPrefix(downloadPrefix) && URL(string: d.url) != nil && !d.url.contains("..")
            && d.size > 0 && d.size <= ExtensionShare.maxImportBytes
            && d.sha256.count == 64 && d.sha256.allSatisfy(\.isHexDigit)
    }

    // MARK: Integrity

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The downloaded bytes must match the catalog's size and SHA-256 exactly.
    static func verify(_ data: Data, against d: Download) throws {
        guard data.count == d.size else { throw Failure.sizeMismatch }
        guard sha256(data) == d.sha256.lowercased() else { throw Failure.checksumMismatch }
    }

    // MARK: Compatibility

    enum Compatibility: Equatable {
        case compatible
        case needsNewerStitchy(String)
        case tooNewStitchy(String)

        var isCompatible: Bool { self == .compatible }

        var message: String? {
            switch self {
            case .compatible: nil
            case .needsNewerStitchy(let v): "Needs Stitchy \(v) or later."
            case .tooNewStitchy(let v): "Works with Stitchy up to \(v) only."
            }
        }
    }

    static func compatibility(of l: Listing, appVersion: String) -> Compatibility {
        let app = SemVer(appVersion) ?? SemVer(0, 0, 0)
        if let fmt = l.formatVersion, fmt > StitchyExtension.formatVersion {
            return .needsNewerStitchy(l.stitchy?.min ?? "a newer version")
        }
        if let min = l.stitchy?.min, let v = SemVer(min), app < v { return .needsNewerStitchy(min) }
        if let max = l.stitchy?.max, let v = SemVer(max), app > v { return .tooNewStitchy(max) }
        return .compatible
    }

    /// The running app's version (CFBundleShortVersionString).
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }
}

/// MAJOR.MINOR.PATCH. Pre-release and build suffixes ("1.3.0-nightly+abc") are ignored.
struct SemVer: Comparable, Equatable {
    let parts: [Int]

    init(_ major: Int, _ minor: Int, _ patch: Int) { parts = [major, minor, patch] }

    init?(_ s: String) {
        let core = s.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? ""
        let p = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard p.count == 3, p.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        parts = p.map { $0! }
    }

    static func < (a: SemVer, b: SemVer) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}
