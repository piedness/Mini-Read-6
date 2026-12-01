//
//  ChapterSearch.swift
//  Mini Read
//
//  章节搜索的索引模型与匹配纯函数。
//
//  坐标体系只有一套：**整章排版文本里的字符偏移**——与 `ChapterLayout`
//  分页、书签锚点、`PageProgress.characterOffset` 完全同源。命中位置因此可以
//  直接喂给既有的锚点跳转链路，不需要另建"搜索页码"。
//
//  索引怎么来（见 `ChapterTypography.searchableBlocks`）：
//  正文块（标题/段落/引用/列表项）原文 + 它在整章文本里的起点。块的文本由
//  `ChapterHTMLParser` 产出，起点由 `ChapterTypography.typeset` 的同一趟循环
//  记录——不从渲染后的富文本反推段落，也不另建一套 HTML 解析。
//
//  索引只保留：块原文 + 每页起始偏移 + 文本总长。不缓存富文本、不持有
//  `ChapterLayout`（一本几十万字的书，索引体积约等于正文本身）。
//

import Foundation

// MARK: - 索引

/// 搜索用的一块正文：原文 + 它在整章排版文本里的起点。
struct SearchBlockText: Equatable, Sendable {
    let text: String
    let renderedOffset: Int
}

/// 一章的搜索索引。
struct ChapterSearchDocument: Equatable, Sendable {

    let src: String
    /// 目录标题（可能为空，展示时回退到"第 N 章"）。
    let title: String
    /// 阅读顺序里的章序号（1-based），用于排序与展示。
    let chapterNumber: Int

    let blocks: [SearchBlockText]

    /// 每一页首字符的章节内偏移，升序。
    ///
    /// 用它把命中偏移换算成页下标：分页结果本身不驻留（那是几 MB 的 TextKit
    /// 对象），但"每页从哪个字开始"是一章几百个 Int，足够回答"第几页"。
    let pageStartOffsets: [Int]

    /// 整章排版文本的字符数（命中越界时据此丢弃）。
    let textLength: Int

    /// 字符偏移落在第几页（0-based）。空章返回 0。
    func pageIndex(forOffset offset: Int) -> Int {
        guard !pageStartOffsets.isEmpty else { return 0 }
        let clamped = min(max(0, offset), max(0, textLength - 1))

        // 最后一个 <= clamped 的页起点。二分而不是线性扫：
        // 一次搜索可能命中上千处，每处都从第一页扫起是 O(页数 × 命中数)。
        var low = 0
        var high = pageStartOffsets.count
        while low < high {
            let mid = (low + high) / 2
            if pageStartOffsets[mid] <= clamped {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return max(0, low - 1)
    }
}

// MARK: - 命中

/// 一处命中。
struct ChapterSearchHit: Identifiable, Equatable, Sendable {

    /// 同章同起点只可能是一处命中，字符串 id 足够稳定（用于列表 diff 与选中态）。
    var id: String { "\(src)#\(characterOffset)" }

    let src: String
    let chapterNumber: Int
    let chapterTitle: String

    /// 命中起点在整章排版文本里的字符偏移——跳转与临时高亮都用它。
    let characterOffset: Int
    /// 命中长度（原文口径，可能包含关键词中间的标点）。
    let length: Int

    /// 命中所在页（0-based，章内口径）。
    let pageIndex: Int

    /// 上下文摘要（空白已折叠，首尾可能带省略号）。
    let context: String
    /// 命中在 `context` 里的范围，列表用它做视觉区分。
    let contextHighlight: NSRange

    /// 展示用章名：目录没给标题时退回"第 N 章"。
    var displayChapterTitle: String {
        let trimmed = chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "第 \(chapterNumber) 章" : trimmed
    }

    /// 展示用页码（1-based）。
    var displayPageNumber: Int { pageIndex + 1 }
}

// MARK: - 匹配

enum ChapterSearch {

    /// 单章命中上限。一个高频字（"的"）能命中上千处，全部铺进列表既没人看，
    /// 也会让 SwiftUI 的 diff 和 VoiceOver 遍历变得很慢。
    static let maxHitsPerChapter = 40

    /// 全书命中上限（跨章累计）。
    static let maxHitsPerBook = 400

    /// 在一章的索引里搜索。
    ///
    /// - Parameter limit: 本次最多返回多少处（调用方按全书剩余额度传入）。
    static func hits(
        in document: ChapterSearchDocument,
        query: String,
        limit: Int = maxHitsPerChapter
    ) -> [ChapterSearchHit] {
        guard limit > 0 else { return [] }
        let needle = SearchText.needle(query)
        guard !needle.isEmpty, document.textLength > 0 else { return [] }

        var results: [ChapterSearchHit] = []
        results.reserveCapacity(min(limit, 8))

        for block in document.blocks {
            guard results.count < limit else { break }
            guard !block.text.isEmpty else { continue }

            let folded = SearchText.fold(block.text)
            guard !folded.isEmpty else { continue }

            let foldedMatches = SearchText.foldedMatches(
                of: needle,
                in: folded,
                limit: limit - results.count
            )
            guard !foldedMatches.isEmpty else { continue }

            let blockText = block.text as NSString
            for foldedMatch in foldedMatches {
                guard results.count < limit else { break }
                guard let original = folded.originalRange(for: foldedMatch) else { continue }

                let offset = block.renderedOffset + original.location
                // 越界说明索引与正文对不上（旧缓存 / 版本漂移）：宁可少一条结果，
                // 也不要给一个会把读者跳到别处的偏移。
                guard offset >= 0, offset < document.textLength,
                      offset + original.length <= document.textLength
                else { continue }

                guard let context = SearchText.context(in: blockText, match: original) else {
                    continue
                }

                results.append(
                    ChapterSearchHit(
                        src: document.src,
                        chapterNumber: document.chapterNumber,
                        chapterTitle: document.title,
                        characterOffset: offset,
                        length: original.length,
                        pageIndex: document.pageIndex(forOffset: offset),
                        context: context.text,
                        contextHighlight: context.highlight
                    )
                )
            }
        }
        return results
    }
}

// MARK: - 外壳与阅读器之间的搜索契约

/// 一次搜索的结果快照。
struct ReaderSearchOutput: Equatable, Sendable {
    let hits: [ChapterSearchHit]
    /// 已建好索引的章数 / 全书章数（面板用它显示索引进度）。
    let indexedChapters: Int
    let totalChapters: Int
    /// 后台是否仍在扫描剩余章节。true 时结果可能随后续回调继续增加。
    let isIndexing: Bool

    static let empty = ReaderSearchOutput(
        hits: [],
        indexedChapters: 0,
        totalChapters: 0,
        isIndexing: false
    )

    var progress: ReaderSearchProgress {
        ReaderSearchProgress(indexed: indexedChapters, total: totalChapters, isIndexing: isIndexing)
    }
}

/// 索引进度（`Equatable` 供 SwiftUI 做变更判断）。
struct ReaderSearchProgress: Equatable, Sendable {    let indexed: Int
    let total: Int
    let isIndexing: Bool

    static let idle = ReaderSearchProgress(indexed: 0, total: 0, isIndexing: false)

    /// 0…1；总章数未知时为 0。
    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, Double(indexed) / Double(total))
    }
}

/// 搜索面板的四种形态。用它做视图切换的身份值：
/// 结果与空状态必须在同一帧里互换，而不是等下一次无关刷新。
enum ReaderSearchState: Equatable {
    /// 还没输入（含只输入了标点/空白——归一化后没有可搜的内容）。
    case idle
    /// 正在搜索 / 当前章还没索引好。
    case searching
    case results
    case noResults
}
