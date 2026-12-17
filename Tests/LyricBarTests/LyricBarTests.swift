//
//  LyricBarTests.swift
//  LyricBar
//
//  Headless checks for the pure lyric logic: TTML word-timing parsing,
//  timeline lookup, LRC timestamps and path sanitizing.
//

import XCTest
@testable import LyricBar

final class LyricBarTests: XCTestCase {

    // MARK: - TTML

    private static let fixture = """
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
      <body><div>
        <p begin="00:10.000" end="00:14.000"><span begin="00:10.000" end="00:11.500">Hello </span><span begin="00:11.500" end="00:13.000">world</span></p>
        <p begin="00:15.000" end="00:18.000" ttm:role="x-translation"><span begin="00:15.000" end="00:18.000">你好世界</span></p>
        <p begin="00:15.000" end="00:18.000"><span begin="00:15.000" end="00:16.000">Hi </span><span ttm:role="x-bg"><span begin="00:16.000" end="00:17.000">(bg vocal)</span></span></p>
      </div></body>
    </tt>
    """

    func testParseTTMLWordTiming() {
        let lines = TTML.parse(Self.fixture)
        XCTAssertEqual(lines.count, 2, "x-translation line must be skipped")

        XCTAssertEqual(lines[0].time, 10.0, accuracy: 0.001)
        XCTAssertEqual(lines[0].text, "Hello world")
        XCTAssertEqual(lines[0].words?.count, 2)
        XCTAssertEqual(lines[0].words?[0].text, "Hello ")
        XCTAssertEqual(lines[0].words?[0].start ?? 0, 10.0, accuracy: 0.001)
        XCTAssertEqual(lines[0].words?[1].end ?? 0, 13.0, accuracy: 0.001)

        XCTAssertEqual(lines[1].text, "Hi", "background vocals must be skipped")
        XCTAssertEqual(lines[1].words, nil, "single-word lines fall back to line-level display")
    }

    func testParseRealWorldAMLLTTML() {
        // Real shape from the AMLL TTML database (晴天 — per-character spans).
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"><body dur="04:25.541"><div xmlns="" begin="00:29.231" end="04:25.541"><p begin="00:29.231" end="00:32.723" ttm:agent="v1" itunes:key="L1"><span begin="00:29.231" end="00:29.692">故</span><span begin="00:29.692" end="00:30.057">事</span><span begin="00:30.057" end="00:30.472">的</span><span begin="00:30.472" end="00:31.329">小</span><span begin="00:31.329" end="00:31.799">黄</span><span begin="00:31.799" end="00:32.723">花</span></p></div></body></tt>
        """
        let lines = TTML.parse(ttml)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].time, 29.231, accuracy: 0.001)
        XCTAssertEqual(lines[0].text, "故事的小黄花")
        XCTAssertEqual(lines[0].words?.count, 6)
        XCTAssertEqual(lines[0].words?.first?.text, "故")
        XCTAssertEqual(lines[0].words?.last?.end ?? 0, 32.723, accuracy: 0.001)
    }

    func testTTMLTimeParsing() {
        XCTAssertEqual(TTML.time("00:29.231") ?? 0, 29.231, accuracy: 0.001)
        XCTAssertEqual(TTML.time("1:02.5") ?? 0, 62.5, accuracy: 0.001)
        XCTAssertEqual(TTML.time("62.5") ?? 0, 62.5, accuracy: 0.001)
        XCTAssertNil(TTML.time(nil))
        XCTAssertNil(TTML.time("abc"))
    }

    // MARK: - Timeline

    private func makeTimeline() -> LyricTimeline {
        LyricTimeline(parsed: [
            LyricLine(id: 0, time: 10, text: "first"),
            LyricLine(id: 1, time: 20, text: "second"),
            LyricLine(id: 2, time: 30, text: "third"),
        ])
    }

    func testTimelineLineLookup() {
        let timeline = makeTimeline()
        XCTAssertNil(timeline.line(at: 9.9), "before the first line")
        XCTAssertEqual(timeline.line(at: 10)?.text, "first")
        // A line stays current until the next one starts.
        XCTAssertEqual(timeline.line(at: 19.9)?.text, "first")
        XCTAssertEqual(timeline.line(at: 25)?.text, "second")
        // The final line lingers for 8 s.
        XCTAssertEqual(timeline.line(at: 37.9)?.text, "third")
        XCTAssertNil(timeline.line(at: 38.1))
    }

    func testTimelineNextLine() {
        let timeline = makeTimeline()
        let first = timeline.line(at: 10)
        XCTAssertEqual(timeline.line(after: first!)?.text, "second")
        let last = timeline.line(at: 36)
        XCTAssertNil(timeline.line(after: last!))
    }

    // MARK: - Estimated timeline (plain, unsynced lyrics)

    func testEstimatedTimelineFromPlainLines() {
        // 3 non-empty lines spread across [3, 113 - 8]; empty lines skipped.
        let timeline = LyricTimeline(estimated: ["", "one", "two", "three"], duration: 113)
        XCTAssertEqual(timeline.lines.count, 3)
        XCTAssertEqual(timeline.lines[0].start, 3.0, accuracy: 0.001)
        XCTAssertEqual(timeline.lines[1].start, 37.0, accuracy: 0.001)
        XCTAssertEqual(timeline.lines[2].start, 71.0, accuracy: 0.001)
        XCTAssertEqual(timeline.lines[2].end, 113.0, accuracy: 0.001, "the last line lingers to the track end")
        XCTAssertEqual(timeline.line(at: 10)?.text, "one")
        XCTAssertEqual(timeline.line(at: 40)?.text, "two")
        XCTAssertEqual(timeline.line(after: timeline.lines[0])?.text, "two")
        XCTAssertNil(timeline.line(at: 2.9))
    }

    func testEstimatedTimelineUnknownDuration() {
        // Without a duration each line still gets a sane 2 s slot.
        let timeline = LyricTimeline(estimated: ["a", "b"], duration: 0)
        XCTAssertEqual(timeline.lines.count, 2)
        XCTAssertEqual(timeline.lines[0].end - timeline.lines[0].start, 2.0, accuracy: 0.001)
        XCTAssertEqual(timeline.lines[1].end, 15.0, accuracy: 0.001, "outro linger applied")
    }

    func testTimelineForState() {
        let plain = LyricTimeline(state: .plain(["a", "", "b"]), duration: 113)
        XCTAssertEqual(plain.lines.count, 2, "plain text gets the estimate, empties skipped")
        let synced = LyricTimeline(state: .synced([LyricLine(id: 0, time: 5, text: "x")]), duration: 100)
        XCTAssertEqual(synced.lines.count, 1)
        XCTAssertEqual(synced.lines[0].start, 5.0, accuracy: 0.001)
        XCTAssertTrue(LyricTimeline(state: .unavailable, duration: 100).lines.isEmpty)
        XCTAssertTrue(LyricTimeline(state: .instrumental, duration: 100).lines.isEmpty)
    }

    func testEstimatedSyncedLinesMatchBannerSpread() {
        // The big lyrics view and the banner must agree on the estimate.
        let plain = ["one", "", "two", "three"]
        let lines = LyricTimeline.estimatedSyncedLines(from: plain, duration: 113)
        XCTAssertEqual(lines.count, 4, "the paragraph gap is kept as a spacer entry")
        let banner = LyricTimeline(estimated: plain, duration: 113)
        XCTAssertEqual(lines[0].time, banner.lines[0].start, accuracy: 0.001)
        XCTAssertEqual(lines[2].time, banner.lines[1].start, accuracy: 0.001)
        XCTAssertEqual(lines[3].time, banner.lines[2].start, accuracy: 0.001)
    }

    func testEstimatedSyncedLinesGapNeverHighlights() {
        let lines = LyricTimeline.estimatedSyncedLines(from: ["one", "", "two"], duration: 113)
        XCTAssertEqual(lines[1].text, "")
        XCTAssertFalse(lines[1].time.isFinite, "gap time sits past every playback position")
        XCTAssertEqual(lines[0].id, 0)
        XCTAssertEqual(lines[2].id, 2, "ids stay unique and sequential across gaps")
        XCTAssertTrue(LyricTimeline.estimatedSyncedLines(from: ["", ""], duration: 50).isEmpty)
    }

    func testEvenSpreadMath() {
        let spread = LyricTimeline.evenSpread(lineCount: 3, duration: 113)
        XCTAssertEqual(spread.count, 3)
        XCTAssertEqual(spread[0].start, 3.0, accuracy: 0.001)
        XCTAssertEqual(spread[2].end, 113.0, accuracy: 0.001)
        XCTAssertTrue(LyricTimeline.evenSpread(lineCount: 0, duration: 100).isEmpty)
    }

    // MARK: - LRC

    func testParseLRCTimestamps() {
        let lrc = "[01:02.50]alpha\n[00:05]beta\n[00:10.000][00:20.000]gamma"
        let lines = LyricsService.parseLRC(lrc)
        XCTAssertEqual(lines.count, 4, "multi-timestamp lines expand")
        XCTAssertEqual(lines[0].time, 5.0, accuracy: 0.001)
        XCTAssertEqual(lines[1].time, 10.0, accuracy: 0.001)
        XCTAssertEqual(lines[1].text, "gamma")
        XCTAssertEqual(lines[3].time, 62.5, accuracy: 0.001)
        XCTAssertEqual(lines[3].text, "alpha")
    }

    func testSearchTitleVariantsStripAppleMusicSuffixes() {
        XCTAssertEqual(
            LyricsService.searchTitleVariants(for: "想见你想见你想见你 (电视剧《想见你》片尾曲)"),
            ["想见你想见你想见你 (电视剧《想见你》片尾曲)", "想见你想见你想见你"]
        )
        XCTAssertEqual(
            LyricsService.searchTitleVariants(for: "Song (Live) [Remaster]"),
            ["Song (Live) [Remaster]", "Song (Live)", "Song"]
        )
        XCTAssertEqual(
            LyricsService.searchTitleVariants(for: "歌曲（现场版）"),
            ["歌曲（现场版）", "歌曲"]
        )
        XCTAssertEqual(LyricsService.searchTitleVariants(for: "Fortnight"), ["Fortnight"])
        XCTAssertEqual(LyricsService.searchTitleVariants(for: "  "), [])
    }

    func testSearchTitleCandidatesCoverBothChineseScripts() {
        XCTAssertEqual(
            LyricsService.searchTitleCandidates(for: "达尔文"),
            ["达尔文", "達爾文"]
        )
        XCTAssertEqual(
            LyricsService.searchTitleCandidates(for: "達爾文"),
            ["達爾文", "达尔文"]
        )
        XCTAssertEqual(LyricsService.searchTitleCandidates(for: "Fortnight"), ["Fortnight"])
    }

    func testCachedRecordGateRejectsPoisonedEntries() {
        let request = LyricsRequest(title: "达尔文", artist: "林俊杰", album: "JJ的咖啡调调", duration: 246, cacheKey: "pid-darwin")

        // Mixed-row poison: the previous track's record under this pid.
        let poisoned = LyricsService.LRCRecord(
            trackName: "一千个世纪 (Live)", artistName: "五月天", duration: 172,
            instrumental: false, plainLyrics: "词", syncedLyrics: nil, ttmlLyrics: nil
        )
        XCTAssertFalse(LyricsService.cachedRecordMatches(poisoned, request: request))

        // Same song, different version (live), demoted to plain at cache
        // time with a big duration gap: no longer trusted — newer searches
        // may find a true synced match.
        let studioRequest = LyricsRequest(title: "一千个世纪", artist: "五月天", album: "为爱而生", duration: 302, cacheKey: "pid-a")
        XCTAssertFalse(LyricsService.cachedRecordMatches(poisoned, request: studioRequest))

        // The same demoted record cached WITH sync is trusted only within
        // the demotion tolerance — a synced record whose duration no longer
        // matches the track would stick forever and defeat self-heal.
        var syncedLive = poisoned
        syncedLive.syncedLyrics = "[00:01]词"
        XCTAssertFalse(LyricsService.cachedRecordMatches(syncedLive, request: studioRequest))
        var tightSynced = poisoned
        tightSynced.duration = 301
        tightSynced.syncedLyrics = "[00:01]词"
        XCTAssertTrue(LyricsService.cachedRecordMatches(tightSynced, request: studioRequest))

        // TTML-bearing entries follow the AMLL tolerance (≤20s).
        var ttmlFar = poisoned
        ttmlFar.ttmlLyrics = "<tt/>"
        XCTAssertFalse(LyricsService.cachedRecordMatches(ttmlFar, request: studioRequest))
        var ttmlNear = poisoned
        ttmlNear.ttmlLyrics = "<tt/>"
        ttmlNear.duration = 295
        XCTAssertTrue(LyricsService.cachedRecordMatches(ttmlNear, request: studioRequest))

        // Traditional-script records stay cache-hits for Simplified titles.
        let traditional = LyricsService.LRCRecord(
            trackName: "達爾文", artistName: "林俊傑", duration: 246,
            instrumental: false, plainLyrics: "词", syncedLyrics: "[00:01]词", ttmlLyrics: nil
        )
        XCTAssertTrue(LyricsService.cachedRecordMatches(traditional, request: request))

        // Nameless entries fall back to the AMLL duration tolerance.
        var nameless = traditional
        nameless.trackName = nil
        XCTAssertTrue(LyricsService.cachedRecordMatches(nameless, request: request))
        nameless.duration = 400
        XCTAssertFalse(LyricsService.cachedRecordMatches(nameless, request: request))
    }

    func testRequestRefreshDetectsMixedRowAndMetadataDrift() {
        let request = LyricsRequest(title: "达尔文", artist: "林俊杰", album: "", duration: 302.147, cacheKey: "pid-darwin")
        var snapshot = MusicSnapshot(title: "达尔文", artist: "林俊杰", persistentID: "pid-darwin")

        snapshot.duration = 246
        XCTAssertTrue(LyricsService.needsRequestRefresh(loadedRequest: request, snapshot: snapshot))
        snapshot.duration = 302.147
        XCTAssertFalse(LyricsService.needsRequestRefresh(loadedRequest: request, snapshot: snapshot),
                       "equal duration (already retried) must not loop")
        XCTAssertFalse(LyricsService.needsRequestRefresh(loadedRequest: nil, snapshot: snapshot))

        snapshot.duration = 246
        snapshot.persistentID = "pid-other"
        XCTAssertFalse(LyricsService.needsRequestRefresh(loadedRequest: request, snapshot: snapshot),
                       "a different track is handled by trackDidChange, not revalidation")

        // Music correcting metadata after the first (mixed) poll also
        // invalidates the frozen request.
        var corrected = MusicSnapshot(title: "达尔文 (Live)", artist: "林俊杰", persistentID: "pid-darwin")
        corrected.duration = 302.147
        corrected.album = "JJ的咖啡调调, Vol. 2 - EP"
        XCTAssertTrue(LyricsService.needsRequestRefresh(loadedRequest: request, snapshot: corrected))
    }

    func testSearchQueryVariantsCoverArtistScriptsAndRelaxedArtist() {
        let request = LyricsRequest(
            title: "爱一个人(LiveInHongKong/2015)", artist: "容祖儿&李克勤",
            album: "Love in L.A.", duration: 197, cacheKey: "pid-love"
        )
        XCTAssertEqual(
            LyricsService.searchQueryVariants(for: request).map { "\($0.title)|\($0.artist ?? "*")" },
            [
                "爱一个人(LiveInHongKong/2015)|容祖儿&李克勤",
                "爱一个人(LiveInHongKong/2015)|容祖兒&李克勤",
                "愛一個人(LiveInHongKong/2015)|容祖儿&李克勤",
                "愛一個人(LiveInHongKong/2015)|容祖兒&李克勤",
                "爱一个人|容祖儿&李克勤",
                "爱一个人|容祖兒&李克勤",
                "愛一個人|容祖儿&李克勤",
                "愛一個人|容祖兒&李克勤",
                // Cover fallback: title-only, ranked by duration downstream.
                "爱一个人(LiveInHongKong/2015)|*",
                "愛一個人(LiveInHongKong/2015)|*",
                "爱一个人|*",
                "愛一個人|*",
            ]
        )
    }

    func testRelaxedRecordRelevanceGate() {
        // 同名异曲：紙星星 278s vs 郁可唯 220s（时长差 58s、歌手不同）
        // —— 必须拒收，否则错歌文本以"唯一记录"身份胜出。
        let request = LyricsRequest(
            title: "纸星星 (电视剧《枭起青壤》情感插曲)", artist: "郁可唯",
            album: "纸星星 - Single", duration: 220.08, cacheKey: "pid-star"
        )
        let wrongSong = LyricsService.LRCRecord(
            trackName: "紙星星", artistName: "其他歌手", duration: 278,
            instrumental: false, plainLyrics: "錯的詞", syncedLyrics: "[00:01]錯的詞", ttmlLyrics: nil
        )
        XCTAssertFalse(LyricsService.relaxedRecordRelevant(wrongSong, request: request))

        // 同曲另一版本：时长接近 → 收
        var nearVersion = wrongSong
        nearVersion.duration = 216
        XCTAssertTrue(LyricsService.relaxedRecordRelevant(nearVersion, request: request))

        // 时长不近但歌手重叠（简繁折叠）→ 收
        var artistOverlap = wrongSong
        artistOverlap.duration = 278
        artistOverlap.artistName = "郁可唯 & 合唱者"
        XCTAssertTrue(LyricsService.relaxedRecordRelevant(artistOverlap, request: request))
    }

    func testMergedPoolHelpers() {
        let liveRecord = LyricsService.LRCRecord(
            trackName: "刻不容缓 (Live)", artistName: "李克勤／容祖儿", duration: 245.65,
            instrumental: false, plainLyrics: "词", syncedLyrics: "[00:01]词", ttmlLyrics: nil
        )
        let exactSynced = LyricsService.LRCRecord(
            trackName: "刻不容緩", artistName: "容祖兒", duration: 256,
            instrumental: false, plainLyrics: "詞", syncedLyrics: "[00:01]詞", ttmlLyrics: nil
        )
        let plainOnly = LyricsService.LRCRecord(
            trackName: "刻不容缓", artistName: "李克勤 & 容祖儿", duration: 256,
            instrumental: false, plainLyrics: "词", syncedLyrics: nil, ttmlLyrics: nil
        )

        // The Simplified pool's only synced record is a different edit —
        // not worth stopping for; an exact-duration sync is.
        XCTAssertFalse(LyricsService.hasTightSyncedMatch([liveRecord], duration: 255.4))
        XCTAssertTrue(LyricsService.hasTightSyncedMatch([liveRecord, exactSynced], duration: 255.4))
        XCTAssertFalse(LyricsService.hasTightSyncedMatch([plainOnly], duration: 255.4))

        // The same entry returned by several query spellings collapses.
        let merged = LyricsService.dedupeRecords([liveRecord, exactSynced, liveRecord])
        XCTAssertEqual(merged.count, 2)

        // Ranking across the merged pool puts the exact-duration sync first
        // even though the live record arrived earlier.
        let ranked = LyricsService.rankCandidates([liveRecord, exactSynced, plainOnly], duration: 255.4)
        XCTAssertEqual(ranked.first?.trackName, "刻不容緩")
    }

    // MARK: - Banner translation helpers

    func testTranslatableLineFilter() {
        XCTAssertFalse(LyricTranslator.isTranslatable(""))
        XCTAssertFalse(LyricTranslator.isTranslatable("   \n"))
        XCTAssertFalse(LyricTranslator.isTranslatable("♪ ♫ ♬"))
        XCTAssertFalse(LyricTranslator.isTranslatable("—— ※"))
        XCTAssertFalse(LyricTranslator.isTranslatable("2024"))
        XCTAssertFalse(LyricTranslator.isTranslatable("1 2 3..."))
        XCTAssertTrue(LyricTranslator.isTranslatable("想见你想见你想见你"))
        XCTAssertTrue(LyricTranslator.isTranslatable("♪ but I love you ♪"))
        XCTAssertTrue(LyricTranslator.isTranslatable("abc 123"))
    }

    func testTranslationKeyTrimsWhitespace() {
        XCTAssertEqual(LyricTranslator.key(for: "  hello world \n"), "hello world")
    }

    func testNeedsTranslationSkipsTargetLanguage() {
        let zh = Locale.Language(identifier: "zh-Hans")
        XCTAssertTrue(LyricTranslator.needsTranslation("hello world", target: zh))
        XCTAssertFalse(LyricTranslator.needsTranslation("你好世界", target: zh))
        XCTAssertFalse(LyricTranslator.needsTranslation("", target: zh), "undetectable lines must not translate")
    }

    func testPendingTranslationWindowFiltersAndDedupes() {
        let lines = [
            BannerLine(id: 0, text: "first line", start: 0, end: 1, words: nil),
            BannerLine(id: 1, text: "♪ ♪", start: 1, end: 2, words: nil),
            BannerLine(id: 2, text: " second line ", start: 2, end: 3, words: nil),
            BannerLine(id: 3, text: "你好世界", start: 3, end: 4, words: nil),
            BannerLine(id: 4, text: "first line", start: 4, end: 5, words: nil),
            BannerLine(id: 5, text: "third line", start: 5, end: 6, words: nil),
        ]
        let pending = LyricTranslator.pendingTexts(
            startingAt: 0,
            in: lines,
            cached: ["second line"],
            source: Locale.Language(identifier: "en")
        )
        // Skips: symbol-only line, cached line (trimmed), target-language
        // line, duplicate of the current line. Keeps current + look-ahead.
        XCTAssertEqual(pending, ["first line", "third line"])
    }

    func testPendingTranslationWindowRespectsLimit() {
        let lines = (0..<10).map { index in
            BannerLine(id: index, text: "line \(index)", start: Double(index), end: Double(index) + 1, words: nil)
        }
        let pending = LyricTranslator.pendingTexts(
            startingAt: 2,
            in: lines,
            cached: [],
            source: Locale.Language(identifier: "en")
        )
        XCTAssertEqual(pending.count, 5)
        XCTAssertEqual(pending.first, "line 2")
    }

    func testTranslationPairKeyUsesLanguageCode() {
        XCTAssertEqual(
            LyricTranslator.pairKey(
                source: Locale.Language(identifier: "en-US"),
                target: Locale.Language(identifier: "zh-Hans")
            ),
            "en→zh"
        )
    }

    func testPendingListRotatesToPlayingLineAndFilters() {
        let pending = LyricTranslator.pendingTextsForList(
            ["hello world", "♪", "second line", "hello world ", "你好", "goodbye world"],
            currentText: "goodbye world",
            cached: ["second line"],
            source: Locale.Language(identifier: "en")
        )
        // Rotation starts at the playing line and wraps around; the symbol
        // line, the cached line, the duplicate and the target-language line
        // are all dropped.
        XCTAssertEqual(pending, ["goodbye world", "hello world"])
    }

    func testPendingListKeepsOrderWithoutPlayingLine() {
        let pending = LyricTranslator.pendingTextsForList(
            ["alpha line", "", "beta line"],
            currentText: nil,
            cached: [],
            source: Locale.Language(identifier: "en")
        )
        XCTAssertEqual(pending, ["alpha line", "beta line"])
    }

    // MARK: - Local lyrics

    func testLocalLyricsSanitize() {
        XCTAssertEqual(LocalLyrics.sanitize("a/b\\c:d?e*f|g\"h<i>j"), "a_b_c_d_e_f_g_h_i_j")
        XCTAssertEqual(LocalLyrics.sanitize("  hello  "), "hello")
    }

    // MARK: - LRCLIB candidate ranking (re-search variants)

    private func record(
        duration: Double?, synced: String? = nil, plain: String? = nil
    ) -> LyricsService.LRCRecord {
        LyricsService.LRCRecord(
            trackName: "t", artistName: "a", duration: duration,
            instrumental: nil, plainLyrics: plain, syncedLyrics: synced
        )
    }

    func testRankCandidatesPrefersSyncedThenDuration() {
        let ranked = LyricsService.rankCandidates([
            record(duration: 200, synced: "[00:01]far"),
            record(duration: 101, synced: "[00:01]close"),
            record(duration: 100, plain: "plain exact"),
        ], duration: 100)
        XCTAssertEqual(ranked[0].syncedLyrics, "[00:01]close", "synced first, closest duration wins")
        XCTAssertEqual(ranked[1].syncedLyrics, "[00:01]far")
        XCTAssertEqual(ranked[2].plainLyrics, "plain exact", "plain lyrics rank last")
    }

    func testDemoteMismatchedEdit() {
        let live = LyricsService.demoteMismatchedEdit(
            record(duration: 130, synced: "[00:01]live", plain: "live words"), duration: 100)
        XCTAssertNil(live.syncedLyrics, "sync dropped when the edit is off by more than 4 s")
        XCTAssertEqual(live.plainLyrics, "live words", "the words survive via the plain fallback")

        let close = LyricsService.demoteMismatchedEdit(record(duration: 103, synced: "[00:01]ok"), duration: 100)
        XCTAssertEqual(close.syncedLyrics, "[00:01]ok", "within 4 s the sync stays")

        let plain = LyricsService.demoteMismatchedEdit(record(duration: 130, plain: "words"), duration: 100)
        XCTAssertEqual(plain.plainLyrics, "words", "plain records pass through untouched")
    }

    // MARK: - Lyrics export to the local library

    private var library: URL { LocalLyrics.directory }

    override func setUp() {
        super.setUp()
        LocalLyrics.directoryOverride = FileManager.default.temporaryDirectory
            .appendingPathComponent("lyricbar-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: LocalLyrics.directoryOverride ?? URL(fileURLWithPath: "/dev/null"))
        LocalLyrics.directoryOverride = nil
        super.tearDown()
    }

    func testLRCStringFormatting() {
        let lines = [
            LyricLine(id: 0, time: 5, text: "beta"),
            LyricLine(id: 1, time: 62.5, text: "alpha"),
            LyricLine(id: 2, time: -3, text: "clamped"),
        ]
        XCTAssertEqual(
            LyricsService.lrcString(from: lines),
            "[00:05.00]beta\n[01:02.50]alpha\n[00:00.00]clamped"
        )
    }

    func testLocalLyricsSaveLoadRoundTrip() {
        // Synced: what save() writes must come back as a synced record.
        let synced = "[00:05.00]beta\n[01:02.50]alpha"
        XCTAssertTrue(LocalLyrics.save(title: "Song", artist: "A/rtist", text: synced))
        let loaded = LocalLyrics.load(title: "Song", artist: "A/rtist", cacheKey: "xyz")
        XCTAssertEqual(loaded?.syncedLyrics, synced, "the sanitized '<title> - <artist>' name round-trips")
        XCTAssertNil(loaded?.plainLyrics)

        // Plain: no timestamps → must ride plainLyrics, not syncedLyrics.
        XCTAssertTrue(LocalLyrics.save(title: "Song", artist: "A/rtist", text: "just\nwords"))
        let plain = LocalLyrics.load(title: "Song", artist: "A/rtist", cacheKey: "xyz")
        XCTAssertEqual(plain?.plainLyrics, "just\nwords")
        XCTAssertNil(plain?.syncedLyrics, "timestamp-less text must not pose as synced")
    }

    func testLocalPlainRecordInterpretsAsPlainState() {
        let record = LocalLyrics.record(from: "just\nwords", title: "Song", artist: "Artist")
        guard case .plain(let lines) = LyricsService.interpret(record) else {
            return XCTFail("a plain local file must yield .plain, got \(record)")
        }
        XCTAssertEqual(lines, ["just", "words"])
    }

    @MainActor
    func testRetryReloadsCurrentTrack() async {
        let snapshot = MusicSnapshot(title: "Retry Song", artist: "Artist", persistentID: "retry-id")
        let controller = LyricsController()
        controller.trackDidChange(for: snapshot, loadNow: false)

        XCTAssertTrue(LocalLyrics.save(
            title: snapshot.title, artist: snapshot.artist, text: "[00:01]first"
        ))
        controller.retry(for: snapshot)
        XCTAssertEqual(controller.state, .loading)
        let loadedFirst = await waitForLyric("first", in: controller)
        XCTAssertTrue(loadedFirst)

        // A second retry on the same persistent ID must really run the whole
        // lookup again rather than stopping at the old loadedForID guard.
        XCTAssertTrue(LocalLyrics.save(
            title: snapshot.title, artist: snapshot.artist, text: "[00:01]second"
        ))
        controller.retry(for: snapshot)
        let loadedSecond = await waitForLyric("second", in: controller)
        XCTAssertTrue(loadedSecond)
    }

    @MainActor
    private func waitForLyric(_ expected: String, in controller: LyricsController) async -> Bool {
        for _ in 0..<100 {
            if case .synced(let lines) = controller.state,
               lines.contains(where: { $0.text == expected }) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    // MARK: - Banner appearance settings

    func testBannerSettingsPersistence() {
        let suiteName = "banner-settings-tests-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: suiteName)!
        BannerSettings.defaultsOverride = suite
        defer {
            BannerSettings.defaultsOverride = nil
            suite.removePersistentDomain(forName: suiteName)
        }

        let settings = BannerSettings()
        settings.layout = .single
        settings.width = .compact
        settings.fontWeight = .bold
        settings.lyricColor = .mint
        settings.fontSize = 30

        let reloaded = BannerSettings()
        XCTAssertEqual(reloaded.layout, .single)
        XCTAssertEqual(reloaded.width, .compact)
        XCTAssertEqual(reloaded.fontWeight, .bold)
        XCTAssertEqual(reloaded.lyricColor, .mint)
        XCTAssertEqual(reloaded.fontSize, 30)
    }

    func testBannerWidthPresets() {
        XCTAssertEqual(BannerSettings.Width.compact.points, 480)
        XCTAssertEqual(BannerSettings.Width.standard.points, 600)
        XCTAssertEqual(BannerSettings.Width.wide.points, 720, "wide keeps the historical default width")
    }

    // MARK: - Subtitle parsing (SRT / WebVTT)

    private static let srtFixture = """
    1
    00:00:01,000 --> 00:00:04,000
    <i>Hello there!</i>

    2
    00:00:06,500 --> 00:00:09,000
    General Kenobi.
    You <b>are</b> a bold one.

    3
    00:00:10,000 --> 00:00:12,000
    我说中文也没有问题。
    """

    func testParseSRT() {
        let cues = SubtitleParser.parse(Self.srtFixture)
        XCTAssertEqual(cues.count, 3)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 4.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Hello there!", "HTML tags are stripped")
        XCTAssertEqual(cues[1].start, 6.5, accuracy: 0.001)
        XCTAssertEqual(cues[1].text, "General Kenobi.\nYou are a bold one.", "multi-line cues survive")
        XCTAssertEqual(cues[2].text, "我说中文也没有问题。")
    }

    func testParseVTT() {
        let vtt = """
        WEBVTT

        1
        00:01.000 --> 00:04.000 align:start position:10%
        Cue with settings

        01:05.000 --> 01:07.500
        &amp;entities &lt;quoted&gt;
        """
        let cues = SubtitleParser.parse(vtt)
        XCTAssertEqual(cues.count, 2, "VTT header and block ids are skipped")
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 4.0, accuracy: 0.001, "cue settings after the end timestamp are ignored")
        XCTAssertEqual(cues[1].start, 65.0, accuracy: 0.001, "hour-less MM:SS.mmm timestamps work")
        XCTAssertEqual(cues[1].text, "&entities <quoted>")
    }

    func testParseSubtitleTolerance() {
        XCTAssertTrue(SubtitleParser.parse("").isEmpty)
        XCTAssertTrue(SubtitleParser.parse("not a subtitle file").isEmpty)
        // A cue whose end precedes its start is dropped, not reordered.
        let bad = "1\n00:00:05,000 --> 00:00:02,000\nbackwards"
        XCTAssertTrue(SubtitleParser.parse(bad).isEmpty)
    }

    func testSubtitleTimelineHoldsUntilNextCue() {
        let cues = SubtitleParser.parse(Self.srtFixture)
        let timeline = SubtitleTimeline.make(cues: cues)
        // Gap between cue 0 (ends 4.0) and cue 1 (starts 6.5): cue 0 holds.
        XCTAssertEqual(timeline.lines[0].end, 6.5, accuracy: 0.001)
        // Last cue lingers 5 s past its end.
        XCTAssertEqual(timeline.lines[2].end, 12.0 + 5.0, accuracy: 0.001)
        XCTAssertEqual(timeline.line(at: 5.0)?.text, "Hello there!")
        XCTAssertEqual(timeline.line(at: 16.0)?.text, "我说中文也没有问题。")
    }
}
