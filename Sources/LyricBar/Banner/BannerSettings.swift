//
//  BannerSettings.swift
//  LyricBar
//
//  UserDefaults-backed settings for the lyrics banner.
//

import Combine
import Foundation
import SwiftUI

final class BannerSettings: ObservableObject {

    enum Layout: String, CaseIterable, Hashable {
        case single
        case double
    }

    enum Background: String, CaseIterable, Hashable {
        case glass
        case transparent
    }

    /// Primary-line weight for the banner text.
    enum FontWeight: String, CaseIterable, Hashable {
        case regular, medium, semibold, bold

        var uiWeight: Font.Weight {
            switch self {
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            }
        }
    }

    /// Primary-line color presets (mapped to Color in the view layer).
    enum LyricColor: String, CaseIterable, Hashable {
        case white, yellow, pink, mint, sky
    }

    /// Banner width presets in points. `wide` matches the historical
    /// 720 pt default so existing installs keep their look.
    enum Width: String, CaseIterable, Hashable {
        case compact, standard, wide

        var points: CGFloat {
            switch self {
            case .compact: return 480
            case .standard: return 600
            case .wide: return 720
            }
        }
    }

    /// What the banner shows: the Music app's synced lyrics, or an external
    /// subtitle file positioned by QuickTime Player.
    enum Source: String, CaseIterable, Hashable {
        case lyrics
        case subtitles
    }

    /// Test hook: ephemeral defaults suite for round-trip tests.
    nonisolated(unsafe) static var defaultsOverride: UserDefaults?
    private static var defaults: UserDefaults { defaultsOverride ?? .standard }

    @Published var layout: Layout {
        didSet { Self.defaults.set(layout.rawValue, forKey: "bannerLayout") }
    }
    @Published var background: Background {
        didSet { Self.defaults.set(background.rawValue, forKey: "bannerBackground") }
    }
    @Published var fontSize: Double {
        didSet { Self.defaults.set(fontSize, forKey: "bannerFontSize") }
    }
    @Published var fontWeight: FontWeight {
        didSet { Self.defaults.set(fontWeight.rawValue, forKey: "bannerFontWeight") }
    }
    @Published var lyricColor: LyricColor {
        didSet { Self.defaults.set(lyricColor.rawValue, forKey: "bannerLyricColor") }
    }
    @Published var width: Width {
        didSet { Self.defaults.set(width.rawValue, forKey: "bannerWidth") }
    }
    @Published var source: Source {
        didSet { Self.defaults.set(source.rawValue, forKey: "bannerSource") }
    }
    @Published var locked: Bool {
        didSet { Self.defaults.set(locked, forKey: "bannerLocked") }
    }
    /// Double layout: second line shows an on-device translation of the
    /// current line when available, otherwise the next line.
    @Published var showTranslation: Bool {
        didSet { Self.defaults.set(showTranslation, forKey: "bannerShowTranslation") }
    }

    init() {
        layout = Layout(rawValue: Self.defaults.string(forKey: "bannerLayout") ?? "") ?? .double
        background = Background(rawValue: Self.defaults.string(forKey: "bannerBackground") ?? "") ?? .glass
        fontSize = Self.defaults.object(forKey: "bannerFontSize") as? Double ?? 22
        fontWeight = FontWeight(rawValue: Self.defaults.string(forKey: "bannerFontWeight") ?? "") ?? .semibold
        lyricColor = LyricColor(rawValue: Self.defaults.string(forKey: "bannerLyricColor") ?? "") ?? .white
        width = Width(rawValue: Self.defaults.string(forKey: "bannerWidth") ?? "") ?? .wide
        source = Source(rawValue: Self.defaults.string(forKey: "bannerSource") ?? "") ?? .lyrics
        locked = Self.defaults.object(forKey: "bannerLocked") as? Bool ?? false
        showTranslation = Self.defaults.object(forKey: "bannerShowTranslation") as? Bool ?? true
    }
}
