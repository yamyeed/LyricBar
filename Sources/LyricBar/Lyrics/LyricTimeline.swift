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
        guard !text.isEmpty else {
            self.lines = []
            return
        }
        let intro = 3.0
        let outro = 8.0
        let span = max(duration - intro - outro, Double(text.count) * 2.0)
        let step = span / Double(text.count)
        var result: [BannerLine] = []
        for (index, line) in text.enumerated() {
            let start = intro + step * Double(index)
            let end = index + 1 < text.count ? start + step : start + step + outro
            result.append(BannerLine(id: index, text: line, start: start, end: end, words: nil))
        }
        self.lines = result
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
