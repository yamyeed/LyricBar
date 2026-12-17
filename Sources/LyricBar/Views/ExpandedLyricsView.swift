//
//  ExpandedLyricsView.swift
//  LyricBar
//
//  Content of the expanded lyrics panel: track header + the full
//  synced-lyrics list (auto-follow, click a line to seek) over a blurred
//  artwork background. Falls back to vibrancy when no artwork exists.
//

import AppKit
import SwiftUI

struct ExpandedLyricsView: View {

    @EnvironmentObject var store: PlayerStore
    @ObservedObject var settings: BannerSettings

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 1)
            LyricsView(mode: .large, showsTranslation: settings.showTranslation)
        }
        .background {
            ZStack {
                if let artwork = store.artworkBlurred ?? store.artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .overlay(Color.black.opacity(0.55))
                } else {
                    VisualEffectBackground()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.snapshot.title.isEmpty ? "LyricBar" : store.snapshot.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if case .plain = store.lyrics.state {
                    // No synced source exists for this track — the scroll
                    // position is an even-spread estimate, so say so
                    // instead of silently missing the singer.
                    Text("未找到同步歌词 · 时间轴为估算")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                } else {
                    Text(store.snapshot.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                AppDelegate.shared?.expandedController.hide()
            } label: {
                Image(systemName: "chevron.down.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("收起歌词面板")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
