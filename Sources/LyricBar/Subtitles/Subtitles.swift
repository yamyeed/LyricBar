//
//  Subtitles.swift
//  LyricBar
//
//  External subtitle files (SRT / WebVTT) parsed into cues the banner
//  timeline can render. Same contract as lyric lines: a cue holds until
//  the next one starts, so short gaps never make the banner flicker.
//

import Foundation

struct SubtitleCue: Equatable {
    let start: Double
    let end: Double
    let text: String
}

enum SubtitleParser {

    /// Parses SRT or WebVTT. Both share the `start --> end` block shape and
    /// differ only in the timestamp separator (`,` vs `.`) and the VTT
    /// header, so one block scanner handles both.
    static func parse(_ raw: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var block: [String] = []

        func flush() {
            defer { block.removeAll() }
            guard let marker = block.firstIndex(where: { $0.contains("-->") }) else { return }
            // Split on "-->" itself — splitting on ">" would leave "--"
            // glued to the start timestamp and corrupt its last field.
            let halves = block[marker].components(separatedBy: "-->")
            guard halves.count >= 2 else { return }
            // VTT cue settings ("align:start position:10%") ride the same
            // line — only the first whitespace token is the end timestamp.
            let endToken = halves[1].split(whereSeparator: { $0 == " " || $0 == "\t" }).first
            guard let start = timestamp(String(halves[0])),
                  let end = timestamp(String(endToken ?? "")),
                  end >= start
            else { return }
            let text = block[(marker + 1)...]
                .map(clean)
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            guard !text.isEmpty else { return }
            cues.append(SubtitleCue(start: start, end: end, text: text))
        }

        for line in raw.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
            } else {
                block.append(line)
            }
        }
        flush()

        cues.sort { $0.start < $1.start }
        return cues
    }

    /// `HH:MM:SS,mmm` (SRT) or `MM:SS.mmm` / `HH:MM:SS.mmm` (VTT).
    static func timestamp(_ value: String) -> Double? {
        let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{FEFF}"))
        let parts = trimmed.split(whereSeparator: { $0 == ":" || $0 == "," || $0 == "." })
        let numbers = parts.compactMap { Double($0) }
        guard numbers.count == 3 || numbers.count == 4, numbers.allSatisfy({ $0 >= 0 }) else {
            return nil
        }
        if numbers.count == 4 {
            return numbers[0] * 3600 + numbers[1] * 60 + numbers[2] + milliseconds(numbers[3])
        }
        return numbers[0] * 60 + numbers[1] + milliseconds(numbers[2])
    }

    private static func milliseconds(_ fraction: Double) -> Double {
        // 1–3 digit fractions all mean tenths-of-a-second scale:
        // "5" → 0.5 s, "50" → 0.5 s, "500" → 0.5 s.
        guard fraction > 0 else { return 0 }
        let digits = Int(log10(fraction).rounded(.down)) + 1
        return fraction / pow(10, Double(max(1, digits)))
    }

    /// Strips markup: HTML tags (`<i>`, `<v Speaker>`), ASS override blocks
    /// (`{\an8}`), and the common HTML entities.
    static func clean(_ line: String) -> String {
        var text = line
        if let range = text.range(of: "{\\[^}]*}", options: .regularExpression) {
            text = text.replacingCharacters(in: range, with: "")
        }
        text = text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        let entities = [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Timeline mapping

enum SubtitleTimeline {

    /// Cues as banner lines. A cue holds until the next one starts (and the
    /// last one lingers 5 s) — short inter-cue gaps would otherwise make the
    /// banner fade out and back in every couple of seconds.
    static func make(cues: [SubtitleCue]) -> LyricTimeline {
        let lines = cues.enumerated().map { index, cue -> BannerLine in
            let end = index + 1 < cues.count
                ? max(cue.end, cues[index + 1].start)
                : cue.end + 5
            return BannerLine(id: index, text: cue.text, start: cue.start, end: end, words: nil)
        }
        return LyricTimeline(lines: lines)
    }
}
