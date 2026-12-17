//
//  AppDelegate.swift
//  LyricBar
//
//  Owns the floating panel and app lifecycle. No Dock icon, no menu bar
//  item: everything lives in the widget's right-click menu, and reopening
//  the app (Spotlight, Launchpad) brings the widget back.
//

import AppKit
import SwiftUI
import Combine
import ServiceManagement

// MARK: - Widget sizes (the three official desktop-widget footprints)

enum WidgetSize: String, CaseIterable {
    case small, medium, large

    var dimensions: NSSize {
        switch self {
        case .small: return NSSize(width: 180, height: 180)
        case .medium: return NSSize(width: 360, height: 180)
        case .large: return NSSize(width: 360, height: 360)
        }
    }

    var label: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    static private(set) var shared: AppDelegate!

    let store = PlayerStore()
    let bannerSettings = BannerSettings()
    /// 全库歌词预取（横幅菜单手动触发，节流扫库写缓存）。
    let prewarmController = PrewarmController()
    /// Lazy: @MainActor init can't run in the nonisolated property-initializer
    /// context; first access is always on the main thread.
    private(set) lazy var subtitleController = SubtitleController()
    /// Created lazily so the widget's context menu (rendered before launch
    /// finishes) can reference it without force-unwrapping nil.
    private(set) lazy var bannerController = BannerController(store: store, settings: bannerSettings, subtitles: subtitleController)
    private(set) lazy var expandedController = ExpandedPanelController(store: store, settings: bannerSettings)

    /// Optional on purpose: external entry points (URL events, distributed
    /// notifications) can fire before `setUpPanel` — an IUO here crashed on
    /// exactly that race.
    private var panel: LyricBarPanel?
    /// True while waiting for Music to start (a login-item launch, or after
    /// Music quit with "hide when Music quits" enabled). Invisible until
    /// Music returns.
    private var dormant = false
    private var welcomeWindow: NSWindow?
    private var revealWork: DispatchWorkItem?
    private var musicTerminationWork: DispatchWorkItem?
    private var musicWasAvailable = false
    private var restoreWidgetWithMusic = true
    private var restoreBannerWithMusic = true
    private var restoreExpandedWithMusic = false
    private var cancellables = Set<AnyCancellable>()
    private var snapWork: DispatchWorkItem?
    private var suppressSnap = false
    /// URL events can arrive before `applicationDidFinishLaunching` builds
    /// the panel — handlers dereference it. Queue until setup completes.
    private var pendingURLs: [URL] = []
    private var readyForURLs = false

    /// The native desktop-widget grid, measured from macOS's own widgets:
    /// slots start 8 pt from the left, 41 pt from the top, on a 180 pt pitch.
    private let gridOrigin = NSPoint(x: 8, y: 41)
    private let gridPitch: CGFloat = 180

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        store.onHide = { [weak self] in self?.hideWidget() }
        store.onKeepOnTopChanged = { [weak self] onTop in
            self?.applyPlacement(floating: onTop)
        }
        store.onPositionLockChanged = { [weak self] locked in
            self?.panel?.isMovableByWindowBackground = !locked
        }

        UserDefaults.standard.register(defaults: ["showWelcomeAtLaunch": true])

        setUpMainMenu()
        setUpPanel()
        store.start()

        bannerController.start()
        // Subtitle polling idles until a subtitle file is loaded; the first
        // poll is what triggers macOS's QuickTime automation prompt.
        subtitleController.startPolling()

        // LyricBar's widget lives behind every window, so a silent launch looks
        // like nothing happened. Greet the user the first time (and after,
        // unless they opt out) — but never when macOS launches us at login.
        let defaults = UserDefaults.standard

        // Migrate the legacy registration flag before applying the Music
        // companion default below.
        if defaults.bool(forKey: "didSetupLoginItem") {
            try? SMAppService.mainApp.unregister()
            defaults.set(false, forKey: "didSetupLoginItem")
        }
        configureMusicCompanionIfNeeded()

        // Login-item launches stay invisible until Music actually starts —
        // a reboot should never pop windows the user didn't ask for.
        dormant = launchedAtLogin && store.availability == .musicNotRunning
        if dormant {
            hideForMusic()
        } else {
            let firstRun = defaults.object(forKey: "didShowWelcome") == nil
            if firstRun || (defaults.bool(forKey: "showWelcomeAtLaunch") && !launchedAtLogin) {
                defaults.set(true, forKey: "didShowWelcome")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.showWelcome()
                }
            }
        }

        // Wake up when Music becomes usable (covers both "Music launched
        // after us" and "Music was already running when the first poll
        // returned").
        store.$availability
            .receive(on: DispatchQueue.main)
            .sink { [weak self] availability in
                guard let self else { return }
                if availability == .musicNotRunning {
                    if self.musicWasAvailable { self.scheduleHideForMusic() }
                    self.musicWasAvailable = false
                } else {
                    self.musicWasAvailable = true
                    self.wakeForMusic()
                }
            }
            .store(in: &cancellables)
        store.onMusicLaunched = { [weak self] in
            self?.wakeForMusic()
        }
        // Follow the Music app's lifecycle as one companion: hide every
        // LyricBar panel shortly after Music quits, then restore exactly the
        // panels that were open when Music returns.
        store.onMusicTerminated = { [weak self] in
            self?.scheduleHideForMusic()
        }

        // Keep the window shadow in sync with the artwork-driven content.
        store.$artwork
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.panel?.invalidateShadow() }
            .store(in: &cancellables)

        // Drained last so every handler (dumpState, toggle, …) sees a fully
        // built panel even when the URL raced the launch.
        readyForURLs = true
        let queued = pendingURLs
        pendingURLs.removeAll()
        for url in queued { handle(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Launching LyricBar again (Spotlight, Launchpad, `open -a LyricBar`) while it's
    /// running brings the widget back — the recovery path now that there is
    /// no menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        musicTerminationWork?.cancel()
        musicTerminationWork = nil
        dormant = false
        revealWidget()
        showWelcome()
        return false
    }

    /// Hide the whole companion UI without terminating the process. The
    /// hidden login item is what lets Music bring everything back next time.
    private func scheduleHideForMusic() {
        guard UserDefaults.standard.object(forKey: "followMusicQuit") as? Bool ?? true,
              !dormant,
              musicTerminationWork == nil
        else { return }

        // Capture at the termination signal, not three seconds later when
        // panels may already have changed during the grace period.
        capturePanelsForMusic()
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  NSRunningApplication.runningApplications(withBundleIdentifier: MusicBridge.musicBundleID).isEmpty,
                  !self.dormant
            else { return }
            self.hideForMusic(captureVisibility: false)
        }
        musicTerminationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func capturePanelsForMusic() {
        restoreWidgetWithMusic = panel?.isVisible ?? false
        restoreBannerWithMusic = bannerController.isVisible
        restoreExpandedWithMusic = expandedController.isVisible
    }

    private func hideForMusic(captureVisibility: Bool = true) {
        musicTerminationWork?.cancel()
        musicTerminationWork = nil
        if captureVisibility { capturePanelsForMusic() }
        dormant = true
        panel?.orderOut(nil)
        bannerController.hide()
        expandedController.hide()
        welcomeWindow?.close()
    }

    private func wakeForMusic() {
        musicTerminationWork?.cancel()
        musicTerminationWork = nil
        guard dormant else { return }
        dormant = false
        if restoreWidgetWithMusic { panel?.orderFrontRegardless() }
        if restoreBannerWithMusic { bannerController.show() }
        if restoreExpandedWithMusic { expandedController.show() }
        store.pollNow()
    }

    /// True when launchd (the login item), rather than the user, started us.
    private var launchedAtLogin: Bool {
        (ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] ?? "0") != "0"
    }

    // MARK: - Welcome window

    func showWelcome() {
        if welcomeWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 520),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "LyricBar"
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: WelcomeView())
            welcomeWindow = window
        }
        NSApp.setActivationPolicy(.regular)
        welcomeWindow?.center()
        welcomeWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === welcomeWindow else { return }
        // Back to being a faceless desktop widget.
        DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
    }

    /// Brings the widget above every window for a few seconds, so the user can
    /// actually see where it is, then lets it sink back onto the desktop.
    func revealWidget() {
        guard let panel else { return }
        panel.orderFrontRegardless()
        store.pollNow()
        guard !store.keepOnTop else { return }

        revealWork?.cancel()
        panel.level = .floating
        panel.orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.applyPlacement(floating: self.store.keepOnTop)
        }
        revealWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    /// A minimal main menu, so the app behaves normally while the welcome
    /// window is up (⌘Q, ⌘W, Edit shortcuts).
    private func setUpMainMenu() {
        guard NSApp.mainMenu == nil else { return }
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About LyricBar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide LyricBar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit LyricBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }

    // MARK: - lyricbar:// URL scheme (scripting & automation)

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if readyForURLs { handle(url) } else { pendingURLs.append(url) }
        }
    }

    private func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "lyricbar" else { return }
        switch url.host?.lowercased() {
        case "show":
            showWidget()
        case "welcome":
            showWelcome()
        case "hide":
            hideWidget()
        case "toggle":
            toggleWidget()
        case "lyrics":
            store.showLyrics = true
            if panel?.isVisible != true { showWidget() }
        case "player":
            store.showLyrics = false
            if panel?.isVisible != true { showWidget() }
        case "banner":
            bannerController.toggle()
        case "banner-show":
            bannerController.show()
        case "banner-hide":
            bannerController.hide()
        case "expand":
            expandedController.show()
        case "collapse":
            expandedController.hide()
        case "playpause":
            store.togglePlayPause()
        case "next":
            store.nextTrack()
        case "previous", "prev":
            store.previousTrack()
        case "favorite":
            store.toggleFavorite()
        case "research":
            store.lyrics.nextVariant(for: store.snapshot)
        case "research-reset":
            store.lyrics.resetVariant(for: store.snapshot)
        case "retry":
            store.lyrics.retry(for: store.snapshot)
        case "export":
            store.lyrics.exportCurrentLyrics(for: store.snapshot)
        case "lock":
            store.positionLocked = true
        case "unlock":
            store.positionLocked = false
        case "top":
            // Scriptable escape hatch for the invisible-widget case: the
            // desktop layer hides behind app windows and full-screen
            // Spaces, so scripts must be able to pull it above everything.
            store.keepOnTop.toggle()
        case "quit":
            NSApp.terminate(nil)
        case "size":
            if let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name.lowercased() == "value" })?.value,
               let size = WidgetSize(rawValue: value.lowercased()) {
                setWidgetSize(size)
            }
        case "dump":
            dumpState()
        case "snapshot":
            snapshotWidget()
        case "move":
            moveWidget(url)
        default:
            break
        }
    }

    // MARK: - Panel

    private func setUpPanel() {
        let size = currentWidgetSize.dimensions
        let panel = LyricBarPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Published before configuration so applyPlacement and the move
        // observer below see it; the local keeps the setup nil-safe.
        self.panel = panel
        panel.store = store
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = !store.positionLocked
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.acceptsMouseMovedEvents = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        applyPlacement(floating: store.keepOnTop)

        let host = NSHostingView(rootView: RootView().environmentObject(store))
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        panel.setFrameAutosaveName("LyricBarPanelSquare")
        let visibleSomewhere = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
        if !visibleSomewhere || panel.frame.origin == .zero {
            placeDefault()
        }

        // Enforce the chosen fixed size and settle into the native grid.
        applyWidgetSize(currentWidgetSize, animate: false)

        // Snap into the grid whenever a drag ends, like real widgets do.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self] _ in
            self?.scheduleSnap()
        }

        panel.orderFrontRegardless()
    }

    func toggleWidget() {
        if panel?.isVisible == true {
            hideWidget()
        } else {
            showWidget()
        }
    }

    func showWidget() {
        panel?.orderFrontRegardless()
        store.pollNow()
    }

    func hideWidget() {
        panel?.orderOut(nil)
    }

    /// Desktop-widget placement: above macOS's own desktop widgets (+3;
    /// they sit at +2) yet far below every normal window. With `floating`
    /// the widget rides above all windows instead.
    private func applyPlacement(floating: Bool) {
        guard let panel else { return }
        if floating {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        }
    }

    /// Default home: bottom-left region of the desktop.
    private func placeDefault() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.minX + 24, y: visible.minY + 24))
    }

    // MARK: - Fixed sizes

    var currentWidgetSize: WidgetSize {
        WidgetSize(rawValue: UserDefaults.standard.string(forKey: "widgetSize") ?? "") ?? .large
    }

    func setWidgetSize(_ size: WidgetSize) {
        UserDefaults.standard.set(size.rawValue, forKey: "widgetSize")
        applyWidgetSize(size, animate: true)
    }

    private func applyWidgetSize(_ size: WidgetSize, animate: Bool) {
        guard let panel else { return }
        let dims = size.dimensions
        var frame = panel.frame
        let topY = frame.maxY
        frame.size = dims
        frame.origin.y = topY - dims.height
        setFrameQuietly(snappedToGrid(frame), animate: animate)
    }

    // MARK: - Native grid snapping

    private func snappedToGrid(_ frame: NSRect) -> NSRect {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return frame }
        let originX = screen.frame.minX + gridOrigin.x
        let fromTop = screen.frame.maxY - frame.maxY

        let column = max(0, round((frame.origin.x - originX) / gridPitch))
        let row = max(0, round((fromTop - gridOrigin.y) / gridPitch))

        var snapped = frame
        snapped.origin.x = originX + column * gridPitch
        snapped.origin.y = screen.frame.maxY - (gridOrigin.y + row * gridPitch) - frame.height

        // Never off the right edge (vertically the grid itself stays on
        // screen — macOS's own bottom row tucks slightly behind the Dock).
        if snapped.maxX > screen.frame.maxX - gridOrigin.x {
            snapped.origin.x = originX + max(0, floor((screen.frame.width - 2 * gridOrigin.x - frame.width) / gridPitch)) * gridPitch
        }
        return snapped
    }

    private func scheduleSnap() {
        guard !suppressSnap else { return }
        snapWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.snapNow() }
        snapWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func snapNow() {
        guard let panel else { return }
        let target = snappedToGrid(panel.frame)
        guard target != panel.frame else { return }
        setFrameQuietly(target, animate: true)
    }

    private func setFrameQuietly(_ frame: NSRect, animate: Bool) {
        suppressSnap = true
        panel?.setFrame(frame, display: true, animate: animate)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.suppressSnap = false
        }
    }

    // MARK: - Launch at login

    var launchesAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// First run after the companion-lifecycle feature opts into a hidden
    /// login item. The existing menu toggle can still disable it permanently.
    private func configureMusicCompanionIfNeeded() {
        let key = "musicCompanionConfigured"
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) == nil else { return }
        do {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
            guard SMAppService.mainApp.status == .enabled else { return }
            defaults.set(true, forKey: key)
        } catch {
            NSLog("LyricBar: automatic Music companion setup failed: \(error)")
        }
    }

    func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("LyricBar: launch-at-login toggle failed: \(error)")
        }
    }

    func openMusic() {
        store.openMusicApp()
    }

    // MARK: - lyricbar://move

    /// lyricbar://move?corner=topleft|topright|bottomleft|bottomright|center&margin=32
    /// lyricbar://move?x=40&y=60          (from the visible area's top-left)
    /// lyricbar://move?gx=8&gy=581&w=360&h=360   (global CGWindow-style frame)
    private func moveWidget(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let panel,
              let screen = panel.screen ?? NSScreen.main
        else { return }

        var params: [String: String] = [:]
        for item in components.queryItems ?? [] {
            params[item.name.lowercased()] = item.value ?? ""
        }

        let visible = screen.visibleFrame
        var size = panel.frame.size
        let margin = CGFloat(Double(params["margin"] ?? "") ?? 32)
        var origin = panel.frame.origin

        if let wText = params["w"], let w = Double(wText), w >= 100 {
            size.width = CGFloat(w)
        }
        if let hText = params["h"], let h = Double(hText), h >= 100 {
            size.height = CGFloat(h)
        }

        if let corner = params["corner"]?.lowercased() {
            switch corner {
            case "topleft":
                origin = NSPoint(x: visible.minX + margin, y: visible.maxY - size.height - margin)
            case "topright":
                origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin)
            case "bottomleft":
                origin = NSPoint(x: visible.minX + margin, y: visible.minY + margin)
            case "bottomright":
                origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.minY + margin)
            case "center":
                origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            default:
                break
            }
        }
        if let xText = params["x"], let x = Double(xText) {
            origin.x = visible.minX + CGFloat(x)
        }
        if let yText = params["y"], let y = Double(yText) {
            origin.y = visible.maxY - size.height - CGFloat(y)
        }

        if let primary = NSScreen.screens.first {
            if let gxText = params["gx"], let gx = Double(gxText) {
                origin.x = CGFloat(gx)
            }
            if let gyText = params["gy"], let gy = Double(gyText) {
                origin.y = primary.frame.maxY - CGFloat(gy) - size.height
            }
        }

        setFrameQuietly(NSRect(origin: origin, size: size), animate: false)
        panel.orderFrontRegardless()
    }

    // MARK: - Debug / scripting helpers

    private func dumpState() {
        let s = store.snapshot
        let lyricsDescription: String
        switch store.lyrics.state {
        case .idle: lyricsDescription = "idle"
        case .loading: lyricsDescription = "loading"
        case .synced(let lines): lyricsDescription = "synced(\(lines.count))"
        case .plain(let lines): lyricsDescription = "plain(\(lines.count))"
        case .instrumental: lyricsDescription = "instrumental"
        case .unavailable: lyricsDescription = "unavailable"
        }
        let payload: [String: Any] = [
            "availability": "\(store.availability)",
            "playback": "\(s.state)",
            "title": s.title,
            "artist": s.artist,
            "album": s.album,
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?",
            "lyricRequest": store.lyrics.loadedRequest.map { "\($0.title) · \(Int($0.duration))s · variant \($0.cacheKey == s.persistentID ? store.lyrics.variant : -1)" } ?? "none",
            "duration": s.duration,
            "position": store.displayPosition,
            "shuffle": s.shuffle,
            "repeat": s.repeatMode.rawValue,
            "volume": s.volume,
            "favorited": s.favorited,
            "hasArtwork": store.artwork != nil,
            "lyrics": lyricsDescription,
            "widgetVisible": panel?.isVisible ?? false,
            "musicDormant": dormant,
            "lyricsMode": store.showLyrics,
            "widgetSize": currentWidgetSize.rawValue,
            "keepOnTop": store.keepOnTop,
            "bannerVisible": bannerController.isVisible,
            "expandedVisible": expandedController.isVisible,
            "restoreWidgetWithMusic": restoreWidgetWithMusic,
            "restoreBannerWithMusic": restoreBannerWithMusic,
            "restoreExpandedWithMusic": restoreExpandedWithMusic,
            "bannerLocked": bannerSettings.locked,
            "lyricOffset": store.lyrics.offset,
            "launchesAtLogin": launchesAtLogin,
            "followMusicQuit": UserDefaults.standard.object(forKey: "followMusicQuit") as? Bool ?? true,
            "captureRect": captureRect()
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: "/tmp/lyricbar_state.json"))
        }
    }

    /// Renders the widget's own view hierarchy to /tmp/lyricbar_snapshot.png
    /// (retina scale, transparent rounded corners). No screen-recording
    /// permission needed — the app draws itself.
    private func snapshotWidget() {
        guard let panel,
              let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: "/tmp/lyricbar_snapshot.png"))
    }

    /// The widget's frame in top-left-origin screen coordinates,
    /// ready for `screencapture -R`.
    private func captureRect() -> [Double] {
        guard let panel, let screen = panel.screen ?? NSScreen.screens.first else { return [] }
        let frame = panel.frame
        let x = frame.origin.x - screen.frame.origin.x
        let y = screen.frame.maxY - frame.maxY
        return [x, y, frame.width, frame.height]
    }
}

// MARK: - Panel

/// Borderless, non-activating panel that hosts the widget.
final class LyricBarPanel: NSPanel {

    weak var store: PlayerStore?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// With the position locked, ⌘-drag still moves the widget —
    /// the same "explicit gesture" idea as macOS's widget edit mode.
    override func mouseDown(with event: NSEvent) {
        if let store, store.positionLocked, event.modifierFlags.contains(.command) {
            performDrag(with: event)
            return
        }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard let store else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 49:  // space
            store.togglePlayPause()
        case 123: // ←
            store.previousTrack()
        case 124: // →
            store.nextTrack()
        case 126: // ↑
            store.adjustVolume(by: 6)
        case 125: // ↓
            store.adjustVolume(by: -6)
        case 37:  // L
            store.showLyrics.toggle()
        case 3:   // F
            store.toggleFavorite()
        case 53:  // esc
            if store.showLyrics {
                store.showLyrics = false
            } else {
                orderOut(nil)
            }
        default:
            super.keyDown(with: event)
        }
    }
}
