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
