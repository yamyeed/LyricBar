<p align="center">
  <img src="design/logo.png" width="128" alt="LyricBar icon" />
</p>

<h1 align="center">LyricBar</h1>

<p align="center">
  macOS Apple Music 歌词悬浮窗 — 单/双行横幅、逐字卡拉 OK、玻璃质感。<br/>
  Fork of <a href="https://github.com/aalemoro/Rota">Rota</a> (MIT) © Alessandro Gaudio
</p>

<p align="center">
  权限与隐私说明：<a href="docs/PERMISSIONS.md">docs/PERMISSIONS.md</a> — 仅授权"音乐"一项，不读取其他应用数据
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-blue?logo=apple" alt="macOS 15+" />
  <img src="https://img.shields.io/badge/Swift-5.9-orange?logo=swift" alt="Swift 5.9" />
  <img src="https://img.shields.io/badge/dependencies-zero-brightgreen" alt="Zero dependencies" />
  <img src="https://img.shields.io/badge/license-MIT-lightgrey" alt="MIT" />
  <a href="https://github.com/yamyeed/LyricBar/actions/workflows/ci.yml"><img src="https://github.com/yamyeed/LyricBar/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
</p>

---

<p align="center">
  <img src="docs/player.png" width="340" alt="LyricBar player" />
  &nbsp;&nbsp;
  <img src="docs/lyrics.png" width="340" alt="LyricBar lyrics mode" />
</p>

**LyricBar** 在桌面上放一张正在播放的专辑卡片，旁边浮着一条**歌词横幅**——
跟着播放逐句点亮，有 AMLL TTML 数据时逐字卡拉 OK。横幅锁定时鼠标穿透，
悬停解锁拖动；暂停 5 秒自动隐去，音乐响起即刻回来。

## ✨ Features

- 🎤 **歌词横幅** — 单/双行悬浮条，玻璃（HUD vibrancy）或全透明背景；锁定时
  鼠标穿透，悬停出现解锁胶囊，解锁后拖动定位，暂停 5 秒或无歌词时淡出。
- 🎬 **视频字幕模式** — 加载一个 SRT/WebVTT 字幕文件，横幅改跟 QuickTime
  Player 的播放进度走：同样的淡出、偏移微调、第二行预览。边挂机边看剧时
  字幕漂在桌面上，比小窗口里的清晰得多（本地播放器；浏览器视频没有公开的
  进度接口，暂不支持）。
- 🀄 **逐字卡拉 OK** — 优先从 [AMLL TTML 数据库](https://api.amll.dev)（Apple
  Music 同款逐字时间轴）取词，每个字随演唱从左到右填充；没有 TTML 时退回
  [LRCLIB](https://lrclib.net) 的逐行 LRC。
- 📜 **本地歌词优先** — 把 `.lrc` 丢进
  `~/Library/Application Support/LyricBar/Lyrics`，立即生效、胜过一切在线源。
- 🎚 **逐轨时间微调** — 歌词快了/慢了半秒？横幅右键菜单一键 ±0.5s，按歌曲记忆。
- 🈯 **设备端翻译** — 横幅第二行与展开歌词面板可显示当前句的翻译
  （macOS 系统翻译框架，全程离线；♪ 等纯符号行自动跳过，混合语种歌词
  按句匹配语种）。
- 📃 **展开歌词面板** — 完整歌词列表随播放自动滚动（手动滚动后 2.5 秒接回），
  点任意句跳转播放，开启翻译后逐句附译文。
- 🎛 **完整播放控制** — 播放/暂停、上/下一首、可拖动进度条、随机与循环
  （关闭 → 全部 → 单曲）。
- ⭐ **收藏** — 不用碰 Music app 就能 ⭐ 当前歌曲。
- 🔊 **音量** — 收进悬停工具栏。
- 🖥 **真正的桌面小组件** — 默认贴在壁纸之上、窗口之下，与 macOS 自家小组件
  同层；点 📌 可悬浮在所有窗口上。两种模式都跨 Space 可见。
- ⌨️ **键盘快捷键** — 点击小组件后：
  `space` 播放/暂停 · `←`/`→` 上/下一首 · `↑`/`↓` 音量 · `L` 歌词 ·
  `F` 收藏 · `esc` 关歌词 / 隐藏。
- 📐 **三种官方尺寸** — small / medium / large，与 macOS 自家小组件同规格，
  右键菜单切换。
- 🖼 **封面总能加载** — 先取本地封面；流媒体曲目没有时自动问 Apple 目录。
- 🔄 **随 Music 启停** — 隐藏登录项在后台等待；Music 打开时自动显示小组件、
  歌词横幅和之前展开的面板，Music 退出 3 秒后一起隐藏，下次打开再恢复。
- 🫥 **零打扰** — 无 Dock 图标、无菜单栏、无窗口按钮。一切都在右键菜单里；
  藏了之后从 Spotlight 再开一次 LyricBar 即可唤回。
- 🪶 **原生小巧** — 纯 Swift + SwiftUI，零第三方依赖，无 Electron，约 2 MB。

## 📦 Install

> LyricBar 控制 **Music app**，Apple Music 订阅和本地曲库都能用。无需登录。

需要 Command Line Tools（`xcode-select --install`）。没有 Xcode 工程、
无需签名配置——就是一个普通的 Swift package：

```bash
# 1. 拿到代码
git clone https://github.com/yamyeed/LyricBar.git
cd LyricBar

# 2. 编译并在 ./build 组装 LyricBar.app
make app

# 3. 装进 /Applications（失败则退回 ~/Applications）
make install

# — 或者就地构建并启动：
make run
```

其他常用 target：

```bash
make zip     # 打包 build/LyricBar-x.y.z-macOS.zip 用于分发
make test    # SwiftPM 单元测试
make clean   # 清掉全部构建产物
```

首次启动：**右键 → 打开**（ad-hoc 签名，macOS 会问一次）。之后在 macOS 询问
"LyricBar 想控制 Music" 时点 **允许**。🎉

## 🕹 Using LyricBar

| You want to… | Do this |
|---|---|
| 看歌词横幅 | 右键 → **Show Lyrics Banner**（或 `lyricbar://banner`） |
| 横幅换位置 | 悬停 → 点解锁胶囊 → 拖动 → 菜单里重新锁定 |
| 歌词快了/慢了 | 横幅右键 → 歌词提前/延后 0.5s（按歌曲记忆） |
| 看翻译 | 横幅右键 → **显示翻译**（横幅第二行与歌词面板同时生效） |
| 完整歌词列表 | 右键 → **Open Lyrics Panel**（或 `lyricbar://expand`） |
| 用自己的 LRC | 丢进 `~/Library/Application Support/LyricBar/Lyrics/` → 右键 → 打开歌词文件夹 |
| 换尺寸 | 右键 → **Widget Size** → Small / Medium / Large |
| 横幅宽度/字重/颜色 | 右键 → **宽度** / **文字样式**（字重、颜色预设，记住选择） |
| 本地视频挂字幕 | 右键 → **显示 → 视频字幕** → **选择字幕文件…**（SRT/WebVTT，用 QuickTime Player 播放视频） |
| 移动小组件 | 拖动（默认锁定，⌘-drag 或菜单解锁） |
| 悬浮在最上层 | 悬停 → 📌 固定（再点回到桌面层） |
| 开机自启 | 默认注册隐藏登录项；右键 → **Launch at Login** 可关闭 |
| Music 退出就隐身 | 右键 → **Hide when Music quits**（默认开启；Music 重开会自动回来） |
| 隐藏 / 唤回 | 右键 → **Hide LyricBar**（或 `esc`）· Spotlight 再开一次 LyricBar |

### ⚡ Scripting (`lyricbar://` URLs)

LyricBar 支持 URL 指令，可以接进 Raycast、Shortcuts、shell alias——
任何能 `open` URL 的地方：

```bash
open "lyricbar://playpause"  # 播放/暂停            lyricbar://next · lyricbar://previous
open "lyricbar://lyrics"     # 打开歌词模式          lyricbar://player 关闭
open "lyricbar://banner"     # 显示/隐藏歌词横幅      lyricbar://banner-show · lyricbar://banner-hide
open "lyricbar://expand"     # 展开歌词面板          lyricbar://collapse 收起
open "lyricbar://toggle"     # 显示/隐藏小组件        lyricbar://show · lyricbar://hide
open "lyricbar://favorite"   # ⭐ 收藏当前歌曲
open "lyricbar://research"   # 歌词换一版（下一个 LRCLIB 候选）；lyricbar://research-reset 回到自动匹配
open "lyricbar://retry"      # 重新加载当前歌词（网络恢复或放入本地 LRC 后）
open "lyricbar://top"        # 小组件悬浮在最上层（再执行回到桌面层）
open "lyricbar://quit"       # 退出 LyricBar
open "lyricbar://export"     # 当前歌词导出到本地库（<title> - <artist>.lrc）
open "lyricbar://dump"       # 播放器状态写入 /tmp/lyricbar_state.json (JSON)
open "lyricbar://snapshot"   # 小组件截图存到 /tmp/lyricbar_snapshot.png
open "lyricbar://move?corner=topleft&margin=40"   # 停到角落
open "lyricbar://move?x=60&y=80"                  # 或精确坐标
```

## 🔒 Privacy & permissions

- LyricBar 只需要**一个**权限：*Automation → Music*（首次启动时 macOS 询问）。
  这是它读取播放状态、帮你按播放键的通道。
- 歌词查询只在本地与缓存都没有匹配时，把**歌名、歌手、专辑、时长**经 HTTPS
  发给 [AMLL 歌词库](https://api.amll.dev)与 [LRCLIB](https://lrclib.net) —
  无账号、无密钥、无追踪。结果缓存在 `~/Library/Caches/LyricBar`。
- 流媒体曲目没有封面时，向 Apple 公开的 **iTunes Search API** 问封面
  （只发歌手 + 专辑，HTTPS）。
- 翻译走 macOS 系统翻译框架，**完全离线**。
- 除此之外什么都不会离开你的 Mac。无分析、无其他网络请求。

权限不小心拒绝了？
**System Settings → Privacy & Security → Automation → LyricBar → 勾选 Music** —
或运行：

```bash
# 重置 Automation 权限，让 macOS 重新询问
tccutil reset AppleEvents app.lyricbar.macos
```

## 🛠 How it works

- **UI** — SwiftUI 装在无边框、不激活的 `NSPanel` 里（点小组件不会抢走你
  当前应用的焦点）。
- **Playback bridge** — 编译好的 `NSAppleScript` 桥接 Music app：每秒一次
  完整状态往返，`com.apple.Music.playerInfo` 分布式通知让切歌即时生效。
  长期第三方 mini player 验证过的路子——无 MusicKit 授权流程、无私有 API。
- **Lyrics** — 本地 LRC → 磁盘缓存 → AMLL TTML（逐字）→ LRCLIB 精确匹配 →
  LRCLIB 模糊搜索，五级来源；完整歌名没有结果时，会逐级去掉 Apple Music
  末尾的版本 / 影视括号信息再查，且中文曲名与歌手名简繁体各查一遍；仍无
  结果时按标题跨歌手检索（翻唱曲归到原唱名下），按曲长就近排序。只有纯文本
  歌词时按曲长均摊出估算时间轴，横幅和大歌词视图照常滚动。

```
Sources/LyricBar
├── main.swift                    app 入口
├── AppDelegate.swift             面板编排、lyricbar:// 路由、快捷键
├── Player/
│   ├── MusicBridge.swift         Apple Events 桥（状态、指令、封面）
│   ├── PlayerStore.swift         可观察状态、轮询、乐观更新
│   └── ITunesArtwork.swift       Apple 目录封面回源
├── Lyrics/
│   ├── Lyrics.swift              LRCLIB 客户端、LRC 解析、磁盘缓存
│   ├── AMLLService.swift         AMLL TTML 数据库客户端
│   ├── TTML.swift                TTML 解析（逐字时间轴、翻译/背景轨跳过）
│   ├── LocalLyrics.swift         本地 LRC 库
│   └── LyricTimeline.swift       横幅时间线（逐行/估算）、memo 缓存
├── Banner/
│   ├── BannerPanel.swift         悬浮横幅面板（穿透、悬停、淡入淡出）
│   ├── ExpandedPanel.swift       展开歌词面板
│   └── BannerSettings.swift      布局/背景/字号持久化
└── Views/
    ├── RootView.swift            外壳、背景、悬停 chrome、空状态
    ├── PlayerView.swift          标题行、进度条、传输控制
    ├── BannerView.swift          横幅内容（卡拉 OK 填充、翻译、右键菜单）
    └── LyricsView.swift          同步卡拉 OK 大视图 / 估算跟随
```

## 🩹 Troubleshooting

| Symptom | Fix |
|---|---|
| "Music isn't running" 卡片 | 点 **Open Music** — LyricBar 绝不会在背后拉起 Music |
| 不想随 Music 自动显示/隐藏 | 右键关闭 **Launch at Login**；只关闭退出联动则关 **Hide when Music quits** |
| 控制没反应 | 授予 Automation 权限（见上） |
| Apple Music 显示“无可用歌词” | 不影响 LyricBar：它独立查询 AMLL/LRCLIB，不读取 Apple Music 的歌词状态 |
| Music 全屏或窗口挡住时看不到小组件 | 桌面层会被普通窗口盖住、全屏 Space 不显示（同苹果桌面小组件）；右键 → **悬浮在最上层**，或 `open "lyricbar://top"` |
| 这首歌没歌词或查询临时失败 | 大歌词视图点 **Retry**，或横幅右键 → **重新加载歌词**；也可以放一份自己的 LRC |
| 歌词匹配错了（翻唱/现场版） | 横幅右键 → **换一版歌词**，不对再点；**恢复最佳匹配** 回到自动结果 |
| 找到对的版本后永久生效 | 横幅右键 → **导出歌词到本地库** — 存进本地 LRC 库，之后永远优先用它 |
| 歌词对不上拍 | 横幅右键 → 歌词提前/延后 0.5s |
| 高亮跟唱的节奏完全不对 | 该曲只有纯文本歌词（面板标题下会标注「时间轴为估算」）；自备一份同步 LRC 放进本地歌词夹即可精准 |
| 某首歌没歌词（Apple 有但 LyricBar 没有） | 该曲未被志愿歌词库收录——补充流程见 [docs/CONTRIBUTING-LYRICS.md](docs/CONTRIBUTING-LYRICS.md)，补一次全社区受益 |
| 翻译不出现 | 该行已是系统语言或纯符号（♪ / ——）；缺语言包先在系统设置里下载，再重开 LyricBar |
| "LyricBar can't be opened" 首次启动 | 右键 → **打开**，或用安装一节的 `xattr` 命令 |
| 小组件不见了 | 从 Spotlight / 启动台再开一次 **LyricBar** — 它会立刻回来 |

## 🗺 Roadmap

- ✅ ~~歌词手动重搜~~（0.1.5：横幅右键 → 换一版歌词）
- ✅ ~~导出到本地库~~（0.1.5：导出歌词到本地库，永久生效）
- ✅ ~~横幅外观~~（宽度 / 字重 / 颜色预设）
- 🖼 Notarized DMG 发布（需要 Apple Developer 账号）

## 📄 License

[MIT](LICENSE) © 2026 Alessandro Gaudio（Rota 上游）与 LyricBar 贡献者。
专辑封面版权归各自版权方所有。歌词数据来自
[LRCLIB](https://lrclib.net) 与 [AMLL TTML 数据库](https://github.com/Steve-xmh/applemusic-like-lyrics)。
