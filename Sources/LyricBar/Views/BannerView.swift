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
    /// Observed directly so lyric arrivals and the variant counter render
    /// immediately instead of waiting for the next playback tick.
    @ObservedObject var lyrics: LyricsController
    @ObservedObject var subtitles: SubtitleController
    @ObservedObject var settings: BannerSettings
    @ObservedObject var controller: BannerController

    // Translation state (macOS 15+ only; harmless elsewhere).
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var translations: [String: String] = [:]
    /// Language pairs whose session failed (missing pack, unsupported
    /// pair) — remembered so arm attempts stop instead of failing again
    /// on every line.
    @State private var unavailablePairs: Set<String> = []
    /// Brief success feedback for the export menu item.
    @State private var exportSucceeded = false

    /// True when the banner is currently showing the external-subtitle
    /// source (a file is loaded and the user picked 字幕 mode).
    private var isSubtitleMode: Bool {
        settings.source == .subtitles && !subtitles.timeline.lines.isEmpty
    }

    private var timeline: LyricTimeline {
        isSubtitleMode ? subtitles.timeline : lyrics.timeline(duration: store.snapshot.duration)
    }

    /// The position the timeline is looked up at — QuickTime for subtitles,
    /// Music (plus the per-track lyric offset) otherwise.
    private var displayPosition: Double {
        isSubtitleMode ? subtitles.displayPosition : store.displayPosition + lyrics.offset
    }

    private var currentLine: BannerLine? {
        timeline.line(at: displayPosition)
    }

    private var nextLine: BannerLine? {
        currentLine.flatMap { timeline.line(after: $0) }
    }

    private var isGlass: Bool { settings.background == .glass }

    /// Primary-line color preset → SwiftUI color.
    private var lyricColor: Color {
        switch settings.lyricColor {
        case .white: return .white
        case .yellow: return Color(red: 1.0, green: 0.84, blue: 0.04)
        case .pink: return Color(red: 1.0, green: 0.42, blue: 0.62)
        case .mint: return Color(red: 0.40, green: 0.94, blue: 0.72)
        case .sky: return Color(red: 0.42, green: 0.72, blue: 1.0)
        }
    }

    private var translationText: String? {
        guard settings.showTranslation else { return nil }
        guard let text = currentLine?.text else { return nil }
        return translations[LyricTranslator.key(for: text)]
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
            .onChange(of: settings.width) {
                controller.applyLayoutSize(animate: true)
            }
            // initial: true translates the line that is already on screen
            // when the banner (re)appears, not just later line changes.
            .onChange(of: currentLine?.text, initial: true) { _, text in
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
                if let words = line.words, !words.isEmpty {
                    FlowLayout(spacing: 0) {
                        ForEach(words) { word in
                            KaraokeWord(
                                word: word,
                                position: displayPosition,
                                fontSize: settings.fontSize,
                                weight: settings.fontWeight.uiWeight,
                                color: lyricColor
                            )
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18)
                    .shadow(color: .black.opacity(isGlass ? 0.35 : 0.85), radius: isGlass ? 2 : 4, y: 1)
                    .id(line.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    Text(line.text)
                        .font(.system(size: settings.fontSize, weight: settings.fontWeight.uiWeight))
                        .foregroundStyle(lyricColor)
                        .shadow(color: .black.opacity(isGlass ? 0.35 : 0.85), radius: isGlass ? 2 : 4, y: 1)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .id(line.id)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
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

    /// The locale language translations aim at — the user's primary
    /// system language.
    private var translationTarget: Locale.Language {
        Locale.Language(identifier: Locale.preferredLanguages.first ?? "zh-Hans")
    }

    /// Arms a translation session for the current line. The session task
    /// translates the current line plus a look-ahead window, then resets
    /// the config to nil so the next batch re-arms it.
    private func prepareTranslation(for text: String?) {
        guard settings.showTranslation else {
            translationConfig = nil
            return
        }
        let text = LyricTranslator.key(for: text ?? "")
        guard LyricTranslator.isTranslatable(text),
              translations[text] == nil
        else { return }
        guard let detected = NLLanguageRecognizer.dominantLanguage(for: text) else { return }
        let sourceLang = Locale.Language(identifier: detected.rawValue)
        let target = translationTarget
        guard sourceLang.languageCode?.identifier != target.languageCode?.identifier else { return }
        guard !unavailablePairs.contains(LyricTranslator.pairKey(source: sourceLang, target: target)) else { return }
        if translationConfig == nil {
            translationConfig = TranslationSession.Configuration(source: sourceLang, target: target)
        }
    }

    @available(macOS 15, *)
    private func runTranslation(_ session: TranslationSession) async {
        defer { translationConfig = nil }
        guard let source = translationConfig?.source else { return }
        let pending = pendingTranslationTexts(source: source)
        for text in pending {
            do {
                let response = try await session.translate(text)
                translations[text] = response.targetText
            } catch {
                if Task.isCancelled || error is CancellationError {
                    // 配置被替换/开关关闭导致的取消不是失败——新会话会
                    // 正常接管，不要把语言对记成永久不可用。
                    break
                }
                // 配置被替换/翻译开关关闭导致的取消不是失败——新会话
                // 会正常接管，不要把语言对记成永久不可用。
                break
            } catch {
                // Missing language pack or unsupported pair — stop retrying
                // and remember the pair so later lines don't re-arm the
                // same doomed session.
                unavailablePairs.insert(LyricTranslator.pairKey(source: source, target: translationTarget))
                break
            }
        }
    }

    /// The current line plus up to four upcoming lines that still need a
    /// translation in this session's language.
    private func pendingTranslationTexts(source: Locale.Language) -> [String] {
        guard let current = currentLine,
              let index = timeline.lines.firstIndex(where: { $0.id == current.id })
        else { return [] }
        return LyricTranslator.pendingTexts(
            startingAt: index,
            in: timeline.lines,
            cached: Set(translations.keys),
            source: source
        )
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

    private var variantMenuTitle: String {
        lyrics.variant > 0 ? "换一版歌词（第 \(lyrics.variant + 1) 版）" : "换一版歌词"
    }

    private var menu: some View {
        Group {
            Picker("显示", selection: $settings.source) {
                Text("音乐歌词").tag(BannerSettings.Source.lyrics)
                Text("视频字幕").tag(BannerSettings.Source.subtitles)
            }
            if settings.source == .subtitles {
                Button(subtitles.fileURL == nil ? "选择字幕文件…" : "换字幕文件…") {
                    subtitles.openFilePicker()
                }
                if case .failed(let reason) = subtitles.state {
                    Button("字幕加载失败：\(reason)") {}
                        .disabled(true)
                } else if case .loaded(let name, let cues) = subtitles.state {
                    Button("\(name)（\(cues) 条）") {}
                        .disabled(true)
                }
            }
            Picker("布局", selection: $settings.layout) {
                Text("单行").tag(BannerSettings.Layout.single)
                Text("双行").tag(BannerSettings.Layout.double)
            }
            Picker("宽度", selection: $settings.width) {
                Text("紧凑").tag(BannerSettings.Width.compact)
                Text("标准").tag(BannerSettings.Width.standard)
                Text("加宽").tag(BannerSettings.Width.wide)
            }
            Picker("背景", selection: $settings.background) {
                Text("玻璃").tag(BannerSettings.Background.glass)
                Text("透明").tag(BannerSettings.Background.transparent)
            }
            Toggle("显示翻译", isOn: $settings.showTranslation)
            Button("字号 +") { settings.fontSize = min(40, settings.fontSize + 2) }
            Button("字号 −") { settings.fontSize = max(14, settings.fontSize - 2) }
            Menu("文字样式") {
                Picker("字重", selection: $settings.fontWeight) {
                    Text("常规").tag(BannerSettings.FontWeight.regular)
                    Text("中等").tag(BannerSettings.FontWeight.medium)
                    Text("半粗").tag(BannerSettings.FontWeight.semibold)
                    Text("粗").tag(BannerSettings.FontWeight.bold)
                }
                Picker("颜色", selection: $settings.lyricColor) {
                    Text("白").tag(BannerSettings.LyricColor.white)
                    Text("黄").tag(BannerSettings.LyricColor.yellow)
                    Text("粉").tag(BannerSettings.LyricColor.pink)
                    Text("薄荷").tag(BannerSettings.LyricColor.mint)
                    Text("天蓝").tag(BannerSettings.LyricColor.sky)
                }
            }
            Divider()
            let offsetLabel = isSubtitleMode ? "字幕" : "歌词"
            Button("\(offsetLabel)提前 0.5s") {
                if isSubtitleMode { subtitles.adjustOffset(by: -0.5) } else { lyrics.adjustOffset(by: -0.5) }
            }
            Button("\(offsetLabel)延后 0.5s") {
                if isSubtitleMode { subtitles.adjustOffset(by: 0.5) } else { lyrics.adjustOffset(by: 0.5) }
            }
            Button("重置偏移") {
                if isSubtitleMode { subtitles.resetOffset() } else { lyrics.resetOffset() }
            }
            Divider()
            if !isSubtitleMode {
                Button("重新加载歌词") {
                    lyrics.retry(for: store.snapshot)
                }
            }
            Button(variantMenuTitle) {
                lyrics.nextVariant(for: store.snapshot)
            }
            if lyrics.variant > 0 {
                Button("恢复最佳匹配") { lyrics.resetVariant(for: store.snapshot) }
            }
            if lyrics.canExportLyrics {
                Button(exportSucceeded ? "✓ 已导出到本地库" : "导出歌词到本地库") {
                    let ok = lyrics.exportCurrentLyrics(for: store.snapshot)
                    exportSucceeded = ok
                    if ok {
                        Task {
                            try? await Task.sleep(for: .seconds(2.5))
                            exportSucceeded = false
                        }
                    }
                }
            }
            Divider()
            Button("打开歌词文件夹") { controller.openLyricsFolder() }
            if let prewarm = AppDelegate.shared?.prewarmController {
                if prewarm.isRunning {
                    Button("停止预取全库歌词") { prewarm.stop() }
                    if let p = prewarm.progress {
                        Button("预取中 \(p.done)/\(p.total)（命中 \(p.fetched)·无词 \(p.missed)）：\(p.current)") {}
                            .disabled(true)
                    }
                } else {
                    Button("预取全库歌词（节流后台跑）") { prewarm.start() }
                }
            }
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

// MARK: - Word karaoke

private struct KaraokeWord: View {

    let word: WordTiming
    let position: Double
    let fontSize: CGFloat
    let weight: Font.Weight
    let color: Color

    /// How far the word has been sung, 0…1. Playback ticks at 4 Hz, so the
    /// value jumps in steps — the linear animation below eases between the
    /// steps, which reads as a continuous Apple-Music-style fill.
    private var fill: CGFloat {
        guard word.end > word.start else { return position >= word.end ? 1 : 0 }
        return min(1, max(0, CGFloat((position - word.start) / (word.end - word.start))))
    }

    var body: some View {
        Text(word.text)
            .font(.system(size: fontSize, weight: weight))
            .foregroundStyle(color.opacity(0.42))
            .overlay(alignment: .leading) {
                Text(word.text)
                    .font(.system(size: fontSize, weight: weight))
                    .foregroundStyle(color)
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: fill, anchor: .leading)
                    }
            }
            .animation(.linear(duration: 0.26), value: fill)
    }
}

// MARK: - Flow layout (wraps karaoke words across lines)

private struct FlowLayout: Layout {

    var spacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                maxRowWidth = max(maxRowWidth, x)
                x = 0
                y += rowHeight
                rowHeight = 0
            }
            x += size.width
            rowHeight = max(rowHeight, size.height)
        }
        maxRowWidth = max(maxRowWidth, x)
        return CGSize(width: proposal.width ?? maxRowWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = max(0, bounds.width)
        var rows: [[Int]] = []
        var rowWidths: [CGFloat] = []
        var rowHeights: [CGFloat] = []
        var currentRow: [Int] = []
        var x: CGFloat = 0
        var rowHeight: CGFloat = 0

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                rows.append(currentRow)
                rowWidths.append(x)
                rowHeights.append(rowHeight)
                currentRow = []
                x = 0
                rowHeight = 0
            }
            currentRow.append(index)
            x += size.width
            rowHeight = max(rowHeight, size.height)
        }
        if !currentRow.isEmpty {
            rows.append(currentRow)
            rowWidths.append(x)
            rowHeights.append(rowHeight)
        }

        var y = bounds.minY
        for (rowIndex, row) in rows.enumerated() {
            var x = bounds.minX + (bounds.width - rowWidths[rowIndex]) / 2
            for subviewIndex in row {
                let size = subviews[subviewIndex].sizeThatFits(.unspecified)
                subviews[subviewIndex].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: .unspecified
                )
                x += size.width + spacing
            }
            y += rowHeights[rowIndex]
        }
    }
}
