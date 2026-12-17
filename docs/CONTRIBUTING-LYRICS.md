# 歌词缺失时的补充流程（AMLL 生态）

LyricBar 的歌词来自两个志愿数据库：[LRCLIB](https://lrclib.net) 与
[AMLL TTML Database](https://github.com/amll-dev/amll-ttml-db)。当一首歌
在这两处都没有收录时（常见于 Live、翻唱、冷门曲目），横幅会按设计隐藏。
按下面的流程补一次，之后**所有** LyricBar 用户都能查到这首歌。

## 1. 查重（先确认真的缺失）

- LRCLIB：<https://lrclib.net> 搜索歌名（简繁体都试一遍）
- AMLL DB：[SearchInAMLLDB](https://steamfinder.github.io/search-in-amlldb/)

## 2. 提取 Apple 歌词（可选，质量最高）

Apple 的逐字歌词不对匿名客户端开放（AppleScript / MusicKit 均不暴露；
匿名 API 已于近年关闭，完整歌词需要登录态的 media-user-token）——这是
数据源的设计，不是 LyricBar 的缺陷。最轻的提取方式：

- 浏览器安装 [Tampermonkey](https://www.tampermonkey.net/)，再装
  [Apple Music - Copy Lyrics Button](https://greasyfork.org/scripts/592938)
  用户脚本；
- 打开 music.apple.com 登录（需 Apple Music 订阅），播放目标歌曲，点击
  复制按钮，得到歌词文本。

（另有 apple-music-downloader 等命令行工具可整张专辑提取，但需要解密
后端，只为歌词不推荐。）

## 3. 本地立即生效（可选桥梁）

带时间轴的歌词转成 LRC，命名 `<歌名> - <歌手>.lrc`，放进本地歌词夹。
**注意 `<歌名>` 必须与 Music 报告的完整曲名一致（含后缀）**，例如
`纸星星 (电视剧《枭起青壤》情感插曲) - 郁可唯.lrc`——用短名会匹配不到。

```
~/Library/Application Support/LyricBar/Lyrics/
```

（横幅右键 → **打开歌词文件夹**）——立即精准显示，永久优先于在线源。
单份仅 2–8 KB。

## 4. 贡献回 AMLL 数据库（推荐，惠及所有人）

- **打轴工具**：[AMLL TTML Tool](https://github.com/Steve-xmh/amll-ttml-tool)
  逐词歌词编辑器（Apple 导出的逐词数据可直接导入）。
- **提交**：在 [amll-dev/amll-ttml-db](https://github.com/amll-dev/amll-ttml-db)
  创建「提交/补正歌词」Issue（推荐流程，见仓库 Wiki），或直接提交 PR。
  TTML 文件需包含至少一个平台 ID（Apple Music ID 即可，本库明确接受
  Apple Music 音源）。
- **要求**：逐词时序 ±100 ms、不留空行、用结束时间表达间奏、对唱/背景
  人声用 `ttm:role` 标记，详见仓库 README。
- **合并后**：`api.amll.dev` 自动可查，LyricBar **无需任何改动**即可命中
  ——这就是志愿库模式的复利。

## 注意

- 只放入本地歌词夹的内容保持本机；提交到 AMLL DB 的歌词会公开共享，
  请确认无版权顾虑再提交。
- 本文档描述的是社区既有工具的使用，LyricBar 本身不包含任何 Apple
  私有接口访问。
