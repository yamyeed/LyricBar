//
//  BannerView.swift
//  LyricBar
//
//  The banner's SwiftUI content: one big current line, an optional smaller
//  next line, on either a glass (vibrancy) or fully transparent surface.
//  White text + soft shadow keeps it readable over any wallpaper.
//

import AppKit
import SwiftUI

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct BannerView: View {

    @ObservedObject var store: PlayerStore
    @ObservedObject var settings: BannerSettings
    @ObservedObject var controller: BannerController

    private var timeline: LyricTimeline {
        switch store.lyrics.state {
        case .synced(let lines):
            return LyricTimeline(parsed: lines)
        default:
            return .empty
        }
    }

    private var currentLine: BannerLine? {
        timeline.line(at: store.displayPosition)
    }

    private var nextLine: BannerLine? {
        currentLine.flatMap { timeline.line(after: $0) }
    }

    private var isGlass: Bool { settings.background == .glass }

    var body: some View {
        ZStack {
            if isGlass {
                VisualEffectBackground()
            }
            lines
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { unlockPill }
        .animation(.easeInOut(duration: 0.2), value: settings.locked)
        .animation(.easeInOut(duration: 0.2), value: controller.hovering)
        .onChange(of: settings.layout) {
            controller.applyLayoutSize(animate: true)
        }
        .contextMenu { menu }
    }

    // MARK: - Lines

    private var lines: some View {
        VStack(spacing: 4) {
            if let line = currentLine {
                Text(line.text)
                    .font(.system(size: settings.fontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(isGlass ? 0.35 : 0.85), radius: isGlass ? 2 : 4, y: 1)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .id(line.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            if settings.layout == .double, let next = nextLine {
                Text(next.text)
                    .font(.system(size: settings.fontSize * 0.68, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .shadow(color: .black.opacity(isGlass ? 0.3 : 0.8), radius: isGlass ? 2 : 3, y: 1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 18)
                    .id("next-\(next.id)")
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: currentLine?.id)
        .animation(.easeInOut(duration: 0.25), value: nextLine?.id)
    }

    // MARK: - Unlock pill

    @ViewBuilder
    private var unlockPill: some View {
        if settings.locked && controller.hovering {
            Button {
                settings.locked = false
            } label: {
                Label("解锁位置", systemImage: "lock.open.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.plain)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .transition(.opacity)
        }
    }

    // MARK: - Context menu

    private var menu: some View {
        Group {
            Picker("布局", selection: $settings.layout) {
                Text("单行").tag(BannerSettings.Layout.single)
                Text("双行").tag(BannerSettings.Layout.double)
            }
            Picker("背景", selection: $settings.background) {
                Text("玻璃").tag(BannerSettings.Background.glass)
                Text("透明").tag(BannerSettings.Background.transparent)
            }
            Button("字号 +") { settings.fontSize = min(40, settings.fontSize + 2) }
            Button("字号 −") { settings.fontSize = max(14, settings.fontSize - 2) }
            Divider()
            Button(settings.locked ? "解锁位置" : "锁定位置（鼠标穿透）") {
                settings.locked.toggle()
                controller.applyLock()
            }
            Button("隐藏横幅") { controller.hide() }
        }
    }
}
