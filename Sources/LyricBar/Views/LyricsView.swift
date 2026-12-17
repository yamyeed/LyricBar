//
//  LyricsView.swift
//  LyricBar
//
//  Apple Music-style lyrics: big bold lines, the current one lit up,
//  auto-scrolling in sync with playback. Click a line to jump there.
//

import SwiftUI
import AppKit

struct LyricsView: View {

    @EnvironmentObject var store: PlayerStore
    var mode: WidgetSizeMode = .large

    var body: some View {
        LyricsContent(lyrics: store.lyrics, mode: mode)
    }
}

struct LyricsContent: View {

    @EnvironmentObject var store: PlayerStore
    @ObservedObject var lyrics: LyricsController
    var mode: WidgetSizeMode = .large

    var body: some View {
        switch lyrics.state {
        case .idle, .loading:
            statusView {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white.opacity(0.7))
                Text("Looking for lyrics…")
            }
        case .instrumental:
            statusView {
                Image(systemName: "music.note")
                    .font(.system(size: 30, weight: .light))
                Text("Instrumental")
            }
        case .unavailable:
            statusView {
                if store.snapshot.hasTrack {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 30, weight: .light))
                    Text("No lyrics found")
                    Text("Apple Music’s lyrics status does not affect LyricBar.")
                        .font(.system(size: 11, weight: .regular))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                    HStack(spacing: 8) {
                        Button("Retry") {
                            lyrics.retry(for: store.snapshot)
                        }
                        Button("LRC Folder") {
                            NSWorkspace.shared.open(LocalLyrics.directory)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 30, weight: .light))
                    Text("Play something in Music")
                        .multilineTextAlignment(.center)
                }
            }
        case .plain(let lines):
            // Unsynced text rides the same even-spread estimate as the
            // banner: the view highlights and follows the (estimated)
            // current line and every line is click-to-seek. Paragraph gaps
            // survive as untimed spacer entries.
            SyncedLyricsView(
                lines: LyricTimeline.estimatedSyncedLines(from: lines, duration: store.snapshot.duration),
                mode: mode
            )
        case .synced(let lines):
            SyncedLyricsView(lines: lines, mode: mode)
        }
    }

    private func statusView<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 12) {
            content()
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.55))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Synced

struct SyncedLyricsView: View {

    @EnvironmentObject var store: PlayerStore
    let lines: [LyricLine]
    var mode: WidgetSizeMode = .large

    // Auto-follow. `scrollID` drives the scroll view through the declarative
    // `scrollPosition(id:)` API — `ScrollViewReader.scrollTo` silently no-ops
    // in the hosted panels on macOS, which is why lyrics used to stick.
    // `followPaused` hands control to the user while they scroll by hand and
    // auto-follow resumes shortly after they let go.
    @State private var scrollID: Int?
    @State private var followPaused = false
    @State private var resumeTask: Task<Void, Never>?

    private var fontSize: CGFloat {
        switch mode { case .large: return 23; case .wide: return 15; case .small: return 12.5 }
    }
    private var lineSpacing: CGFloat {
        switch mode { case .large: return 26; case .wide: return 15; case .small: return 11 }
    }
    private var sidePadding: CGFloat {
        switch mode { case .large: return 24; case .wide: return 16; case .small: return 12 }
    }

    private var activeIndex: Int? {
        let now = store.displayPosition + store.lyrics.offset + 0.35
        return lines.last(where: { $0.time <= now })?.id
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: lineSpacing) {
                Color.clear.frame(height: mode == .large ? 46 : 24).id(-1)

                ForEach(lines) { line in
                    if line.text.isEmpty {
                        // Paragraph gap from the plain-text estimate — a
                        // silent, non-clickable spacer. Never highlights
                        // (its time sits past every playback position).
                        Color.clear
                            .frame(height: mode == .large ? 12 : 7)
                            .id(line.id)
                    } else {
                        let isActive = line.id == activeIndex
                        Button {
                            resumeFollow()
                            // The line's lyric time maps back to playback time
                            // through the same offset the lookup uses.
                            store.seek(to: max(0, line.time - store.lyrics.offset))
                        } label: {
                            Text(line.text)
                                .font(.system(size: fontSize, weight: .bold))
                                .foregroundStyle(.white.opacity(isActive ? 1.0 : 0.34))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .scaleEffect(isActive ? 1.0 : 0.965, anchor: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                }

                Color.clear.frame(height: mode == .large ? 130 : 70).id(Int.max)
            }
            .padding(.horizontal, sidePadding)
            .animation(.spring(response: 0.45, dampingFraction: 0.9), value: activeIndex)
            .scrollTargetLayout()
        }
        .scrollPosition(id: $scrollID, anchor: UnitPoint(x: 0, y: 0.33))
        .onScrollPhaseChange { oldPhase, newPhase in
            switch newPhase {
            case .tracking, .interacting, .decelerating:
                pauseFollow()
            case .idle:
                if isUserPhase(oldPhase) { scheduleFollowResume() }
            default:
                break
            }
        }
        .onChange(of: activeIndex) { _, newIndex in
            guard let newIndex, !followPaused else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.92)) {
                scrollID = newIndex
            }
        }
        .onChange(of: lines) { _, _ in
            // New track: drop any stale scroll target and catch up at once.
            resumeFollow()
            scrollID = activeIndex
        }
        .onAppear {
            scrollID = activeIndex
        }
        .mask(edgeFade)
    }

    private func isUserPhase(_ phase: ScrollPhase) -> Bool {
        switch phase {
        case .tracking, .interacting, .decelerating: return true
        default: return false
        }
    }

    private func pauseFollow() {
        followPaused = true
        resumeTask?.cancel()
        resumeTask = nil
    }

    private func resumeFollow() {
        followPaused = false
        resumeTask?.cancel()
        resumeTask = nil
    }

    /// After the user scrolls by hand, wait a beat, then catch back up to
    /// the singing line.
    private func scheduleFollowResume() {
        resumeTask?.cancel()
        resumeTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            followPaused = false
            if let index = activeIndex {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.92)) {
                    scrollID = index
                }
            }
        }
    }

    private var edgeFade: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.08),
                .init(color: .black, location: 0.86),
                .init(color: .clear, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
