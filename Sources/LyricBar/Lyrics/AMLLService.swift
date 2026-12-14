//
//  AMLLService.swift
//  LyricBar
//
//  Fetches word-level TTML lyrics from the AMLL TTML database
//  (api.amll.dev), the community mirror of Apple Music karaoke lyrics.
//  Search by title/artist → pick the best title match → fetch by id →
//  sanity-check the duration → hand the raw TTML to the caller.
//

import Foundation

enum AMLLService {

    private static let baseURL = "https://api.amll.dev"

    private struct Envelope<T: Decodable>: Decodable {
        let status: Int
        let data: T?
    }

    private struct SearchData: Decodable {
        let items: [SongItem]?
    }

    private struct SongItem: Decodable {
        let id: Int64?
        let musicNames: [String]?
        let artistNames: [String]?
        let lyrics: String?
    }

    /// Returns raw TTML text for the track, or nil when the database has
    /// no (well-matching) lyrics for it.
    static func fetchTTML(title: String, artist: String, duration: Double) async -> String? {
        guard !title.isEmpty else { return nil }

        var query = [URLQueryItem(name: "musicName", value: title)]
        if !artist.isEmpty {
            query.append(URLQueryItem(name: "artistName", value: artist))
        }
        query.append(contentsOf: [
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pageSize", value: "20"),
        ])
        guard let searchURL = makeURL(path: "/v1/lyrics/search", query: query),
              let (data, response) = try? await perform(searchURL),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let search = try? JSONDecoder().decode(Envelope<SearchData>.self, from: data),
              search.status == 200
        else { return nil }

        let items = search.data?.items ?? []
        let preferred = items.first {
            $0.musicNames?.contains { $0.caseInsensitiveCompare(title) == .orderedSame } == true
        } ?? items.first
        guard let candidate = preferred, let id = candidate.id else { return nil }

        guard let getURL = makeURL(path: "/v1/lyrics/get", query: [
            URLQueryItem(name: "id", value: String(id)),
        ]),
              let (getData, getResponse) = try? await perform(getURL),
              (getResponse as? HTTPURLResponse)?.statusCode == 200,
              let detail = try? JSONDecoder().decode(Envelope<SongItem>.self, from: getData),
              detail.status == 200,
              let ttml = detail.data?.lyrics, !ttml.isEmpty
        else { return nil }

        let lines = TTML.parse(ttml)
        guard let last = lines.last else { return nil }
        // Reject wildly different edits of the song (live versions etc.):
        // the TTML's final line should end near the track's duration.
        let ttmlEnd = last.words?.last?.end ?? last.time + 8
        if duration > 0, abs(ttmlEnd - duration) > 20 { return nil }
        return ttml
    }

    private static func makeURL(path: String, query: [URLQueryItem]) -> URL? {
        var components = URLComponents(string: baseURL + path)
        components?.queryItems = query
        return components?.url
    }

    private static func perform(_ url: URL) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        return try await URLSession.shared.data(for: request)
    }
}
