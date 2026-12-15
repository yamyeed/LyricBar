# 权限与隐私说明

LyricBar 对系统和其他应用的数据访问面非常小。本文列出全部事实，均可在源码中核对。

## 系统权限（最多两项）

| 权限 | 用途 | 触发时机 |
|---|---|---|
| 自动化 → 音乐（Apple Events → `com.apple.Music`） | 读取当前歌曲/进度/封面，发送播放控制 | 首次在音乐 App 播放歌曲时弹窗 |
| 自动化 → QuickTime Player（Apple Events → `com.apple.QuickTimePlayerX`） | 外挂字幕模式下读取视频播放进度 | 首次在加载了字幕文件且 QuickTime 在播时弹窗（不加载字幕文件则永远不会触发） |

- 音乐相关的 AppleScript 调用只指向 `tell application "Music"`（`Sources/LyricBar/Player/MusicBridge.swift`，bundle id `com.apple.Music`）。
- 外挂字幕模式的 AppleScript 调用只指向 `tell application "QuickTime Player"`（`Sources/LyricBar/Subtitles/QuickTimeBridge.swift`），只读取前台文档的当前时间与时长，不读取视频内容、字幕内容或其他信息，也不发送任何控制指令。
- 代码中不存在对 Spotify、QQ 音乐、浏览器或任何其他应用的 Apple Events。
- 不使用 MediaRemote / 系统级"正在播放"接口，因此不会读取其他应用正在播放的内容。
- 收听 `com.apple.Music.playerInfo` 是音乐 App 自己发出的公开广播通知，不涉及任何权限，也不涉及其他应用。

## 精确授权

macOS 的自动化授权按「发起应用 × 目标应用」记录。因为 LyricBar 只向"音乐"发 Apple Events：

1. 系统设置 → 隐私与安全性 → 自动化 → LyricBar 下只会出现 **"音乐"** 一个开关；
2. 你只会看到一次授权弹窗，内容只有音乐 App；
3. 授权后若误点了"不允许"，想重新弹窗：

   ```bash
   tccutil reset AppleEvents app.lyricbar.macos
   ```

   这条命令只重置 LyricBar 自己的授权，不影响系统里任何其他应用。然后重启 LyricBar 并播放歌曲，弹窗会再次出现。

   也可以在 LyricBar 桌面卡片的 "Permission needed" 界面点 "Open Settings" 直达设置页。

## 启动行为

- 默认**不随机启动**：LyricBar 只在你手动打开后存在。
- 可选「开机自启（隐形）」（封面卡片右键菜单）：开机后完全隐形，音乐 App 启动时才显示界面。
- 「音乐退出时跟随退出」默认开启：音乐 App 退出约 3 秒后 LyricBar 自动退出（封面卡片菜单可关）。

## 数据出机

| 数据 | 去向 | 时机 |
|---|---|---|
| 歌名、歌手、专辑、时长 | LRCLIB（lrclib.net）、AMLL 歌词库（api.amll.dev） | 本地与缓存都没有匹配歌词时 |
| 歌手 + 专辑（或歌名） | iTunes Search API（itunes.apple.com） | 流式歌曲本地拿不到封面时兜底 |

- 无账号、无统计、无遥测。
- 歌词结果缓存在本机，可随时删除。

## 本机文件

| 路径 | 内容 |
|---|---|
| `~/Library/Caches/LyricBar/Lyrics` | 歌词磁盘缓存（可随时删除） |
| `~/Library/Application Support/LyricBar/Lyrics` | 你的本地 .lrc 歌词库 |
| `~/Library/Group Containers/group.app.lyricbar.macos` | 上一曲状态（幽灵模式） |

- 字幕文件的偏移量按文件路径记录在 UserDefaults 里，字幕文件本身不会被复制或修改。
