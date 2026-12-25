// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// About an artist, for the lock screen's artist page. Only the artist's name is sent:
/// to Wikipedia (bio and photo) and Apple's public iTunes Search API (top songs, albums).
struct ArtistInfo: Equatable, Sendable {
    struct Song: Equatable, Sendable { let title: String; let album: String; let artwork: URL? }
    struct Album: Equatable, Sendable { let title: String; let artwork: URL? }
    var bio: String?
    var photo: URL?
    var songs: [Song] = []
    var albums: [Album] = []

    @MainActor private static var cache: [String: ArtistInfo] = [:]

    @MainActor static func load(artist: String) async -> ArtistInfo? {
        if let hit = cache[artist] { return hit }
        async let wiki = wikipedia(artist)
        async let music = itunes(artist)
        let (w, m) = await (wiki, music)
        var info = ArtistInfo(bio: w?.bio, photo: w?.photo, songs: m?.songs ?? [], albums: m?.albums ?? [])
        if info.photo == nil { info.photo = info.albums.first?.artwork }
        guard info.bio != nil || !info.songs.isEmpty || !info.albums.isEmpty else { return nil }
        cache[artist] = info
        return info
    }

    // MARK: Wikipedia

    nonisolated static func wikipedia(_ artist: String) async -> (bio: String, photo: URL?)? {
        // Search first ("<name> musician"), so a band named like a common word finds the band.
        var search = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        search.queryItems = [.init(name: "action", value: "query"), .init(name: "list", value: "search"),
                             .init(name: "srsearch", value: "\(artist) musician"), .init(name: "srlimit", value: "1"),
                             .init(name: "format", value: "json")]
        guard let url = search.url, let data = try? await fetch(url), let title = parseSearchTitle(data),
              let summaryURL = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/"
                                   + (title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")),
              let summary = try? await fetch(summaryURL) else { return nil }
        return parseSummary(summary)
    }

    nonisolated static func parseSearchTitle(_ data: Data) -> String? {
        struct R: Decodable { struct Q: Decodable { struct Hit: Decodable { let title: String }; let search: [Hit] }; let query: Q }
        return (try? JSONDecoder().decode(R.self, from: data))?.query.search.first?.title
    }

    nonisolated static func parseSummary(_ data: Data) -> (bio: String, photo: URL?)? {
        struct Img: Decodable { let source: String }
        struct S: Decodable { let type: String?; let extract: String?; let thumbnail: Img?; let originalimage: Img? }
        guard let s = try? JSONDecoder().decode(S.self, from: data), s.type != "disambiguation",
              let bio = s.extract, !bio.isEmpty else { return nil }
        return (bio, (s.thumbnail ?? s.originalimage).flatMap { URL(string: $0.source) })
    }

    // MARK: iTunes Search

    nonisolated static func itunes(_ artist: String) async -> (songs: [Song], albums: [Album])? {
        func url(_ entity: String) -> URL? {
            var c = URLComponents(string: "https://itunes.apple.com/search")!
            c.queryItems = [.init(name: "term", value: artist), .init(name: "entity", value: entity),
                            .init(name: "attribute", value: "artistTerm"), .init(name: "limit", value: "12")]
            return c.url
        }
        guard let songsURL = url("song"), let albumsURL = url("album") else { return nil }
        async let s = try? fetch(songsURL)
        async let a = try? fetch(albumsURL)
        let (songData, albumData) = await (s, a)
        let songs = songData.map { parseSongs($0, artist: artist) } ?? []
        let albums = albumData.map { parseAlbums($0, artist: artist) } ?? []
        return (songs, albums)
    }

    private struct Results: Decodable {
        struct R: Decodable { let trackName: String?; let collectionName: String?; let artistName: String?; let artworkUrl100: String? }
        let results: [R]
    }

    /// Apple's 100 px artwork URL, asked for at 300 px.
    nonisolated static func artwork(_ s: String?) -> URL? {
        s.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "300x300bb")) }
    }

    nonisolated static func parseSongs(_ data: Data, artist: String) -> [Song] {
        guard let r = try? JSONDecoder().decode(Results.self, from: data) else { return [] }
        var seen = Set<String>()
        return r.results.filter { $0.artistName?.localizedCaseInsensitiveContains(artist) ?? false }.compactMap { x in
            guard let t = x.trackName, seen.insert(t.lowercased()).inserted else { return nil }
            return Song(title: t, album: x.collectionName ?? "", artwork: artwork(x.artworkUrl100))
        }
    }

    nonisolated static func parseAlbums(_ data: Data, artist: String) -> [Album] {
        guard let r = try? JSONDecoder().decode(Results.self, from: data) else { return [] }
        var seen = Set<String>()
        return r.results.filter { $0.artistName?.localizedCaseInsensitiveContains(artist) ?? false }.compactMap { x in
            guard let t = x.collectionName, seen.insert(t.lowercased()).inserted else { return nil }
            return Album(title: t, artwork: artwork(x.artworkUrl100))
        }
    }

    private nonisolated static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Stitchy", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
