//
//  BannerPanel.swift
//  LyricBar
//
//  The floating lyrics banner: a borderless, non-activating panel that
//  floats above normal windows on every Space.
//
//  Interaction model (borrowed from the research on LyricGlow /
//  Lyrics-Plus): when locked the banner is click-through — a hover timer
//  watches the cursor and makes the banner interactive only while the
//  pointer is inside it, revealing a small unlock pill. When unlocked the
//  banner can be dragged by its background and re-locked from its menu.
//
//  Calm-technology rules: no lyric line (intro, outro, no lyrics) or more
//  than five seconds of pause fades the banner out; music (or a line)
//  brings it back instantly. A faded-out banner never intercepts clicks.
//
//  Every accessor is nil-safe: the widget's context menu may call into the
//  controller before start() has built the panel.
//

import AppKit
import Combine
import SwiftUI

final class BannerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class BannerController: ObservableObject {

    static let singleHeight: CGFloat = 72
    static let doubleHeight: CGFloat = 132
    static let defaultWidth: CGFloat = 720

    @Published private(set) var hovering = false

    private let store: PlayerStore
    private let settings: BannerSettings
    private let subtitles: SubtitleController
    private var panel: BannerPanel?
    private var timer: Timer?
    private var pausedSince: Date?
    private var fadeVisible = false

    init(store: PlayerStore, settings: BannerSettings, subtitles: SubtitleController) {
        self.store = store
        self.settings = settings
        self.subtitles = subtitles
    }

    // MARK: - Lifecycle

    func start() {
        guard panel == nil else { return }
        let initial = NSRect(x: 0, y: 0, width: Self.defaultWidth, height: Self.doubleHeight)
        let panel = BannerPanel(
            contentRect: initial,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.setFrameAutosaveName("LyricBarBanner")
        panel.alphaValue = 0

        let host = NSHostingView(rootView: BannerView(
            store: store,
            lyrics: store.lyrics,
            subtitles: subtitles,
            settings: settings,
            controller: self
        ))
        host.frame = initial
        panel.contentView = host

        self.panel = panel
        applyLayoutSize(animate: false)

        let visibleSomewhere = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
        if !visibleSomewhere || panel.frame.origin == .zero {
            placeDefault()
        }

        applyLock()
        panel.orderFrontRegardless()

        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func show() {
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func toggle() {
        guard let panel else {
            start()
            return
        }
        if panel.isVisible { hide() } else { show() }
    }

    /// Opens (and creates) the local lyrics folder in Finder.
    func openLyricsFolder() {
        NSWorkspace.shared.open(LocalLyrics.directory)
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    // MARK: - Sizing

    func applyLayoutSize(animate: Bool) {
        guard let panel else { return }
        let height = settings.layout == .double ? Self.doubleHeight : Self.singleHeight
        let width = settings.width.points
        var frame = panel.frame
        let top = frame.maxY
        let midX = frame.midX
        frame.size.height = height
        frame.origin.y = top - height
        if frame.size.width != width {
            // Keep the banner centered where the user parked it.
            frame.size.width = width
            frame.origin.x = midX - width / 2
        }
        panel.setFrame(frame, display: true, animate: animate)
    }

    private func placeDefault() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 64))
    }

    // MARK: - Hover & click-through

    private func tick() {
        guard let panel, panel.isVisible else { return }
        updateHover()
        syncVisibility()
    }

    private func updateHover() {
        guard let panel else { return }
        let inside = panel.frame.contains(NSEvent.mouseLocation)
        if inside != hovering {
            hovering = inside
            applyLock()
        }
    }

    /// Locked banners are click-through except while the pointer rests on
    /// them (so the unlock pill is clickable). Faded-out banners never
    /// intercept clicks, even when unlocked.
    func applyLock() {
        guard let panel else { return }
        panel.ignoresMouseEvents = !fadeVisible || (settings.locked && !hovering)
        panel.isMovableByWindowBackground = !settings.locked && fadeVisible
    }

    // MARK: - Pause / no-lyrics fade

    /// What's on the banner right now, per the chosen source: the timeline,
    /// the position it's looked up at, and whether content is playing.
    private var presentation: (timeline: LyricTimeline, position: Double, playing: Bool) {
        if settings.source == .subtitles, !subtitles.timeline.lines.isEmpty {
            return (subtitles.timeline, subtitles.displayPosition, subtitles.playing)
        }
        return (
            store.lyrics.timeline(duration: store.snapshot.duration),
            store.displayPosition + store.lyrics.offset,
            store.availability == .ready && store.snapshot.state == .playing
        )
    }

    private func syncVisibility() {
        let current = presentation
        if current.playing {
            pausedSince = nil
        } else if pausedSince == nil {
            pausedSince = Date()
        }
        let overduePause = pausedSince.map { Date().timeIntervalSince($0) > 5 } ?? false
        setFade(visible: current.timeline.line(at: current.position) != nil && !overduePause)
    }

    private func setFade(visible: Bool) {
        guard let panel, visible != fadeVisible else { return }
        fadeVisible = visible
        NSAnimationContext.runAnimationGroup { context in
            context.duration = visible ? 0.25 : 0.8
            context.allowsImplicitAnimation = true
            panel.animator().alphaValue = visible ? 1 : 0
        }
        if visible {
            panel.orderFrontRegardless()
        }
        applyLock()
    }
}
