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

    /// Test hook: when set, the library lives here instead of Application
    /// Support. Production code never touches it.
    nonisolated(unsafe) static var directoryOverride: URL?

    static var directory: URL {
        if let override = directoryOverride {
            try? FileManager.default.createDirectory(at: override, withIntermediateDirectories: true)
            return override
        }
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
            return record(from: text, title: title, artist: artist)
        }
        return nil
    }

    /// Wraps raw file text as a record. Timestamped text rides `syncedLyrics`
    /// (parseLRC keeps it synced); plain text must ride `plainLyrics` — as a
    /// timestamp-less `syncedLyrics` it would parse to nothing and look like
    /// a missing-lyrics file.
    static func record(from text: String, title: String, artist: String) -> LyricsService.LRCRecord {
        let isSynced = !LyricsService.parseLRC(text).isEmpty
        return LyricsService.LRCRecord(
            trackName: title,
            artistName: artist,
            duration: nil,
            instrumental: nil,
            plainLyrics: isSynced ? nil : text,
            syncedLyrics: isSynced ? text : nil
        )
    }

    /// Saves `text` under the human-friendly "<title> - <artist>" name —
    /// the same name `load` checks second, so a saved file wins over every
    /// online source from the very next load. Overwrites on purpose: the
    /// export exists to correct a bad online match.
    @discardableResult
    static func save(title: String, artist: String, text: String) -> Bool {
        let name = sanitize("\(title) - \(artist)")
        guard !name.isEmpty, !text.isEmpty else { return false }
        let url = directory.appendingPathComponent(name + ".lrc")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    static func sanitize(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return name.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespaces)
    }
}
