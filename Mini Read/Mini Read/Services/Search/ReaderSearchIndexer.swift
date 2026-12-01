//
//  ReaderSearchIndexer.swift
//  Mini Read
//
//  正文搜索的索引器：按需建章、后台逐章扫描、可整体作废。
//
//  生命周期与阅读器绑定（由 `ViewController` 持有）：
//  - 打开搜索面板前没有任何索引，不在打开一本书时就预扫全书；
//  - 第一次搜索先建**当前章**（读者在等这一章的结果），再后台补全书；
//  - 换书 / 改排版 / 尺寸类变化 / 删书 → `invalidate()`，旧索引整体作废，
//    后台任务在下一个章节边界退出（`Task.cancel` + 代次双重校验）。
//
//  索引体积：每章只留「块原文 + 每页起始偏移 + 文本长度」。一本 60 万字的书
//  约等于正文本身的内存占用，不驻留任何富文本 / TextKit 对象。
//

import Foundation

// MARK: - Indexer

/// 索引器本身是主线程隔离的（工程 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`，
/// 与 `ChapterRender` / `ViewController` 同一口径）；排版计算派发到全局队列，
/// 主线程只做「收结果、写字典、通知外壳」。
///
/// 刻意不写 `@MainActor`：显式标注会让 `DispatchQueue.global` 的闭包被推断为
/// 非隔离上下文，进而在调用主线程隔离的排版入口时产生 Swift 6 并发警告。
final class ReaderSearchIndexer {

    /// 一次索引会话的身份：书、章序、标题、排版配置任一变化都要重建。
    struct Context: Equatable, Sendable {
        let bookKey: String
        let srcs: [String]
        let titles: [String: String]
        let baseURL: URL
        /// `PaginationConfig.stableDigest`：页尺寸/字号/边距变了，页号映射就失效。
        let configDigest: String
    }

    private var context: Context?
    private var config: PaginationConfig?
    private var documents: [String: ChapterSearchDocument] = [:]
    /// 解析不出正文的章（图片章 / 空章 / 文件缺失）。记下来避免每次搜索重试。
    private var unavailable: Set<String> = []
    private var scanTask: Task<Void, Never>?
    private var generation = UUID()

    /// 后台扫描推进时回调（主线程）。外壳据此重跑当前关键词。
    var onProgress: (() -> Void)?

    var indexedChapterCount: Int { documents.count }
    var totalChapterCount: Int { context?.srcs.count ?? 0 }
    var isScanning: Bool { scanTask != nil }

    // MARK: - 会话管理

    /// 更新索引会话。书 / 章序 / 排版配置变了就整体作废。
    func updateContext(_ newContext: Context, config newConfig: PaginationConfig) {
        guard context != newContext else {
            // 同一会话只刷新配置引用（摘要相同意味着分页参数也相同）。
            config = newConfig
            return
        }
        context = newContext
        config = newConfig
        documents.removeAll()
        unavailable.removeAll()
        generation = UUID()
        cancelScan()
    }

    /// 作废旧索引（改排版、尺寸变化、章序变化）。
    ///
    /// **保留会话上下文**：书还是这本书，只是"每页从哪个字开始"变了。
    /// 下一次搜索会按同一上下文重建当前章，不需要调用方再喂一遍书信息。
    /// 换书走 `updateContext`（上下文不等 → 整体替换）。
    func invalidate() {
        documents.removeAll()
        unavailable.removeAll()
        generation = UUID()
        cancelScan()
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
    }

    // MARK: - 搜索

    /// 搜索。第一次调用会先把当前章建好索引，再在后台补全书。
    ///
    /// - Parameter src: 当前正在读的章（优先建它）。
    func search(_ query: String, prioritizing src: String?) async -> ReaderSearchOutput {
        guard let context, let config else { return .empty }

        let needle = SearchText.needle(query)
        guard !needle.isEmpty else {
            return ReaderSearchOutput(
                hits: [],
                indexedChapters: documents.count,
                totalChapters: context.srcs.count,
                isIndexing: isScanning
            )
        }

        let session = generation
        if let src,
           documents[src] == nil,
           !unavailable.contains(src),
           context.srcs.contains(src),
           let document = await self.buildDocument(src: src, context: context, config: config) {
            guard generation == session, self.context == context else { return .empty }
            documents[src] = document
        } else if let src, generation == session, self.context == context,
                  documents[src] == nil, context.srcs.contains(src) {
            unavailable.insert(src)
        }

        // 建当前章的这段时间里可能已经换了书 / 改了排版：旧上下文的结果
        // 一律作废，不要让调用方拿到一份"上一本书"的命中。
        guard generation == session, self.context == context else { return .empty }

        startScanIfNeeded()
        return makeOutput(for: needle, context: context)
    }

    /// 在已建好的索引里重新过滤（不触发新的排版）。
    func results(for query: String) -> ReaderSearchOutput {
        guard let context else { return .empty }
        let needle = SearchText.needle(query)
        guard !needle.isEmpty else {
            return ReaderSearchOutput(
                hits: [],
                indexedChapters: documents.count,
                totalChapters: context.srcs.count,
                isIndexing: isScanning
            )
        }
        return makeOutput(for: needle, context: context)
    }

    private func makeOutput(for needle: String, context: Context) -> ReaderSearchOutput {
        var hits: [ChapterSearchHit] = []
        hits.reserveCapacity(32)

        // 按阅读顺序遍历：结果天然是「章节顺序 → 章内偏移」，与书签/标注一致。
        for src in context.srcs {
            guard hits.count < ChapterSearch.maxHitsPerBook else { break }
            guard let document = documents[src] else { continue }
            let limit = min(
                ChapterSearch.maxHitsPerChapter,
                ChapterSearch.maxHitsPerBook - hits.count
            )
            hits.append(contentsOf: ChapterSearch.hits(in: document, query: needle, limit: limit))
        }

        return ReaderSearchOutput(
            hits: hits,
            indexedChapters: documents.count,
            totalChapters: context.srcs.count,
            isIndexing: isScanning
        )
    }

    // MARK: - 后台扫描

    private func startScanIfNeeded() {
        guard scanTask == nil, let context, let config else { return }

        let pending = context.srcs.filter {
            documents[$0] == nil && !unavailable.contains($0)
        }
        guard !pending.isEmpty else { return }

        let session = generation
        scanTask = Task { [weak self] in
            var sinceNotify = 0

            for src in pending {
                if Task.isCancelled { break }
                guard let self, self.generation == session, self.context == context else { return }

                let document = await self.buildDocument(
                    src: src,
                    context: context,
                    config: config
                )

                if Task.isCancelled { break }
                guard self.generation == session, self.context == context else { return }

                if let document {
                    self.documents[src] = document
                } else {
                    self.unavailable.insert(src)
                }

                sinceNotify += 1
                // 每几章通知一次，避免上百章的书把主线程刷成幻灯片。
                if sinceNotify >= 6 {
                    sinceNotify = 0
                    self.onProgress?()
                }
            }

            guard let self, self.generation == session else { return }
            self.scanTask = nil
            self.onProgress?()
        }
    }

    // MARK: - 单章索引（后台）

    /// 建一章的索引。排版在全局队列，产出纯值类型，回到主线程只做赋值。
    private func buildDocument(
        src: String,
        context: Context,
        config: PaginationConfig
    ) async -> ChapterSearchDocument? {
        await withCheckedContinuation { continuation in
            requestDocument(src: src, context: context, config: config) { document in
                continuation.resume(returning: document)
            }
        }
    }

    /// 把单章排版派发到全局队列，结果回主线程。
    ///
    /// 拆成 completion 形式而不是直接在 `withCheckedContinuation` 里派发：
    /// 后者的闭包是**非隔离**上下文，调用主线程隔离的排版入口会引入
    /// Swift 6 并发警告；这里的派发挂在主线程方法上，与章加载、全书页码索引
    /// 用的是同一条（已验证无告警的）调用形态。
    private func requestDocument(
        src: String,
        context: Context,
        config: PaginationConfig,
        completion: @escaping (ChapterSearchDocument?) -> Void
    ) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let document = self.buildDocumentSync(src: src, context: context, config: config)
            DispatchQueue.main.async { completion(document) }
        }
    }

    private func buildDocumentSync(
        src: String,
        context: Context,
        config: PaginationConfig
    ) -> ChapterSearchDocument? {
        // 一章排版会产生大量临时 UIKit 对象（字体、图片附件、TextKit 缓存）。
        // 逐章包一层 autoreleasepool，索引几百章时峰值内存不随进度线性增长。
        autoreleasepool {
            let fileURL = context.baseURL.appendingPathComponent(src)
            // 与章加载同一套编码嗅探（P0-5）：索引不到的章节不能变成搜索盲区。
            guard let htmlString = TextFileDecoder.read(at: fileURL, mode: .lenient)?.text else {
                return nil
            }

            // 与章加载、全书页码索引走同一条渲染入口：搜索的块偏移必须
            // 与读者看到的正文出自同一趟排版。
            guard let outcome = ChapterRender.outcome(
                htmlString: htmlString,
                config: config,
                imageBase: fileURL.deletingLastPathComponent(),
                isFirstChapter: src == context.srcs.first,
                chapterTitle: context.titles[src]
            ) else { return nil }

            // 扉页 / 版权页不参与正文搜索。
            guard !outcome.frontMatter else { return nil }

            let layout = outcome.layout
            var pageStarts: [Int] = []
            pageStarts.reserveCapacity(layout.pageCount)
            for page in 0..<layout.pageCount {
                if let offset = layout.characterOffset(forPage: page) {
                    pageStarts.append(offset)
                }
            }
            guard !pageStarts.isEmpty else { return nil }

            let number = (context.srcs.firstIndex(of: src) ?? 0) + 1
            return ChapterSearchDocument(
                src: src,
                title: context.titles[src] ?? "",
                chapterNumber: number,
                blocks: outcome.searchBlocks,
                pageStartOffsets: pageStarts,
                textLength: layout.textStorage.length
            )
        }
    }
}

// MARK: - 搜索能力契约

/// 阅读器向 SwiftUI 外壳提供的正文搜索能力。
///
/// 外壳不持有 `ChapterLayout`、也不读 EPUB 文件：它只发关键词、拿结果、
/// 请求跳转。索引的建立、作废与页号换算全部留在阅读器里（它才知道当前
/// 排版与页尺寸）。
@MainActor
protocol ReaderSearchHost: AnyObject {
    /// 后台索引推进时回调（外壳据此刷新结果）。
    var onSearchIndexUpdated: (() -> Void)? { get set }

    func searchBook(_ query: String) async -> ReaderSearchOutput
    func cancelSearchIndexing()
    func clearSearchHighlight()
}
