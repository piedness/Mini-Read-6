import SwiftData
import Foundation

// MARK: - PageProgress

/// 页级阅读进度记录
///
/// 每本书的每个 src（章节文件路径）对应一条记录，存储用户最后阅读到的位置。
/// 与 bookItem 上的 lastReadSrc 配合使用：
///   - lastReadSrc：记录上次读到哪个章节
///   - PageProgress：记录该章节内的位置（页号 + 字符锚点）
///
/// ## 为什么同时存页号和字符偏移
/// 页号是排版的产物：字号、行距、版心、旋转任何一项变化都会重新分页，
/// 「第 12 页」下一秒就指向另一段文字。只按页号恢复，读者改完字号再冷启动
/// 就会落在别处——而且他自己并没有翻过页，看起来像"进度丢了"。
///
/// `characterOffset` 只随正文内容变，不随排版变。恢复时由 `ChapterLayout`
/// 在**当前**分页结果上把偏移反解回页下标（与书签同一套坐标）。
/// `pageIndex` 仍然保留：它是锚点缺失时的兜底，也是阅读数据等只读消费方的
/// 现有口径，不能删。
///
/// ## 旧记录
/// 该字段是 P0-3 新增的 Optional Int：迁移后旧记录保持 nil，恢复侧走
/// `pageIndex` 兜底；读者下一次翻页/落页时会被写入真实偏移，此后自动升级。
/// 不做一次性回填——回填需要逐章排版，代价远高于让它在阅读中自然补齐。
@Model
final class PageProgress {

    /// 当前书籍的稳定 key，避免不同 EPUB 中相同 src 串进度。
    var bookKey: String = ""

    /// 章节文件路径，与 SubChapter.src 保持一致
    var src: String

    /// 最后阅读的页索引（0-based，对应章节页面数组下标；双页模式下是左页下标）。
    /// 普通章节数组与 ChapterLayout 页一一对应；若本章含合成扉页，扉页占 index 0，
    /// 后续版权页整体顺延一位。
    var pageIndex: Int

    /// 该页首字符在章节文本中的偏移（书签锚点同一套坐标）。
    ///
    /// nil = 旧记录（P0-3 之前写入）或该页没有可锚定的正文（扉页 / 空白页）。
    /// 写入点见 `MainViewController.savePageProgress`：与 `pageIndex` 同一次落盘，
    /// 两者始终描述同一页，不存在「页号是新的、锚点是旧的」。
    var characterOffset: Int?

    /// 最后更新时间，供排序 / 调试使用
    var updatedAt: Date

    init(bookKey: String, src: String, pageIndex: Int, characterOffset: Int? = nil) {
        self.bookKey        = bookKey
        self.src            = src
        self.pageIndex      = pageIndex
        self.characterOffset = characterOffset
        self.updatedAt      = .now
    }
}

// MARK: - 读取快照

/// 一次读取得到的页级进度。
///
/// 与 `@Model` 分离：读取方（阅读器）只需要两个值，不该握着可能触发 fault 的
/// 持久化对象；也让"偏移优先、页号兜底"的决策逻辑能脱离 SwiftData 单独讨论。
struct PageProgressSnapshot: Equatable, Sendable {

    /// 保存时的页下标（数组口径，双页为 spread 左页）。
    let pageIndex: Int

    /// 保存时该页首字符的章节内偏移。nil = 旧记录 / 不可锚定的页。
    let characterOffset: Int?
}

extension PageProgress {

    /// 同 `(bookKey, src)` 的多条记录里应当被采用的那一条：`updatedAt` 最新。
    ///
    /// 历史实现用 `fetch(...).first` 读写，而 SwiftData 不保证 `.first` 的稳定顺序，
    /// 一旦出现重复记录（并发写 / 旧版本 bug），恢复位置就会在两条之间随机跳。
    /// 这里把口径收敛成一条规则：**读写都只认最新的一条**，重复记录不再产生歧义。
    /// 不做删除——读路径不该写库，清理交给删书时按 bookKey 整批删除。
    static func newest(_ rows: [PageProgress]) -> PageProgress? {
        rows.max { $0.updatedAt < $1.updatedAt }
    }

    var snapshot: PageProgressSnapshot {
        PageProgressSnapshot(pageIndex: pageIndex, characterOffset: characterOffset)
    }
}
