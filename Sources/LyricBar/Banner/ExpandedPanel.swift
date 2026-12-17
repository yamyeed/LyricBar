//
//  ExpandedPanel.swift
//  LyricBar
//
//  The expanded lyrics panel: a multi-line, auto-scrolling lyric list with
//  click-to-seek (reusing the widget's LyricsView), over a blurred artwork
//  background. Toggled from the banner/widget menus or lyricbar://expand.
//
//  Nil-safe like BannerController: the widget's context menu may touch it
//  before the panel exists.
//

import AppKit
import Combine
import SwiftUI

final class ExpandedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class ExpandedPanelController: ObservableObject {

    static let panelSize = NSSize(width: 420, height: 520)

    private let store: PlayerStore
    private let settings: BannerSettings
    private var panel: ExpandedPanel?

    init(store: PlayerStore, settings: BannerSettings) {
        self.store = store
        self.settings = settings
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show() {
        if panel == nil { build() }
        guard let panel else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.allowsImplicitAnimation = true
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.allowsImplicitAnimation = true
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    // MARK: - Build

    private func build() {
        let size = Self.panelSize
        let panel = ExpandedPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setFrameAutosaveName("LyricBarExpanded")

        let host = NSHostingView(rootView: ExpandedLyricsView(settings: settings).environmentObject(store))
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        self.panel = panel

        // Default: centred above the banner (banner sits ~64 pt up).
        let visibleSomewhere = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
        if !visibleSomewhere || panel.frame.origin == .zero,
           let screen = panel.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameOrigin(
                NSPoint(x: visible.midX - size.width / 2, y: visible.minY + 150)
            )
        }
    }
}
