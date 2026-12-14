//
//  TTML.swift
//  LyricBar
//
//  Word-level karaoke lyrics from the AMLL TTML database. Parsing is a
//  single XMLParser pass: <p begin end> lines with <span begin end> word
//  timings. Background-vocal containers (ttm:role="x-bg") are skipped,
//  and x-translation / x-roman lines are ignored (translation is rendered
//  from the on-device Translation framework instead).
//

import Foundation

struct WordTiming: Equatable, Identifiable {
    /// Index within its line.
    let id: Int
    let text: String
    let start: Double
    let end: Double
}

enum TTML {

    /// Accepts "00:29.231", "1:02.5", "62.5" and an optional trailing "s".
    static func time(_ raw: String?) -> Double? {
        guard var text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text.hasSuffix("s") { text.removeLast() }
        var seconds = 0.0
        for part in text.split(separator: ":") {
            guard let value = Double(part) else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds
    }

    static func parse(_ ttml: String) -> [LyricLine] {
        let delegate = Delegate()
        let parser = XMLParser(data: Data(ttml.utf8))
        parser.delegate = delegate
        parser.parse()
        return delegate.lines
            .sorted { $0.start < $1.start }
            .enumerated()
            .map { index, line in
                LyricLine(
                    id: index,
                    time: line.start,
                    text: line.text,
                    words: line.words.count > 1 ? line.words : nil
                )
            }
    }

    private struct ParsedLine {
        var start: Double = 0
        var words: [WordTiming] = []
        var text: String = ""
    }

    private final class Delegate: NSObject, XMLParserDelegate {

        private(set) var lines: [ParsedLine] = []
        private var current: ParsedLine?
        private var wordText = ""
        private var wordStart: Double?
        private var wordEnd: Double?
        private var spanRoles: [Bool] = []
        private var backgroundDepth = 0

        // MARK: XMLParserDelegate

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            switch elementName.lowercased() {
            case "p":
                // Translation / romanization lines are auxiliary; the
                // banner renders its own translation.
                let role = attributeDict["ttm:role"]?.lowercased()
                guard role != "x-translation", role != "x-roman" else { return }
                current = ParsedLine()
                current?.start = TTML.time(attributeDict["begin"]) ?? 0
            case "span":
                let isBackground = attributeDict["ttm:role"]?.lowercased() == "x-bg"
                spanRoles.append(isBackground)
                if isBackground { backgroundDepth += 1 }
                guard backgroundDepth == 0, current != nil else { return }
                wordStart = TTML.time(attributeDict["begin"])
                wordEnd = TTML.time(attributeDict["end"])
                wordText = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard backgroundDepth == 0, current != nil else { return }
            wordText += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            switch elementName.lowercased() {
            case "span":
                let wasBackground = spanRoles.popLast() ?? false
                if wasBackground { backgroundDepth -= 1 }
                // Only consume the pending word when this close ends a real
                // (non-background) span; nested background spans must not
                // wipe the word state their parent accumulated.
                guard backgroundDepth == 0, current != nil, !wordText.isEmpty else { return }
                defer { wordText = ""; wordStart = nil; wordEnd = nil }
                var line = current!
                line.text += wordText
                if let start = wordStart, let end = wordEnd,
                   !wordText.trimmingCharacters(in: .whitespaces).isEmpty {
                    line.words.append(
                        WordTiming(id: line.words.count, text: wordText, start: start, end: max(end, start))
                    )
                }
                current = line
            case "p":
                if var line = current {
                    if !wordText.isEmpty { line.text += wordText }
                    line.text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.text.isEmpty {
                        lines.append(line)
                    }
                }
                current = nil
                wordText = ""
                wordStart = nil
                wordEnd = nil
            default:
                break
            }
        }
    }
}
