//
//  StorageCleaner.swift
//  TheNewVellium
//
//  存储管理页各类「释放空间」动作的唯一执行体。
//
//  设计取舍：
//  - 与 `StorageAnalyzer` 一样是同步 API，并发上下文交给调用方。
//    清理前必然先取得体积快照（读），清理后必然重新扫描（读），
//    这两件事都在后台线程，把清理也放进去就不用在 MainActor 之间来回跳。
//  - 只暴露「删什么」，不暴露「怎么删」：内部统一用 FileManager，
//    复用既有 `deleteDirectory(at:)` 的日志口径。
//  - 删除前一律做路径归属校验。孤儿检测已经是"磁盘有、书库无"的差集，
//    但差集算错了的代价是删掉用户正在读的书，所以这里再兜一道底。
//

import Foundation

enum StorageCleaner {

    // MARK: - 分页缓存

    /// 清空磁盘分页缓存（目录本身保留），返回释放的字节数。
    ///
    /// 只删磁盘，不动 `PaginationCache` 的内存层：内存字典不是线程安全的，
    /// 应当在清理完成后于主线程调用 `invalidateAll()` 一并清掉。
    /// 这样调用顺序是：后台删磁盘 → 主线程清内存 → 后台重新扫描。
    ///
    /// 走 `purgeDisk()` 而不是内部的目录删除：清盘要与 `save` 的后台落盘
    /// 共用同一道闸（代次 + 锁），否则在途的写会在清理之后落盘，
    /// 留下一个属于已删书、且任何入口都扫不到的缓存文件。
    @discardableResult
    static func purgePaginationCache() -> Int64 {
        PaginationCache.shared.purgeDisk()
    }

    // MARK: - 启动时自动清理

    /// 启动时按用户阈值检查分页缓存，超限就清掉。
    ///
    /// 为什么放在启动而不是只放在「存储管理」页：`autoCleanCache` /
    /// `cacheSizeLimit` 若只在那一页扫描时才生效，等于承诺了一个用户
    /// 平时根本触发不到的行为。分页缓存是可重建资产（删掉只会让下次翻页
    /// 重新排版），在后台静默清理符合 Caches 目录的系统约定。
    ///
    /// - Parameters:
    ///   - limitMB: `AppSettings.cacheSizeLimit`，按 1 MB = 1,000,000 字节
    ///     折算——与存储管理页的显示口径一致。
    ///   - enabled: `AppSettings.autoCleanCache`。
    ///
    /// 不同步等待结果：启动路径上不能为一次可选的清理阻塞首帧。
    static func autoCleanPaginationCacheIfNeeded(limitMB: Int, enabled: Bool) {
        guard enabled, limitMB > 0 else { return }
        let limit = Int64(limitMB) * 1_000_000
        // 路径在主线程取好再进后台：`StoragePath` 的访问器是主 actor 隔离的，
        // 而体积扫描（`StorageAnalyzer.directorySize`）已标 nonisolated，只碰 FileManager。
        let cacheDirectory = StoragePath.paginationCache

        DispatchQueue.global(qos: .utility).async {
            // 不跳过隐藏文件：purgeDisk 是整目录清空，统计口径必须与清理一致。
            let bytes = StorageAnalyzer.directorySize(
                cacheDirectory,
                skippingHiddenFiles: false
            )
            guard bytes > limit else { return }

            // 清盘走 `invalidateAll()`：它先清内存层，再把磁盘删除派发到后台，
            // 与阅读器 `save` 共用同一道代次锁——不在启动路径上另开一条删除链路。
            DispatchQueue.main.async {
                PaginationCache.shared.invalidateAll()
            }
            #if DEBUG
            print("🧹 启动自动清理分页缓存：超限 \(bytes) 字节（上限 \(limitMB) MB）")
            #endif
        }
    }

    // MARK: - 孤儿文件

    /// 删除孤儿项，返回释放的字节数。
    ///
    /// - Parameter items: `StorageReport.orphans`，即磁盘有、书库无的残留。
    /// - Returns: 实际释放的字节数（删除失败的不计入）。
    @discardableResult
    static func purgeOrphans(_ items: [OrphanItem]) -> Int64 {
        let extractedRoot = StoragePath.extractedRoot.standardizedFileURL.resolvingSymlinksInPath().path
        let backupRoot = StoragePath.backupRoot.standardizedFileURL.resolvingSymlinksInPath().path

        var freed: Int64 = 0
        for item in items {
            let path = item.url.standardizedFileURL.resolvingSymlinksInPath().path
            // 兜底：只承认 App 两个 EPUB 目录下的直接子项，
            // 越界的路径一律跳过，宁可清不干净也不能误删。
            let isUnderExtracted = path.hasPrefix(extractedRoot + "/") && path != extractedRoot
            let isUnderBackup = path.hasPrefix(backupRoot + "/") && path != backupRoot
            guard isUnderExtracted || isUnderBackup else {
                print("⚠️ [StorageCleaner] 跳过越界路径：\(path)")
                continue
            }

            freed += item.bytes
            deleteDirectory(at: item.url)
        }
        return freed
    }

    // MARK: - 单本书

    /// 删除一本书占用的全部磁盘目录。
    ///
    /// 与书架删除（`BookCard.performDelete`）删的是同一组目录，
    /// 这里抽出来是为了让「存储管理 → 按书占用」能复用同一套清理口径，
    /// 而不是再抄一遍三个 URL。SwiftData 记录的删除由视图负责。
    static func purgeBookDirectories(_ source: BookStorageSource) {
        deleteDirectory(at: source.extractedURL)
        deleteDirectory(at: source.backupURL)
    }

    // MARK: - 全部书籍

    /// 统计「书籍数据」的总占用：解压内容 + 原书备份 + 分页缓存。
    /// 前两项直接量根目录，因此也把没有对应记录的残留算了进去——
    /// 一键清除要清的就是这整块，统计口径必须和清理口径一致。
    ///
    /// **不跳过隐藏文件**：清理是整目录删除，隐藏文件（`.DS_Store`、`._*`、
    /// 半截解压残留）也会被一并带走。统计若跳过它们，"只剩隐藏文件"就会被
    /// 算成 0，清除入口据此判定"没有数据可清"而永久变灰——那批文件从此
    /// 没有任何 UI 能删到（孤儿检测同样跳过隐藏文件）。
    static func bookDataBytes() -> Int64 {
        StorageAnalyzer.directorySize(StoragePath.extractedRoot, skippingHiddenFiles: false)
        + StorageAnalyzer.directorySize(StoragePath.backupRoot, skippingHiddenFiles: false)
        + StorageAnalyzer.directorySize(StoragePath.paginationCache, skippingHiddenFiles: false)
    }

    /// 清空磁盘上的全部书籍数据，返回实际释放量与清理后的剩余量。同步，后台调用。
    ///
    /// 只碰书：解压根目录、备份根目录、分页缓存。
    /// 字体、背景图、头像、设置一概不动——它们不是"书籍数据"，
    /// 用户点这个按钮时不该失去自己导入的字体。
    ///
    /// 连根目录一起删而不是只删内容，是为了把隐藏文件、半截解压残留
    /// 一并带走；下次导入时 `importEPUB(from:)` 的 staging 会幂等重建这两个目录
    /// （staging 第 0 步 createDirectory，已存在也成功）。
    ///
    /// 返回的是**前后实测差值**而不是删除前的估算：删除可能部分失败，
    /// 拿估算当"已释放"会在 UI 上报出一个不存在的数字。
    @discardableResult
    static func purgeAllBookDataOnDisk() -> (freed: Int64, remaining: Int64) {
        let before = bookDataBytes()
        deleteDirectory(at: StoragePath.extractedRoot)
        deleteDirectory(at: StoragePath.backupRoot)
        PaginationCache.shared.purgeDisk()
        let after = bookDataBytes()
        return (max(0, before - after), after)
    }
}
