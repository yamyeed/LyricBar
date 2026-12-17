# Changelog

## Unreleased

- **全库歌词预取** — 横幅菜单新增「预取全库歌词」：枚举 Music 资料库，
  按 2.5s/曲节流逐首查询并写入磁盘缓存；已缓存的自动跳过（中断/重启
  续传），之后的播放直接命中本地缓存。预取只覆盖志愿库已收录的曲目，
  两库都没有的歌仍走 CONTRIBUTING-LYRICS 流程。

## 0.1.8 — 2026-12-17

- **Lookup robustness audit hardening** — cache gate checks duration for
  synced entries too (a stale synced record could stick forever); cache
  hits pass through the demotion rule; translation cancellation no longer
  marks a language pair permanently unavailable; the duration/metadata
  self-heal is bounded to 3 attempts per pid; search-pool widening stops
  after a 12s budget; dedupe keys include the content class; lookup
  tracing logs compact state summaries and rotates at 512 KB.

- **Merged search pools** — queries ran "first non-empty pool wins", so an
  artist-locked Simplified pool whose only synced record was a different
  edit (demoted to an estimate) shadowed a Traditional pool holding an
  exact-duration synced match for the same song (observed on 刻不容缓:
  245.65s live demoted while 256s synced sat unqueried). All pools now
  merge, dedupe, and rank together; widening stops early once an
  exact-duration sync shows up.
- **Artist-script folding and cover fallback** — 愛一個人 was indexed under
  容祖兒 (Traditional) while Apple Music reports 容祖儿&李克勤
  (Simplified); the search folded the title's script but not the artist's,
  so the lookup missed and the banner faded away. Queries now fold both
  fields in every combination, and a final title-only tier catches songs
  indexed under the original performer of a cover (duration ranking and
  the demotion rule still guard against wrong-version matches).
- **Consistency hardening at the source** — the player snapshot now takes
  `properties of current track` in a single Apple Event (per-property
  queries re-resolved the lazy track reference and could return a mixed
  name/duration row across a track switch); the widget panel is optional
  end to end instead of an IUO (URL events racing the launch could
  force-unwrap nil); and `lyricbar://dump` now reports the app version
  plus the live lyric-request context, so stale binaries and poisoned
  lookups are visible at a glance.
- **Stale-duration self-heal** — during a track switch AppleScript's lazy
  `current track` reference can return a mixed row (new title, previous
  track's duration); the lookup then froze that duration for the whole
  song, poisoning duration-proximity ranking and demotion (observed:
  一千个世纪的 302.147 persisted minutes into 达尔文). The store now
  re-runs the lookup when a real duration arrives, and the disk cache
  stops trusting entries whose own metadata no longer describes the track
  (poisoned entries used to block even manual retry).
- **`lyricbar://quit`** — scriptable exit; `lyricbar://player` now also
  reveals the widget, mirroring `lyricbar://lyrics`.
- **Simplified ↔ Traditional title search** — LRCLIB indexes many Chinese
  entries only under Traditional characters, so Simplified titles from
  Apple Music (达尔文) came back empty and the banner faded away on songs
  whose lyrics clearly exist (達爾文: JJ Lin 246s synced). Titles are now
  queried in both scripts after the bracket-stripped variants.
- **Estimated-timeline honesty** — when a track only has plain-text lyrics
  (LRCLIB has no synced source; wrong-duration versions are demoted on
  purpose), the expanded panel header now says 未找到同步歌词 · 时间轴为估算
  instead of silently scrolling an estimate that can't match the singer.
- **`lyricbar://top`** — scriptable toggle for 悬浮在最上层, and the state
  dump now reports `keepOnTop`. The desktop layer intentionally hides
  behind app windows and full-screen Spaces (like Apple's own desktop
  widgets), so scripts needed a way to pull the widget back above
  everything.
- **Expanded lyrics panel gains translation** — with 显示翻译 enabled, every
  line in the expanded panel shows its on-device translation under the
  original text. The whole song translates in one pass, playing line first;
  sections in another language (guest verses) get their own batch once
  playback reaches them. The widget's own lyrics view stays untouched.
- **Banner translation quality pass** — the line already on screen when the
  banner (re)appears is translated immediately instead of waiting for the
  next line change; symbol-only lines (♪, ——, bare numbers) are skipped and
  keep the next-line fallback; a language pair with a missing pack is
  remembered instead of failing again on every line; and the look-ahead
  batch only picks lines in the session's own language, so mixed-language
  songs no longer abort a batch mid-way.

## 0.1.7 — 2026-12-17

- **Find lyrics behind Apple Music title suffixes** — when an exact LRCLIB
  search returns nothing, LyricBar now retries without trailing soundtrack /
  version bracket groups (full-width brackets included). This fixes tracks
  such as 八三夭's “想见你想见你想见你 (电视剧《想见你》片尾曲)”, whose base
  title has synced LRCLIB matches even though the full Apple Music title has
  none.
- **Full Music companion lifecycle** — a one-time hidden login-item setup
  lets LyricBar wait for Music after login. Opening Music restores the
  widget, banner and expanded panel if they were previously visible;
  quitting Music hides all three after a short grace period. Both the login
  item and the quit-following behavior remain user-configurable.
- **Recover missing lyrics without changing tracks** — the unavailable state
  now explains that Apple Music's own lyrics status is independent, and
  offers Retry and the local LRC folder. The banner menu and
  `lyricbar://retry` can also re-run the current lookup after a transient
  network failure or after adding a local file.

## 0.1.6 — 2026-12-15

- **External subtitles for local video (v1)** — the banner can now ride
  QuickTime Player instead of Music: pick an **SRT / WebVTT** file from the
  new 显示 → 视频字幕 source and the banner renders it with the same
  fades, second-line preview and per-file timing offset as lyrics. QuickTime
  supplies the front document's position (AppleScript, first poll triggers
  the standard automation prompt); cues hold until the next one so short
  gaps never flicker. The expanded panel and translation for cues stay
  lyrics-only for now — translation of cue text actually works already.
  Browser video remains out of reach (no public position API).
- **Banner appearance controls** — the banner menu gains **宽度** (紧凑 /
  标准 / 加宽, re-centered in place when changed) and a **文字样式**
  submenu with **字重** (常规→粗) and **颜色** (白/黄/粉/薄荷/天蓝) presets
  for the primary line, karaoke fill included. All persist; 加宽 (720 pt)
  keeps the historical default so existing installs look unchanged.

## 0.1.5 — 2026-12-15

- **Export lyrics to the local library** — the banner menu gains **导出歌词
  到本地库**: whatever is showing (any re-search variant, synced or plain)
  is written to `~/Library/Application Support/LyricBar/Lyrics/<title> -
  <artist>.lrc` and wins over every online source from the next load — the
  permanent fix after 换一版歌词 found the right match. Word-level timing
  does not round-trip (the export is line-level LRC); plain text exports
  as-is. Also `lyricbar://export`.
- **Fix — local plain-text lyrics were ignored**: a timestamp-less .lrc in
  the local library parsed to zero synced lines and surfaced as "no
  lyrics"; it now rides the plain path and shows up like any unsynced text.
- **Re-search lyrics** — a wrong auto-match (cover, live edit, remix) can
  now be stepped past: the banner menu gains **换一版歌词** (plus **恢复最佳
  匹配** to go back), which shows the next LRCLIB candidate. Alternate picks
  bypass the local library, disk cache and AMLL, and are never cached, so
  the automatic match stays intact for next time. Also available as
  `lyricbar://research` / `lyricbar://research-reset`.
- The banner now observes the lyrics controller directly — lyric arrivals
  render immediately instead of riding the next playback tick.
- **Dead code removed** — the M0 fork deleted the WidgetKit extension but
  the app kept publishing into its command channel: the distributed
  command notification, `command.txt` plumbing, `WidgetCenter` timeline
  reloads and the widget kind are gone. Shared-container persistence now
  serves only what still reads it: ghost mode.

## 0.1.4 — 2026-12-15

- **Fix — synced-lyrics auto-follow**: the big lyrics view (widget lyrics
  mode and the expanded panel) now actually scrolls with playback. The old
  `ScrollViewReader.scrollTo` call silently no-oped in the hosted panels;
  replaced with the declarative `scrollPosition(id:)` API. Auto-follow
  pauses while you scroll by hand and resumes ~2.5 s after you stop.
- The lyrics view now honours the per-track timing offset (same lookup as
  the banner), including click-to-seek.
- **Plain lyrics get an estimated banner rotation**: when only unsynced
  text is available (no LRC/TTML anywhere), the banner no longer sits
  blank — lines are spread evenly across the track and rotate with
  playback (the per-track offset nudges the estimate too). Banner
  visibility uses the same timeline, so unsynced songs stay visible.
- **Plain lyrics now follow in the big view too**: the same even-spread
  estimate drives the expanded panel and widget lyrics mode — the estimated
  current line highlights, the list follows it, and every line is
  click-to-seek. Paragraph gaps survive as untimed spacers (the old static
  plain-lyrics list is gone).
- **Karaoke fill is progressive**: banner word-timing now lights each word
  with a left-to-right fill (Apple Music style) instead of an abrupt
  opacity flip; playback's 4 Hz ticks are eased into a continuous sweep.
- **Perf — timeline memoized**: the banner rebuilt its whole lyric timeline
  on every playback tick (4 Hz) and again on the hover timer (6.7 Hz),
  including re-spreading the plain-text estimate each time. The timeline is
  now cached in `LyricsController` and only rebuilt when the state or the
  track duration actually changes.
- `make test` target added; `make app` no longer stamps the stale 0.1.0
  version (now 0.1.4). README rewritten for LyricBar — real menus, real
  `lyricbar://` commands, real cache paths and bundle id (it still spoke
  Rota's install steps and `rota://` scheme).
- GitHub packaging: CI workflow (tests + release build on macOS 15, app
  artifact) and a tag-triggered release workflow that publishes the
  `LyricBar-x.y.z-macOS.zip`. LICENSE credits both upstream and this fork.

## 0.1.3 — 2026-12-14

- No longer registers itself as a login item on first run; previous
  builds' registration is removed on update (launch is opt-in now).
- Optional **hidden launch-at-login**: invisible until Music starts, then
  the widget and banner appear (widget menu toggle).
- **Follows the Music app lifecycle**: LyricBar quits ~3 s after Music
  quits (widget menu toggle, on by default).

## 0.1.2 — 2026-12-14

- **M4 — word-level karaoke**: lyrics now come from the AMLL TTML database
  (`api.amll.dev`, Apple-Music-style per-word timing) ahead of LRCLIB; the
  banner lights up each word as it's sung (flow layout wraps long lines).
  Falls back to line-level LRC display when a song has no TTML.
- SwiftPM test target (`swift test`) covering TTML parsing (real-world
  AMLL shape, x-bg / x-translation skipping), timeline lookup, LRC
  timestamps and path sanitizing.

## 0.1.1 — 2026-12-14

- **M1 — lyrics banner window**: single/double-line floating banner with
  glass (HUD vibrancy) or transparent background, hover-driven
  click-through with an unlock pill, drag-to-move when unlocked, and
  automatic fade-out after 5 s of pause or when no line is active.
- **M2 — lyrics power-ups**: local LRC library
  (`~/Library/Application Support/LyricBar/Lyrics`, beats every online
  source), per-track timing offset from the banner menu, and an on-device
  translation line (macOS Translation framework) replacing the next-line
  preview when enabled.
- Minimum macOS bumped to 15 (Translation framework requirement).
- Diagnostics: `lyricbar://dump` now reports banner visibility, lock state
  and the current lyric offset.

## 0.1.0 — 2026-12-14

- Fork of [Rota](https://github.com/aalemoro/Rota) 2.3.0 (MIT, © Alessandro Gaudio), renamed **LyricBar**.
- New identity: bundle id `app.lyricbar.macos`, app group `group.app.lyricbar.macos`, URL scheme `lyricbar://`.
- Removed the WidgetKit extension and upstream distribution scripts (git history keeps them).
- Next (M1): single/double-line lyrics banner window with lock + click-through and pause fade-out.

## 2.3.0 (App Store build) — 2026-08-04

- 🎨 **New app icon** — a pixel-art eighth note, black on white with a single
  accent pixel. The source is `design/logo.svg`; `design/gen_icon.py`
  regenerates the whole macOS iconset and `design/logo.png`.
- 👋 **Welcome window** — the widget lives behind every window, so a first
  launch used to look like nothing happened. Rota now opens a small welcome
  screen on first run (and whenever you reopen it, or via `rota://welcome`),
  and lifts the widget above everything for a few seconds so you can see
  where it is.
- 🏬 **Mac App Store packaging** — `scripts/mas_package.sh` builds, signs
  (sandbox entitlements + App Group) and produces a signed `.pkg` ready for
  Transporter; the build number (`BUILD` in the Makefile, `CFBundleVersion`)
  is now separate from the marketing version.

## 2.3.0 — 2026-07-25

- 👻 **Ghost mode** — with Music closed, the widget keeps showing the last
  album cover instead of an empty card. Hover shows a single **Resume**
  button that launches Music and picks up where you left off.
- ▶️ **Reliable start-from-widget** — pressing play with Music closed (or
  stopped with an empty queue) now launches Music and keeps nudging it until
  playback actually starts; the gallery widget's buttons benefit too.
- 🍺 **Homebrew install**: `brew install --cask aalemoro/tap/rota`.
- 🌐 Project website: https://aalemoro.github.io/Rota/

## 2.2.0 — 2026-07-25

Behaves like an official desktop widget now.

- 📐 **Three fixed sizes** — small (180), medium (360×180), large (360×360),
  matching macOS's own widget footprints. Pick from right-click → *Widget
  Size*; free-form resizing is gone. The layout adapts to each size.
- 🧲 **Grid snapping** — drag the widget and it settles into the native
  desktop-widget grid slots, exactly like the system ones.
- 🖼 **Artwork always resolves** — when a streaming track exposes no cover
  through the Music app, Rota fetches it from Apple's public iTunes Search
  API automatically.
- 🚫 **Removed the red close dot** and **the menu bar icon** — the widget is
  chrome-free like the official ones. Everything (sizes, lyrics, login,
  hide, quit) lives in the right-click menu; reopen Rota from Spotlight to
  bring the widget back after hiding it.

## 2.1.0 — 2026-07-25

- 🧩 **Real WidgetKit widget** — add *Rota → Now Playing* from macOS's widget
  gallery (right-click the desktop → Edit Widgets). Small, medium and large
  sizes with working play/pause, next/previous and favourite buttons.
- 🖼 **Hover-only chrome** — at rest the desktop widget shows *just* the album
  cover, like a photo widget; title, seek bar and controls fade in on hover.
- 🧊 **Native behaviours** — position locked by default (⌘-drag to move),
  drawn above macOS's own desktop widgets, pixel-exact placement via
  `rota://move` (corners, coordinates, or a full `gx/gy/w/h` frame).
- 🔁 **Launch at login** registered automatically on first run, so the widget
  is simply there after every reboot.
- ⬆️ Requires macOS 14+ (interactive widgets).

## 2.0.0 — 2026-07-25

Complete rewrite. 🎉

**Why:** v1 was built on MusicKit's `ApplicationMusicPlayer`, which is unreliable
on macOS outside of App Store distribution (authorization flows, entitlement and
App Group requirements, widget extensions that silently fail to control
playback). In practice the app didn't work when installed from source.

**What changed:**

- 🪟 Rota is now a **floating desktop widget** — a borderless, always-available
  mini player styled after Apple Music's own MiniPlayer.
- 🔌 Playback control now uses a direct **Apple Events bridge** to the Music
  app (the same proven approach used by established third-party mini players).
  No sign-in, no entitlements, no App Groups — it just works with whatever
  Apple Music is playing.
- 🎤 **New synced-lyrics mode** powered by LRCLIB, with karaoke-style
  highlighting, auto-scroll and click-to-seek.
- 🖱 Draggable seek bar, shuffle / repeat, volume, favourite, keyboard
  shortcuts, menu bar controls, launch at login.
- 📦 Build simplified to a pure SwiftPM package: `make app`. No Xcode project,
  no xcodegen, no signing setup.

**Removed:** MusicKit dependency, WidgetKit extension, iPod click-wheel mode
(may return as an easter egg), xcodegen setup.

## 1.0.0 — 2026-07-21

Initial release: MusicKit-based Liquid Glass player with WidgetKit widgets.
