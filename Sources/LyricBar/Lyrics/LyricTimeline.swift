//
//  LyricTimeline.swift
//  LyricBar
//
//  Derives what a compact banner should show right now: the current line,
//  the upcoming line, and stable ids so SwiftUI can animate switches.
//  A line stays "current" until the next one starts, so the banner never
//  blanks out between consecutive lyric lines.
//

import Foundation

struct BannerLine: Equatable, Identifiable {
    /// Index in the timeline (stable across seeks).
    let id: Int
    let text: String
    let start: Double
    let end: Double
    /// Word-level karaoke timing when the source provides it.
    let words: [WordTiming]?
}

struct LyricTimeline: Equatable {

    let lines: [BannerLine]

    static let empty = LyricTimeline(lines: [])

    init(lines: [BannerLine]) {
        self.lines = lines
    }

    /// Builds a timeline from parsed LRC lines. The final line lingers for
    /// a few seconds so the banner doesn't cut out mid-outro.
    init(parsed: [LyricLine]) {
        var result: [BannerLine] = []
        for (index, line) in parsed.enumerated() {
            let end = index + 1 < parsed.count ? parsed[index + 1].time : line.time + 8
            result.append(BannerLine(id: line.id, text: line.text, start: line.time, end: end, words: line.words))
        }
        self.lines = result
    }

    /// Builds a timeline from unsynced plain text: without timestamps
    /// there's nothing real to sync to, so lines are spread evenly across
    /// the track (short intro, lingering outro) and the banner follows the
    /// estimate instead of sitting blank. The per-track offset nudges it.
    init(estimated rawLines: [String], duration: Double) {
        let text = rawLines.filter { !$0.isEmpty }
        let spread = Self.evenSpread(lineCount: text.count, duration: duration)
        var result: [BannerLine] = []
        for (index, line) in text.enumerated() {
            result.append(BannerLine(
                id: index, text: line,
                start: spread[index].start, end: spread[index].end,
                words: nil
            ))
        }
        self.lines = result
    }

    /// Even timing spread shared by the banner estimate and the big lyrics
    /// view's estimated follow: `count` lines from a 3 s intro to an 8 s
    /// lingering outro, each line held for `span / count`. With an unknown
    /// duration every line still gets a sane 2 s slot.
    static func evenSpread(lineCount: Int, duration: Double) -> [(start: Double, end: Double)] {
        guard lineCount > 0 else { return [] }
        let intro = 3.0
        let outro = 8.0
        let span = max(duration - intro - outro, Double(lineCount) * 2.0)
        let step = span / Double(lineCount)
        return (0..<lineCount).map { index in
            let start = intro + step * Double(index)
            let end = index + 1 < lineCount ? start + step : start + step + outro
            return (start, end)
        }
    }

    /// The estimated synced lines for plain, unsynced text — same spread the
    /// banner uses, so the big lyrics view can highlight and follow along.
    /// Paragraph gaps (empty lines) become untimed spacer entries: they never
    /// highlight (`time` sits past every playback position) and the lyrics
    /// view renders them as non-clickable gaps.
    static func estimatedSyncedLines(from plain: [String], duration: Double) -> [LyricLine] {
        let text = plain.filter { !$0.isEmpty }
        guard !text.isEmpty else { return [] }
        let spread = evenSpread(lineCount: text.count, duration: duration)
        var result: [LyricLine] = []
        var sungIndex = 0
        for raw in plain {
            if raw.isEmpty {
                result.append(LyricLine(id: result.count, time: .infinity, text: ""))
            } else {
                result.append(LyricLine(id: result.count, time: spread[sungIndex].start, text: raw))
                sungIndex += 1
            }
        }
        return result
    }

    /// The timeline for a lyrics state: real timestamps when synced, the
    /// even estimate for plain text, nothing otherwise. This is the single
    /// source both the banner view and its visibility fade consult.
    init(state: LyricsController.State, duration: Double) {
        switch state {
        case .synced(let lines):
            self.init(parsed: lines)
        case .plain(let lines):
            self.init(estimated: lines, duration: duration)
        default:
            self.init(lines: [])
        }
    }

    func line(at position: Double) -> BannerLine? {
        lines.last(where: { position >= $0.start && position < $0.end })
    }

    func line(after line: BannerLine) -> BannerLine? {
        guard let index = lines.firstIndex(where: { $0.id == line.id }),
              index + 1 < lines.count
        else { return nil }
        return lines[index + 1]
    }
}

/// Cheap memo for the derived timeline. Consumers recompute on every
/// playback tick (4 Hz) and on the banner's hover timer (6.7 Hz), but the
/// timeline itself only changes when the lyrics state or the track duration
/// does — the keyed memo turns those rebuilds into a compare-and-return.
/// Main-thread only (all its consumers are).
struct LyricTimelineMemo {
    private var keyState: LyricsController.State?
    private var keyDuration: Double = -1
    private var cached = LyricTimeline.empty

    mutating func timeline(for state: LyricsController.State, duration: Double) -> LyricTimeline {
        if let keyState, keyState == state, keyDuration == duration {
            return cached
        }
        let built = LyricTimeline(state: state, duration: duration)
        keyState = state
        keyDuration = duration
        cached = built
        return built
    }
}
