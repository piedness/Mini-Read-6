internal import UIKit

// MARK: - ChapterLRUCache

/// LRU（最近最少使用）章节缓存
///
/// 最多在内存中保留 `capacity` 个章节的 UIViewController 数组。
/// 超出容量时，自动淘汰最久未访问的章节，释放关联 View 占用的内存。
///
/// - 读（get）：将访问的 key 移至队列末尾（最近使用）
/// - 写（put）：若超出容量，移除队列头部（最久未用）
/// - 线程安全：仅在主线程访问，无需加锁
final class ChapterLRUCache {

    // MARK: - Properties

    private var capacity: Int
    private var dict:  [String: [UIViewController]] = [:]
    private var order: [String] = []      // 尾部 = 最近使用

    /// 正在上屏的章。淘汰永远跳过它们。
    ///
    /// 为什么必须 pin：VC 数组被淘汰时 `onEvict` 会删掉 `vcIndexMap` 里的位置，
    /// 但 `pageVC` 仍然持有并显示那些 VC。若当前章被淘汰，`findLocation` 从此
    /// 返回 nil —— 手势/音量键翻页、进度写回、书签上报全部静默失效，而且不会自愈。
    /// 预取是异步的：读者连点几个目录项时，旧章晚到的 put 足以把屏幕上的章挤出容量。
    private var pinned: Set<String> = []

    /// 淘汰回调：参数为被淘汰章节的 src 和对应的 VC 数组
    var onEvict: ((String, [UIViewController]) -> Void)?

    // MARK: - Init

    init(capacity: Int = 5) {
        precondition(capacity > 0, "LRU capacity 必须大于 0")
        self.capacity = capacity
    }

    // MARK: - Interface

    /// 获取章节页面数组；命中时更新 LRU 顺序
    func get(_ key: String) -> [UIViewController]? {
        guard let value = dict[key] else { return nil }
        touch(key)
        return value
    }

    /// 存入章节页面数组；超容量时淘汰最久未用的章节
    func put(_ key: String, value: [UIViewController]) {
        if dict[key] != nil {
            dict[key] = value
            touch(key)
            return
        }

        dict[key] = value
        order.append(key)

        if dict.count > capacity {
            // 跳过 pinned（屏幕上正在显示的那一章），也不要把**刚插入的**
            // 这一章当作淘汰对象。若其余条目全被 pin，宁可临时超出容量一格，
            // 也不能把当前页或刚加载好的页删掉。
            if let evictIndex = order.firstIndex(where: { $0 != key && !pinned.contains($0) }) {
                let evicted = order.remove(at: evictIndex)
                let evictedVCs = dict.removeValue(forKey: evicted)
                if let vcs = evictedVCs { onEvict?(evicted, vcs) }
                print("♻️ LRU 淘汰章节: \(evicted)（当前缓存 \(dict.count)/\(capacity)）")
            }
        }
    }

    func contains(_ key: String) -> Bool { dict[key] != nil }

    /// 运行期调整容量。
    ///
    /// `preloadPages` 可以在阅读器存活期间从设置页改动（iPad 分栏 / 外接屏）；
    /// 只放大预取窗口而不放大容量，预取结果会被 LRU 立刻淘汰，所以两者必须
    /// 一起变。缩容时立即淘汰最久未用的非 pinned 章节；若其余条目全被 pin，
    /// 宁可临时超出容量，也不淘汰屏幕上正在显示的章（与 `put` 同一口径）。
    func setCapacity(_ newValue: Int) {
        let clamped = max(1, newValue)
        guard clamped != capacity else { return }
        capacity = clamped

        while dict.count > capacity,
              let evictIndex = order.firstIndex(where: { !pinned.contains($0) }) {
            let evicted = order.remove(at: evictIndex)
            if let vcs = dict.removeValue(forKey: evicted) { onEvict?(evicted, vcs) }
            print("♻️ LRU 缩容淘汰章节: \(evicted)（当前缓存 \(dict.count)/\(capacity)）")
        }
    }

    /// 把某一章加入保护集合（可叠加）。用于 `spineLocationFor` 这类
    /// 还在确认当前章的场景；确认后调用 `pinOnly` 收敛成单章。
    func pin(_ key: String) {
        pinned.insert(key)
    }

    /// 只保护这一章（阅读器上屏后的通常口径）。
    func pinOnly(_ key: String) {
        pinned = [key]
    }

    func removeAll() {
        dict.removeAll()
        order.removeAll()
        pinned.removeAll()
    }

    // MARK: - Private

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }
}

// MARK: - 预取窗口

/// 邻章预取窗口的唯一计算入口。
///
/// P1-1 之前这里是写死的 `[idx - 1, idx + 1, idx + 2]`，设置页的
/// `preloadPages` 只展示不生效。现在：
/// - 向前固定预取 1 章（回翻是最常见的动作）；
/// - 向后按用户设置预取 `ahead` 章（0…`maxAhead`）；
/// - `pageCache` 容量与窗口联动，保证预取结果不会被 LRU 立刻挤掉。
///
/// 纯函数，可独立验证（见 `record-evidence/p11`）。
enum ReaderPrefetchWindow {

    /// 设置缺省 / 尚未落库时的向后章数。与 `AppSettings.preloadPages` 默认值同源。
    static let defaultAhead = AppSettings.defaultPreloadPages

    /// 向后预取上限。再大只会让已排版章节互相淘汰，净收益为负。
    static let maxAhead = 5

    /// 把持久化值收敛到可执行范围（旧数据可能是 0…20 的任意值）。
    static func normalizedAhead(_ raw: Int) -> Int {
        min(max(raw, 0), maxAhead)
    }

    /// 以 `center` 为当前章，返回应当预取的章节下标（不含当前章，已去重、升序）。
    static func indices(center: Int, count: Int, ahead: Int) -> [Int] {
        guard count > 0, center >= 0, center < count else { return [] }
        let ahead = normalizedAhead(ahead)

        var result: [Int] = []
        if center - 1 >= 0 { result.append(center - 1) }
        if ahead > 0 {
            for offset in 1...ahead where center + offset < count {
                result.append(center + offset)
            }
        }
        return result
    }

    /// `ChapterLRUCache` 的容量：当前章 + 前 1 章 + 后 `ahead` 章 + 1 格周转余量。
    ///
    /// 下限保持 5，与 P1-1 之前的容量一致——默认设置下内存占用不变。
    static func cacheCapacity(ahead: Int) -> Int {
        max(5, normalizedAhead(ahead) + 3)
    }
}
