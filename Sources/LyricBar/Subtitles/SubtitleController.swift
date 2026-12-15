//
//  SubtitleController.swift
//  LyricBar
//
//  Drives the external-subtitle mode: one user-picked .srt/.vtt file,
//  playback position polled from QuickTime Player, per-file timing offset
//  persisted like the lyric offsets. The banner renders the resulting
//  timeline exactly like lyrics — same fades, same karaoke-free line
//  rendering, same second-line preview.
//

import AppKit
import Combine
import UniformTypeIdentifiers

/// Main-thread by convention, like the other controllers in this app.
final class SubtitleController: ObservableObject {

    enum State: Equatable {
        case noFile
        case loaded(name: String, cues: Int)
        case failed(String)
    }

    @Published private(set) var state: State = .noFile
    /// QuickTime's front-document position (unoffset).
    @Published private(set) var position: Double = 0
    /// Inferred from position movement between polls.
    @Published private(set) var playing = false
    @Published private(set) var fileURL: URL?
    /// Per-file offset in seconds, persisted by file path.
    @Published private(set) var offset: TimeInterval = 0

    /// Rebuilt only on load — cues never change while a file is open.
    private(set) var timeline: LyricTimeline = .empty

    private let bridge = QuickTimeBridge()
    private var timer: Timer?
    private var lastPolledPosition: Double?

    // MARK: - File

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择 SRT 或 WebVTT 字幕文件"
        var types: [UTType] = []
        for ext in ["srt", "vtt"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        if !types.isEmpty { panel.allowedContentTypes = types }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url: url)
    }

    func load(url: URL) {
        let text: String
        do {
            text = try String(contentsOf: url, encoding: .utf8)
        } catch {
            // Legacy subtitle files are often Latin-1 / GBK encoded.
            if let fallback = try? String(contentsOf: url, encoding: .isoLatin1) {
                text = fallback
            } else {
                state = .failed("无法读取字幕文件")
                return
            }
        }
        let cues = SubtitleParser.parse(text)
        guard !cues.isEmpty else {
            state = .failed("没有可用的字幕条目")
            return
        }
        timeline = SubtitleTimeline.make(cues: cues)
        fileURL = url
        offset = Self.loadOffset(for: url)
        state = .loaded(name: url.deletingPathExtension().lastPathComponent, cues: cues.count)
    }

    // MARK: - Polling

    /// Cheap to leave running: the tick is a no-op unless a file is loaded
    /// and QuickTime is running. The first poll is what makes macOS ask for
    /// the QuickTime automation permission.
    func startPolling() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTick()
            }
        }
    }

    private func pollTick() {
        guard fileURL != nil else { return }
        bridge.snapshot { [weak self] snapshot in
            guard let self, let snapshot, snapshot.hasDocument else { return }
            // Paused = the position didn't move since the last poll.
            self.playing = self.lastPolledPosition.map {
                abs($0 - snapshot.position) > 0.05
            } ?? false
            self.lastPolledPosition = snapshot.position
            self.position = snapshot.position
        }
    }

    /// Position the timeline is looked up at (same contract as lyrics).
    var displayPosition: Double { position + offset }

    // MARK: - Per-file offset

    func adjustOffset(by delta: TimeInterval) {
        offset += delta
        persistOffset()
    }

    func resetOffset() {
        offset = 0
        persistOffset()
    }

    private func persistOffset() {
        guard let fileURL else { return }
        Self.saveOffset(offset, for: fileURL)
    }

    private static func offsetKey(for url: URL) -> String {
        "subtitleOffsets/" + url.path
    }

    private static func loadOffset(for url: URL) -> TimeInterval {
        UserDefaults.standard.double(forKey: offsetKey(for: url))
    }

    private static func saveOffset(_ value: TimeInterval, for url: URL) {
        UserDefaults.standard.set(value, forKey: offsetKey(for: url))
    }
}
