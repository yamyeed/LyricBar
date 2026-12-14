//
//  BannerView.swift
//  LyricBar
//
//  The banner's SwiftUI content: one big current line plus a smaller
//  second line — the on-device translation of the current line (macOS 15+
//  Translation framework) when enabled and available, otherwise the next
//  line. Glass (vibrancy) or fully transparent surface; white text + soft
//  shadow keeps it readable over any wallpaper.
//

import AppKit
import NaturalLanguage
import SwiftUI
import Translation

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

    // Translation state (macOS 15+ only; harmless elsewhere).
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var translations: [String: String] = [:]

    private var timeline: LyricTimeline {
        switch store.lyrics.state {
        case .synced(let lines):
            return LyricTimeline(parsed: lines)
        default:
            return .empty
        }
    }

    private var currentLine: BannerLine? {
        timeline.line(at: store.displayPosition + store.lyrics.offset)
    }

    private var nextLine: BannerLine? {
        currentLine.flatMap { timeline.line(after: $0) }
    }

    private var isGlass: Bool { settings.background == .glass }

    private var translationText: String? {
        guard settings.showTranslation else { return nil }
        return translations[currentLine?.text ?? ""]
    }

    var body: some View {
        bannerContent
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { unlockPill }
            .animation(.easeInOut(duration: 0.2), value: settings.locked)
            .animation(.easeInOut(duration: 0.2), value: controller.hovering)
            .onChange(of: settings.layout) {
                controller.applyLayoutSize(animate: true)
            }
            .onChange(of: currentLine?.text) { _, text in
                prepareTranslation(for: text)
            }
            .onChange(of: store.snapshot.persistentID) { _, _ in
                translations.removeAll()
            }
            .contextMenu { menu }
    }

    // MARK: - Content

    @ViewBuilder
    private var bannerContent: some View {
        if settings.showTranslation, let config = translationConfig {
            base
                .translationTask(config) { session in
                    await runTranslation(session)
                }
        } else {
            base
        }
    }

    private var base: some View {
        ZStack {
            if isGlass {
                VisualEffectBackground()
            }
            lines
        }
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
            if settings.layout == .double {
                if let translation = translationText {
                    Text(translation)
                        .font(.system(size: settings.fontSize * 0.68, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .shadow(color: .black.opacity(isGlass ? 0.3 : 0.8), radius: isGlass ? 2 : 3, y: 1)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 18)
                        .id("tr-\(currentLine?.id ?? 0)")
                        .transition(.opacity)
                } else if let next = nextLine {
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: currentLine?.id)
        .animation(.easeInOut(duration: 0.25), value: nextLine?.id)
        .animation(.easeInOut(duration: 0.25), value: translationText)
    }

    // MARK: - Translation (macOS 15+, on-device)

    /// Arms a translation session for the current line. The session task
    /// translates the current line plus a look-ahead window, then resets
    /// the config to nil so the next batch re-arms it.
    private func prepareTranslation(for text: String?) {
        guard settings.showTranslation,
              let text, !text.isEmpty,
              translations[text] == nil
        else {
            if !settings.showTranslation { translationConfig = nil }
            return
        }
        guard let source = NLLanguageRecognizer.dominantLanguage(for: text) else { return }
        let target = Locale.Language(identifier: Locale.preferredLanguages.first ?? "zh-Hans")
        let sourceLang = Locale.Language(identifier: source.rawValue)
        guard sourceLang.languageCode?.identifier != target.languageCode?.identifier else { return }
        if translationConfig == nil {
            translationConfig = TranslationSession.Configuration(source: sourceLang, target: target)
        }
    }

    @available(macOS 15, *)
    private func runTranslation(_ session: TranslationSession) async {
        let pending = pendingTranslationTexts()
        for text in pending {
            do {
                let response = try await session.translate(text)
                translations[text] = response.targetText
            } catch {
                // Missing language pack or unsupported pair — stop retrying
                // until the language pair changes.
                translationConfig = nil
                return
            }
        }
        translationConfig = nil
    }

    /// The current line plus up to four upcoming lines that have no
    /// translation yet.
    private func pendingTranslationTexts() -> [String] {
        guard let current = currentLine else { return [] }
        guard let index = timeline.lines.firstIndex(where: { $0.id == current.id }) else { return [] }
        var pending: [String] = []
        for line in timeline.lines[index...] {
            if pending.count >= 5 { break }
            if translations[line.text] == nil, !pending.contains(line.text) {
                pending.append(line.text)
            }
        }
        return pending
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
            Toggle("第二行显示翻译", isOn: $settings.showTranslation)
            Button("字号 +") { settings.fontSize = min(40, settings.fontSize + 2) }
            Button("字号 −") { settings.fontSize = max(14, settings.fontSize - 2) }
            Divider()
            Button("歌词提前 0.5s") { store.lyrics.adjustOffset(by: -0.5) }
            Button("歌词延后 0.5s") { store.lyrics.adjustOffset(by: 0.5) }
            Button("重置偏移") { store.lyrics.resetOffset() }
            Divider()
            Button("打开歌词文件夹") { controller.openLyricsFolder() }
            Button(AppDelegate.shared?.expandedController.isVisible == true ? "收起歌词面板" : "展开歌词面板") {
                AppDelegate.shared?.expandedController.toggle()
            }
            Divider()
            Button(settings.locked ? "解锁位置" : "锁定位置（鼠标穿透）") {
                settings.locked.toggle()
                controller.applyLock()
            }
            Button("隐藏横幅") { controller.hide() }
        }
    }
}
