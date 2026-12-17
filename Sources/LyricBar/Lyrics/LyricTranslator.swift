//
//  LyricTranslator.swift
//  LyricBar
//
//  Pure helpers behind the banner's on-device translation (macOS system
//  Translation framework): deciding whether a line is worth translating,
//  normalizing cache keys, and picking the look-ahead batch. Kept free of
//  TranslationSession glue so the decisions stay unit-testable — the
//  session itself lives in BannerView.
//

import Foundation
import NaturalLanguage

enum LyricTranslator {

    /// Only real lyric text is worth a translation: empty lines and lines
    /// made of musical symbols, numerals or punctuation alone ("♪",
    /// "——", "2024") translate to noise, so the caller keeps showing the
    /// next lyric line instead.
    static func isTranslatable(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.unicodeScalars.contains { CharacterSet.letters.contains($0) }
    }

    /// Cache key for a line: trimmed, so padding differences between
    /// sources (LRC spacing, TTML spans) share one translation.
    static func key(for text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True when the line's dominant language differs from the target —
    /// lines already in the user's language would translate to a garbled
    /// self-copy.
    static func needsTranslation(_ text: String, target: Locale.Language) -> Bool {
        guard let source = dominantLanguage(of: text) else { return false }
        return source.languageCode?.identifier != target.languageCode?.identifier
    }

    /// The translation batch for one armed session: up to `limit` upcoming
    /// lines (the current line included) that are translatable, still
    /// untranslated, not duplicated in the batch — and in the session's
    /// own source language, because `session.translate` runs with a fixed
    /// source/target pair and rejects anything else.
    static func pendingTexts(
        startingAt index: Int,
        in lines: [BannerLine],
        cached: Set<String>,
        source: Locale.Language,
        limit: Int = 5
    ) -> [String] {
        guard lines.indices.contains(index) else { return [] }
        var pending: [String] = []
        for line in lines[index...] {
            if pending.count >= limit { break }
            let text = key(for: line.text)
            guard isTranslatable(text),
                  !cached.contains(text),
                  !pending.contains(text),
                  dominantLanguage(of: text)?.languageCode?.identifier == source.languageCode?.identifier
            else { continue }
            pending.append(text)
        }
        return pending
    }

    /// Cache key for a language pair whose session failed before (missing
    /// language pack, unsupported pair) — lets the view stop re-arming
    /// sessions that would only fail again line after line.
    static func pairKey(source: Locale.Language, target: Locale.Language) -> String {
        "\(source.languageCode?.identifier ?? "?")→\(target.languageCode?.identifier ?? "?")"
    }

    /// The full-list batch (expanded panel): every unique translatable
    /// line in the session's language that is not cached yet, reordered
    /// from the playing line forward (wrapping around) so the visible
    /// part fills before the rest of the song.
    static func pendingTextsForList(
        _ texts: [String],
        currentText: String?,
        cached: Set<String>,
        source: Locale.Language
    ) -> [String] {
        var unique: [String] = []
        var seen = Set<String>()
        for text in texts {
            let key = key(for: text)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            unique.append(key)
        }
        if let currentText, let index = unique.firstIndex(of: key(for: currentText)) {
            unique = Array(unique[index...]) + Array(unique[..<index])
        }
        return unique.filter { text in
            isTranslatable(text)
                && !cached.contains(text)
                && dominantLanguage(of: text)?.languageCode?.identifier == source.languageCode?.identifier
        }
    }

    private static func dominantLanguage(of text: String) -> Locale.Language? {
        guard let language = NLLanguageRecognizer.dominantLanguage(for: text) else { return nil }
        return Locale.Language(identifier: language.rawValue)
    }
}
