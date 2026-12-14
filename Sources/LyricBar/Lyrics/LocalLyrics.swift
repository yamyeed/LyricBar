//
//  LocalLyrics.swift
//  LyricBar
//
//  Local lyrics library: ~/Library/Application Support/LyricBar/Lyrics/
//  A user-provided .lrc there wins over every online source — the way to
//  permanently fix a bad match. Files may be named by persistent ID,
//  "<title> - <artist>" or just "<title>".
//

import Foundation

enum LocalLyrics {

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let dir = base.appendingPathComponent("LyricBar/Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func load(title: String, artist: String, cacheKey: String) -> LyricsService.LRCRecord? {
        let candidates = [
            sanitize(cacheKey),
            sanitize("\(title) - \(artist)"),
            sanitize(title),
        ].filter { !$0.isEmpty }

        for candidate in candidates {
            let url = directory.appendingPathComponent(candidate + ".lrc")
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  !text.isEmpty
            else { continue }
            return LyricsService.LRCRecord(
                trackName: title,
                artistName: artist,
                duration: nil,
                instrumental: nil,
                plainLyrics: nil,
                syncedLyrics: text
            )
        }
        return nil
    }

    static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return name.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespaces)
    }
}
