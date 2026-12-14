//
//  BannerSettings.swift
//  LyricBar
//
//  UserDefaults-backed settings for the lyrics banner.
//

import Combine
import Foundation

final class BannerSettings: ObservableObject {

    enum Layout: String, CaseIterable, Hashable {
        case single
        case double
    }

    enum Background: String, CaseIterable, Hashable {
        case glass
        case transparent
    }

    @Published var layout: Layout {
        didSet { UserDefaults.standard.set(layout.rawValue, forKey: "bannerLayout") }
    }
    @Published var background: Background {
        didSet { UserDefaults.standard.set(background.rawValue, forKey: "bannerBackground") }
    }
    @Published var fontSize: Double {
        didSet { UserDefaults.standard.set(fontSize, forKey: "bannerFontSize") }
    }
    @Published var locked: Bool {
        didSet { UserDefaults.standard.set(locked, forKey: "bannerLocked") }
    }
    /// Double layout: second line shows an on-device translation of the
    /// current line when available, otherwise the next line.
    @Published var showTranslation: Bool {
        didSet { UserDefaults.standard.set(showTranslation, forKey: "bannerShowTranslation") }
    }

    init() {
        layout = Layout(rawValue: UserDefaults.standard.string(forKey: "bannerLayout") ?? "") ?? .double
        background = Background(rawValue: UserDefaults.standard.string(forKey: "bannerBackground") ?? "") ?? .glass
        fontSize = UserDefaults.standard.object(forKey: "bannerFontSize") as? Double ?? 22
        locked = UserDefaults.standard.object(forKey: "bannerLocked") as? Bool ?? false
        showTranslation = UserDefaults.standard.object(forKey: "bannerShowTranslation") as? Bool ?? true
    }
}
