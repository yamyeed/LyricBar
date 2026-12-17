//
//  Lyrics.swift
//  LyricBar
//
//  Synced lyrics from LRCLIB (lrclib.net) — a free, keyless lyrics API.
//  Only track title / artist / album / duration ever leave the machine.
//

import Foundation

// MARK: - Model

struct LyricLine: Equatable, Identifiable {
    let id: Int
    let time: Double
    let text: String
    /// Word-level karaoke timing (TTML sources only).
    var words: [WordTiming]? = nil
}

// MARK: - Controller

final class LyricsController: ObservableObject {

    enum State: Equatable {
        case idle
        case loading
        case synced([LyricLine])
        case plain([String])
        case instrumental
        case unavailable
    }

    @Published private(set) var state: State = .idle

    /// Per-track offset in seconds. Positive = lyrics appear later than
    /// they're sung; negative = earlier. Persisted per persistent ID.
    @Published private(set) var offset: TimeInterval = 0

    /// Which alternate match is showing: 0 = automatic best match, N = the
    /// Nth LRCLIB candidate (a wrong cover/live edit can be stepped past).
    /// Session-scoped — a new track (or app launch) resets to 0; the
    /// permanent fix for a bad song is a local .lrc.
    @Published private(set) var variant = 0

    private var timelineMemo = LyricTimelineMemo()

    /// The banner timeline for the current state — rebuilt only when the
    /// state or duration actually changes, not on every playback tick.
    func timeline(duration: Double) -> LyricTimeline {
        timelineMemo.timeline(for: state, duration: duration)
    }

    private var loadedForID: String?
    /// The request the current lyrics were loaded with. Rebuilt on every
    /// load; `PlayerStore` compares its duration against live snapshots to
    /// catch a mixed AppleScript row that froze the previous track's
    /// duration into the lookup.
    private(set) var loadedRequest: LyricsRequest?
    private var currentTask: Task<Void, Never>?

    func trackDidChange(for snapshot: MusicSnapshot, loadNow: Bool) {
        LyricsService.debugLog("trackDidChange pid=\(snapshot.persistentID) title=\(snapshot.title) dur=\(snapshot.duration) loadNow=\(loadNow)")
        currentTask?.cancel()
        loadedForID = nil
        offset = Self.loadOffset(for: snapshot.persistentID)
        variant = 0
        state = .idle
        if loadNow {
            ensureLoaded(for: snapshot)
        }
    }

    func ensureLoaded(for snapshot: MusicSnapshot) {
        LyricsService.debugLog("ensureLoaded pid=\(snapshot.persistentID) loadedForID=\(loadedForID ?? "nil")")
        guard snapshot.hasTrack else {
            state = .unavailable
            return
        }
        guard loadedForID != snapshot.persistentID else { return }

        loadedForID = snapshot.persistentID
        state = .loading
        currentTask?.cancel()

        let request = LyricsRequest(
            title: snapshot.title,
            artist: snapshot.artist,
            album: snapshot.album,
            duration: snapshot.duration,
            cacheKey: snapshot.persistentID
        )
        loadedRequest = request
        let expectedID = snapshot.persistentID
        let wantedVariant = variant

        currentTask = Task { [weak self] in
            let result = await LyricsService.fetch(request, variant: wantedVariant)
            LyricsService.debugLog("task done result=\(LyricsService.describe(result)) expected=\(expectedID)")
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.loadedForID == expectedID else {
                    LyricsService.debugLog("task DROPPED loadedForID=\(self?.loadedForID ?? "nil") expected=\(expectedID)")
                    return
                }
                self.state = result
                LyricsService.debugLog("state set → \(result)")
            }
        }
    }

    // MARK: - Alternate matches

    /// Shows the next LRCLIB candidate instead of the automatic best match.
    func nextVariant(for snapshot: MusicSnapshot) {
        guard snapshot.hasTrack else { return }
        variant += 1
        reload(for: snapshot)
    }

    /// Back to the automatic best match.
    func resetVariant(for snapshot: MusicSnapshot) {
        guard variant != 0 else { return }
        variant = 0
        reload(for: snapshot)
    }

    /// Re-runs the current lookup without requiring a track change. Useful
    /// after a transient network failure or after adding a local .lrc file.
    func retry(for snapshot: MusicSnapshot) {
        guard snapshot.hasTrack else { return }
        reload(for: snapshot)
    }

    // MARK: - Export

    /// True when the current state carries lyrics worth exporting.
    var canExportLyrics: Bool {
        switch state {
        case .synced, .plain: return true
        default: return false
        }
    }

    /// Writes the currently displayed lyrics into the local library under
    /// "<title> - <artist>.lrc". From the next load the local file wins
    /// over every online source — the permanent fix after 换一版歌词 found
    /// the right match. Synced lines export as line-level LRC (word timing
    /// does not round-trip); plain text exports as-is.
    @discardableResult
    func exportCurrentLyrics(for snapshot: MusicSnapshot) -> Bool {
        guard snapshot.hasTrack, canExportLyrics else { return false }
        let text: String
        switch state {
        case .synced(let lines):
            text = LyricsService.lrcString(from: lines)
        case .plain(let lines):
            text = lines.joined(separator: "\n")
        default:
            return false
        }
        guard LocalLyrics.save(title: snapshot.title, artist: snapshot.artist, text: text) else {
            return false
        }
        // Reload from the top so the fresh local file is what's showing
        // (and the variant counter resets — the match is now permanent).
        variant = 0
        reload(for: snapshot)
        return true
    }

    private func reload(for snapshot: MusicSnapshot) {
        loadedForID = nil
        ensureLoaded(for: snapshot)
    }

    // MARK: - Per-track offset

    func adjustOffset(by delta: TimeInterval) {
        offset += delta
        guard let id = loadedForID, !id.isEmpty else { return }
        Self.saveOffset(offset, for: id)
    }

    func resetOffset() {
        offset = 0
        guard let id = loadedForID, !id.isEmpty else { return }
        Self.saveOffset(0, for: id)
    }

    private static func loadOffset(for id: String) -> TimeInterval {
        let dict = UserDefaults.standard.dictionary(forKey: "lyricOffsets") as? [String: Double] ?? [:]
        return dict[id] ?? 0
    }

    private static func saveOffset(_ value: TimeInterval, for id: String) {
        guard !id.isEmpty else { return }
        var dict = UserDefaults.standard.dictionary(forKey: "lyricOffsets") as? [String: Double] ?? [:]
        dict[id] = value
        UserDefaults.standard.set(dict, forKey: "lyricOffsets")
    }
}

// MARK: - Service

struct LyricsRequest {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let cacheKey: String
}

enum LyricsService {

    struct LRCRecord: Codable {
        var trackName: String?
        var artistName: String?
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?
        var ttmlLyrics: String?
    }

    private static let userAgent = "LyricBar/0.1 (macOS)"

    static func fetch(_ request: LyricsRequest, variant: Int = 0) async -> LyricsController.State {
        Self.debugLog("fetch begin title=\(request.title) dur=\(request.duration) variant=\(variant) key=\(request.cacheKey)")
        // Variant 0: the automatic match — local library, cache, AMLL
        // TTML, then LRCLIB exact + search.
        if variant <= 0 {
            // 0. Local library — user-provided LRC wins over every online
            // source (and over the disk cache, so edits show up right away).
            if let local = LocalLyrics.load(title: request.title, artist: request.artist, cacheKey: request.cacheKey) {
                Self.debugLog("local hit")
                return interpret(local)
            }

            // 1. Disk cache
            // Only when the entry still describes this track: a mixed
            // AppleScript row during a track switch can write the previous
            // track's record under this pid, and trusting it would block
            // every later self-heal (even retry).
            if let cached = DiskCache.read(key: request.cacheKey),
               cachedRecordMatches(cached, request: request) {
                Self.debugLog("cache hit synced=\(cached.syncedLyrics?.isEmpty == false) dur=\(cached.duration ?? -1)")
                // Cache hits go through the same demotion rule as fresh
                // results — a gate-passing record can still sit right at
                // the tolerance edge.
                return interpret(demoteMismatchedEdit(cached, duration: request.duration))
            }
            Self.debugLog("cache miss/bypass")

            // 2. AMLL TTML database — word-level karaoke timing.
            if let ttml = await AMLLService.fetchTTML(title: request.title, artist: request.artist, duration: request.duration) {
                let record = LRCRecord(
                    trackName: request.title,
                    artistName: request.artist,
                    duration: request.duration,
                    instrumental: nil,
                    plainLyrics: nil,
                    syncedLyrics: nil,
                    ttmlLyrics: ttml
                )
                DiskCache.write(record, key: request.cacheKey)
                return interpret(record)
            }

            // 3+4. LRCLIB — the exact-metadata match and every query pool
            // MERGE into one candidate list, ranked and demoted together.
            // Returning tier-by-tier let a plain exact-metadata record
            // shadow a synced match found only by the wider search.
            var pool = await searchAllCandidates(request)
            if let exact = await getExact(request) {
                pool.insert(exact, at: 0)
            }
            let ranked = rankCandidates(dedupeRecords(pool), duration: request.duration)
            if let best = ranked.first {
                Self.debugLog("search picked=\(best.trackName ?? "?") dur=\(best.duration ?? -1) synced=\(best.syncedLyrics?.isEmpty == false) pool=\(pool.count) reqDur=\(request.duration)")
                let picked = demoteMismatchedEdit(best, duration: request.duration)
                // 注意：不归一 duration。归一会让宽松层捞到的同题异曲
                // （如 紙星星 278s vs 郁可唯 220s）以"看似有效"的时长
                // 粘在缓存里；保留真实时长让门禁拒收、下次播放重查。
                DiskCache.write(picked, key: request.cacheKey)
                return interpret(picked)
            }
            Self.debugLog("search empty reqDur=\(request.duration)")

            return .unavailable
        }

        // Variant N: an alternate match, straight from the LRCLIB search
        // list — bypasses local files, the disk cache and AMLL so a wrong
        // auto-match can always be stepped past. Never written to the
        // cache, so the automatic match stays untouched for next time.
        let ranked = rankCandidates(await searchAllCandidates(request), duration: request.duration)
        guard !ranked.isEmpty else { return .unavailable }
        let picked = demoteMismatchedEdit(ranked[variant % ranked.count], duration: request.duration)
        return interpret(picked)
    }

    /// Internal (not private) so tests can pin the record → state mapping.
    static func interpret(_ record: LRCRecord) -> LyricsController.State {
        if let ttml = record.ttmlLyrics, !ttml.isEmpty {
            let lines = TTML.parse(ttml)
            if !lines.isEmpty { return .synced(lines) }
        }
        if record.instrumental == true {
            return .instrumental
        }
        if let synced = record.syncedLyrics, !synced.isEmpty {
            let lines = parseLRC(synced)
            if !lines.isEmpty { return .synced(lines) }
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            let lines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.contains(where: { !$0.isEmpty }) { return .plain(lines) }
        }
        return .unavailable
    }

    // MARK: Endpoints

    private static func getExact(_ request: LyricsRequest) async -> LRCRecord? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: request.title),
            URLQueryItem(name: "artist_name", value: request.artist),
            URLQueryItem(name: "album_name", value: request.album),
            URLQueryItem(name: "duration", value: String(Int(request.duration.rounded())))
        ]
        guard let url = components.url,
              let (data, response) = try? await perform(url),
              response.statusCode == 200,
              let record = try? JSONDecoder().decode(LRCRecord.self, from: data)
        else { return nil }
        return record
    }

    /// Runs every query in the variant matrix and MERGES the pools before
    /// ranking. Picking the first non-empty pool instead lets an
    /// artist-locked Simplified pool (whose only synced record is a
    /// different edit, demoted to an estimate) shadow a Traditional pool
    /// holding an exact-duration synced match for the same song — observed
    /// on 刻不容缓: the Simplified pool demoted its 245.65s live sync while
    /// a 256s synced match sat in the Traditional pool.
    private static func searchAllCandidates(_ request: LyricsRequest) async -> [LRCRecord] {
        // Covers and Chinese-script mismatch are the two recurring ways a
        // perfectly indexed song hides from an exact query: LRCLIB indexes
        // the shorter title (strip Apple Music suffixes), often under
        // Traditional characters (愛一個人), frequently under the ORIGINAL
        // performer for covers — so after the title×artist-script matrix
        // fails, retry title-only and let duration ranking decide.
        var collected: [LRCRecord] = []
        let widenDeadline = Date().addingTimeInterval(12)
        for query in searchQueryVariants(for: request) {
            if !collected.isEmpty, Date() > widenDeadline { break }
            let records = await searchRecords(trackName: query.title, artistName: query.artist)
            guard !records.isEmpty else { continue }
            // 同名异曲高发（紙星星 278s vs 郁可唯 220s，且 LRCLIB 的歌手
            // 模糊匹配会把它配给错误的歌手层）——所有搜索池统一过
            // 可信度门槛：时长接近或歌手重叠。getExact 不经过此层
            //（服务端按专辑+时长精确匹配，自带保障）。
            collected.append(contentsOf: records.filter {
                relaxedRecordRelevant($0, request: request)
            })
            // An almost exact-duration synced match cannot be beaten by a
            // wider net — stop widening as soon as one shows up.
            if hasTightSyncedMatch(collected, duration: request.duration) { break }
        }
        return dedupeRecords(collected)
    }

    /// 跨歌手宽松层的可信度门槛：时长接近（max(10s, 10%)）或歌手名
    /// 简繁折叠后重叠。同名异曲（时长差 58s 且歌手不同）必须拒收，
    /// 否则错歌的文本会以"唯一记录"身份直接胜出。
    static func relaxedRecordRelevant(_ record: LRCRecord, request: LyricsRequest) -> Bool {
        if let duration = record.duration, request.duration > 0,
           abs(duration - request.duration) <= max(10, request.duration * 0.1) {
            return true
        }
        guard let artist = record.artistName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !artist.isEmpty else { return false }
        return nameCompatible(artist, request.artist)
    }

    /// True when the pool contains synced lyrics whose duration is within
    /// the demotion tolerance of the track — a match worth stopping for.
    static func hasTightSyncedMatch(_ records: [LRCRecord], duration: Double) -> Bool {
        records.contains { record in
            record.syncedLyrics?.isEmpty == false
                && abs((record.duration ?? 0) - duration) <= 4
        }
    }

    /// Distinct records only — the same LRCLIB entry often shows up under
    /// several query spellings.
    static func dedupeRecords(_ records: [LRCRecord]) -> [LRCRecord] {
        var seen = Set<String>()
        return records.filter { record in
            let kind = record.ttmlLyrics?.isEmpty == false ? "T" : (record.syncedLyrics?.isEmpty == false ? "S" : "P")
            return seen.insert("\(record.trackName ?? "")|\(record.artistName ?? "")|\(record.duration ?? 0)|\(kind)").inserted
        }
    }

    /// The ordered query matrix: title variants × artist scripts, then the
    /// same titles artist-less (cover fallback).
    static func searchQueryVariants(for request: LyricsRequest) -> [(title: String, artist: String?)] {
        let titles = searchTitleCandidates(for: request.title)
        let artists = scriptVariants(of: request.artist)
        var queries: [(title: String, artist: String?)] = []
        var seen = Set<String>()
        func push(_ title: String, _ artist: String?) {
            let key = "\(title)\u{1}\(artist ?? "*")"
            if seen.insert(key).inserted { queries.append((title, artist)) }
        }
        for title in titles {
            for artist in artists { push(title, artist) }
        }
        for title in titles { push(title, nil) }
        return queries
    }

    private static func searchRecords(trackName: String, artistName: String?) async -> [LRCRecord] {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        var queryItems = [URLQueryItem(name: "track_name", value: trackName)]
        if let artistName, !artistName.isEmpty {
            queryItems.append(URLQueryItem(name: "artist_name", value: artistName))
        }
        components.queryItems = queryItems
        guard let url = components.url,
              let (data, response) = try? await perform(url),
              response.statusCode == 200,
              let records = try? JSONDecoder().decode([LRCRecord].self, from: data)
        else { return [] }
        return records
    }

    /// Full title first, then progressively shorter fallbacks such as
    /// "Song (Live) [Remaster]" → "Song (Live)" → "Song". Keeping this
    /// ordered preserves exact matches while covering Apple Music suffixes.
    static func searchTitleVariants(for title: String) -> [String] {
        let full = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !full.isEmpty else { return [] }

        let openingForClosing: [Character: Character] = [
            ")": "(", "）": "（", "]": "[", "】": "【"
        ]
        var variants = [full]
        var current = full

        while let closing = current.last, let opening = openingForClosing[closing] {
            var depth = 0
            var groupStart: String.Index?
            for index in current.indices.reversed() {
                if current[index] == closing {
                    depth += 1
                } else if current[index] == opening {
                    depth -= 1
                    if depth == 0 {
                        groupStart = index
                        break
                    }
                }
            }
            guard let groupStart else { break }
            let shortened = current[..<groupStart].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !shortened.isEmpty, shortened != current else { break }
            variants.append(shortened)
            current = shortened
        }
        return variants
    }

    /// Every string worth querying: the bracket-stripped variants, each in
    /// both Chinese scripts. LRCLIB indexes many Chinese entries only under
    /// Traditional characters (达尔文 → 達爾文), so a Simplified-only query
    /// misses them entirely — and Apple Music hands out Simplified titles.
    static func searchTitleCandidates(for title: String) -> [String] {
        var candidates: [String] = []
        for base in searchTitleVariants(for: title) {
            for candidate in scriptVariants(of: base) where !candidates.contains(candidate) {
                candidates.append(candidate)
            }
        }
        return candidates
    }

    /// The title in the other Chinese script (Simplified ↔ Traditional),
    /// when the transform actually changes something. ICU's
    /// "Traditional-Simplified" transliterator with `reverse` covers both
    /// directions.
    static func scriptVariants(of title: String) -> [String] {
        var variants = [title]
        if let simplified = title.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false),
           simplified != title, !variants.contains(simplified) {
            variants.append(simplified)
        }
        if let traditional = title.applyingTransform(StringTransform("Traditional-Simplified"), reverse: true),
           traditional != title, !variants.contains(traditional) {
            variants.append(traditional)
        }
        return variants
    }

    /// Orders LRCLIB candidates the way the automatic match picks them:
    /// synced lyrics first, then by duration proximity to the track.
    static func rankCandidates(_ records: [LRCRecord], duration: Double) -> [LRCRecord] {
        records.sorted { a, b in
            let aSynced = (a.syncedLyrics?.isEmpty == false) ? 0 : 1
            let bSynced = (b.syncedLyrics?.isEmpty == false) ? 0 : 1
            if aSynced != bSynced { return aSynced < bSynced }
            return abs((a.duration ?? 0) - duration) < abs((b.duration ?? 0) - duration)
        }
    }

    /// A synced lyric whose duration is off by more than 4 seconds is
    /// almost certainly a different edit of the song (radio edit, live,
    /// remaster) — keep the words, drop the sync.
    static func demoteMismatchedEdit(_ record: LRCRecord, duration: Double) -> LRCRecord {
        var demoted = record
        if demoted.syncedLyrics?.isEmpty == false,
           abs((demoted.duration ?? 0) - duration) > 4 {
            demoted.syncedLyrics = nil
        }
        return demoted
    }

    /// A cached record is trustworthy when its own metadata still
    /// describes the requested track. Name decides (compared in both
    /// scripts) — but a sync-less record whose duration is off by more
    /// than the demotion tolerance is a "best available at the time"
    /// demotion: the search may now find a true match, so it must not
    /// block. Records without a name fall back to the duration tolerance
    /// AMLL uses.
    /// 两个名字在简繁折叠后互相包含（完全匹配的宽容版）。
    static func nameCompatible(_ lhs: String, _ rhs: String) -> Bool {
        func normalized(_ value: String) -> String {
            (value.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? value)
                .lowercased()
        }
        let a = normalized(lhs.trimmingCharacters(in: .whitespacesAndNewlines))
        let b = normalized(rhs.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a.contains(b) || b.contains(a)
    }

    static func cachedRecordMatches(_ cached: LRCRecord, request: LyricsRequest) -> Bool {
        if let name = cached.trackName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let recordName = name
            let requestedTitle = request.title
            guard nameCompatible(recordName, requestedTitle) else { return false }
            // Sync-grade entries are trusted only within their own
            // acceptance tolerance — a cached synced record whose duration
            // no longer matches the track would otherwise stick forever
            // and defeat the revalidation self-heal.
            let durationGap = abs((cached.duration ?? request.duration) - request.duration)
            if cached.ttmlLyrics?.isEmpty == false { return durationGap <= 20 }
            if cached.syncedLyrics?.isEmpty == false { return durationGap <= 4 }
            return abs((cached.duration ?? request.duration) - request.duration) <= 4
        }
        return abs((cached.duration ?? request.duration) - request.duration) <= 20
    }

    /// Compact description for tracing (never the full line arrays).
    static func describe(_ state: LyricsController.State) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .synced(let lines): return "synced(\(lines.count))"
        case .plain(let lines): return "plain(\(lines.count))"
        case .instrumental: return "instrumental"
        case .unavailable: return "unavailable"
        }
    }

    /// Lightweight pipeline tracing for diagnosing lookup issues. Bounded
    /// at 512 KB (/tmp/lyricbar_lookup.log); safe to keep enabled.
    static func debugLog(_ line: String) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let url = URL(fileURLWithPath: "/tmp/lyricbar_lookup.log")
        if let existing = try? Data(contentsOf: url), existing.count > 512 * 1024 {
            try? Data("[\(stamp)] log rotated (512 KB cap)\n".utf8).write(to: url)
        }
        let stamped = "[\(stamp)] \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            handle.write(stamped.data(using: .utf8)!)
        } else {
            try? stamped.data(using: .utf8)?.write(to: url)
        }
    }

    /// True when the request that produced the current lyrics no longer
    /// describes this snapshot: a mixed AppleScript row can freeze the
    /// previous track's duration into the lookup, and Music itself may
    /// correct metadata after the first poll. Duration drives proximity
    /// ranking and demotion; title/artist/album feed the search — any
    /// drift means the match was built on different inputs and must
    /// re-run.
    static func needsRequestRefresh(loadedRequest: LyricsRequest?, snapshot: MusicSnapshot) -> Bool {
        guard let loadedRequest else { return false }
        guard loadedRequest.cacheKey == snapshot.persistentID else { return false }
        guard snapshot.duration > 0 else { return false }
        if abs(loadedRequest.duration - snapshot.duration) > 1.5 { return true }
        func trimmed(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed(loadedRequest.title) != trimmed(snapshot.title)
            || trimmed(loadedRequest.artist) != trimmed(snapshot.artist)
            || trimmed(loadedRequest.album) != trimmed(snapshot.album)
    }

    private static func perform(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    // MARK: LRC serialization

    /// Renders synced lines back to standard `[mm:ss.xx] line` LRC text —
    /// the format a local-library `.lrc` file expects. Word-level karaoke
    /// timing does not round-trip; the export is line-level.
    static func lrcString(from lines: [LyricLine]) -> String {
        lines.map { line -> String in
            let t = max(0, line.time)
            let minutes = Int(t) / 60
            let seconds = Int(t) % 60
            let centiseconds = Int(((t - floor(t)) * 100).rounded())
            return String(format: "[%02d:%02d.%02d]%@", minutes, seconds, centiseconds, line.text)
        }
        .joined(separator: "\n")
    }

    // MARK: LRC parsing

    /// Parses "[mm:ss.xx] line" (multiple timestamps per line supported).
    static func parseLRC(_ text: String) -> [LyricLine] {
        guard let regex = try? NSRegularExpression(
            pattern: "\\[(\\d{1,2}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"
        ) else { return [] }

        var entries: [(Double, String)] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let ns = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }

            let lastRange = matches[matches.count - 1].range
            let content = ns.substring(from: lastRange.location + lastRange.length)
                .trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { continue }

            for match in matches {
                let minutes = Double(ns.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(ns.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fracString = ns.substring(with: match.range(at: 3))
                    if let value = Double(fracString) {
                        fraction = value / pow(10, Double(fracString.count))
                    }
                }
                entries.append((minutes * 60 + seconds + fraction, content))
            }
        }

        entries.sort { $0.0 < $1.0 }
        return entries.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}

// MARK: - Disk cache

private enum DiskCache {

    private static var directory: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let dir = base.appendingPathComponent("LyricBar/Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func fileURL(for key: String) -> URL? {
        let safe = key.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "_", options: .regularExpression)
        guard !safe.isEmpty else { return nil }
        return directory?.appendingPathComponent(safe + ".json")
    }

    static func read(key: String) -> LyricsService.LRCRecord? {
        guard let url = fileURL(for: key),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(LyricsService.LRCRecord.self, from: data)
    }

    static func write(_ record: LyricsService.LRCRecord, key: String) {
        guard let url = fileURL(for: key),
              let data = try? JSONEncoder().encode(record)
        else { return }
        try? data.write(to: url, options: .atomic)
    }
}
