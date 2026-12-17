//
//  PrewarmController.swift
//  LyricBar
//
//  全库歌词预取：枚举 Music 资料库，逐首查询并写入磁盘缓存（跳过已缓存
//  条目），让之后的播放直接命中本地缓存。设计约束：
//
//  - 严格节流（每曲 2.5s）：LRCLIB / AMLL 是免费志愿 API，预取必须礼貌；
//  - DiskCache 本身就是进度存储：已缓存的曲目自动跳过，中断/重启后
//    从未缓存的曲目继续，无需额外进度文件；
//  - 手动触发：不自动全库扫库，避免对志愿服务的请求风暴；
//  - 预取只对「志愿库已收录」的曲目有效——两库都没有的歌走
//    docs/CONTRIBUTING-LYRICS.md 的人工补充流程。
//

import Combine
import Foundation

final class PrewarmController: ObservableObject {

    struct Progress: Equatable {
        let done: Int
        let total: Int
        let current: String
        let fetched: Int
        let missed: Int
    }

    @Published private(set) var running = false
    @Published private(set) var progress: Progress?

    private let bridge = MusicBridge()
    private var task: Task<Void, Never>?

    /// 曲与曲之间的间隔——志愿 API 的礼貌节流。
    static let throttleNanoseconds: UInt64 = 2_500_000_000

    var isRunning: Bool { running }

    func start() {
        guard !running else { return }
        running = true
        task = Task { [weak self] in
            guard let self else { return }
            let tracks = await self.enumerateLibrary()
            guard !tracks.isEmpty else {
                await MainActor.run { self.running = false }
                return
            }

            var done = 0
            var fetched = 0
            var missed = 0
            let total = tracks.count

            for track in tracks {
                if Task.isCancelled { break }

                let request = LyricsRequest(
                    title: track.title,
                    artist: track.artist,
                    album: "",
                    duration: track.duration,
                    cacheKey: track.persistentID
                )
                let state = await LyricsService.fetch(request, variant: 0)
                if case .unavailable = state { missed += 1 } else { fetched += 1 }
                done += 1

                let current = track.title
                let progress = Progress(done: done, total: total, current: current, fetched: fetched, missed: missed)
                await MainActor.run { self.progress = progress }

                if done < total, !Task.isCancelled {
                    try? await Task.sleep(for: .nanoseconds(Self.throttleNanoseconds))
                }
            }

            await MainActor.run { self.running = false }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        running = false
    }

    private func enumerateLibrary() async -> [MusicBridge.LibraryTrack] {
        await withCheckedContinuation { continuation in
            bridge.libraryTracks { result in
                switch result {
                case .success(let tracks): continuation.resume(returning: tracks)
                case .failure: continuation.resume(returning: [])
                }
            }
        }
    }
}
