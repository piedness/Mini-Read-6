//
//  ReaderSession.swift
//  Mini Read
//
//  阅读会话的持久化：上次读到哪本、是不是读者主动关掉的。
//

import Foundation

/// 阅读会话的落盘记录。
///
/// ## 它解决什么问题
/// 阅读器的呈现状态长在各入口的 `@State` 里（书卡片的 `isShowFullscreen`、
/// 书单页的 `readingBook`、搜索页的导航栈）。进程在后台被系统回收后冷启动，
/// 整棵视图树重建，这些局部状态全部回初值——读者看到的就是「阅读界面
/// 自己退了、回到书库」。
///
/// 阅读**位置**本来就有救：`lastReadSrc` + `PageProgress` 会还原到具体页码。
/// 缺的只是「上次读的是哪本书」。这里就只补这一条线索：
///
/// - 打开阅读器时记下书键；
/// - **读者主动关闭**时按书键清除；
/// - 冷启动时外壳（`TabsView`）用它把书找回来，恢复阅读界面。
///
/// 这条恢复行为受「阅读体验 → 辅助功能 → 启动恢复 → 启动时回到上次阅读」
/// 控制（`AppSettings.restoreReaderOnLaunch`，默认关闭）。开关只决定**要不要恢复**，
/// 记键动作照常发生——这样读者在阅读中途打开开关，下一次冷启动就能生效。
///
/// ## 为什么清键挂在「主动关闭」而不是 `onDisappear`
/// `onDisappear` 分不清「读者关掉了阅读器」和「阅读器所在的子树被拆掉了」
/// （尺寸类切换、场景重连、进程退出）。用它清键，后者会把恢复线索一起抹掉，
/// 正好丢掉要救的那种情况。所以只有明确的关闭动作（关闭按钮 / 错误页关闭 /
/// 从书库移除）才清。
///
/// 代价是：若某条路径把阅读器非正常收掉，键会留着，下次启动会把读者送回
/// 那本书。对阅读器来说这是安全的方向——宁可多恢复一次，也不要丢掉进度。
enum ReaderSessionStore {

    /// 与 `PageProgress` / `Bookmark` 同一口径的书键：`bookExtrSubdir.path`。
    private static let storageKey = "MiniRead.activeReaderBookKey"

    /// 上次没有主动关闭的阅读会话。nil = 上次退出时不在阅读器里。
    static var activeBookKey: String? {
        UserDefaults.standard.string(forKey: storageKey)
    }

    /// 记下「这本书正在读」。
    static func markOpen(bookKey: String) {
        UserDefaults.standard.set(bookKey, forKey: storageKey)
    }

    /// 读者主动关闭阅读器。
    ///
    /// 只有键仍属于这本书时才清除：关掉 A 又立刻打开 B 时，A 的退场回调
    /// 可能晚于 B 的打开动作，那一下不能把 B 的标记抹掉。
    static func clear(bookKey: String) {
        guard activeBookKey == bookKey else { return }
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    /// 丢弃这条恢复线索。以下情形共用：
    ///
    /// - 书已经不在库里（被删 / 目录被清理）；
    /// - 读者关掉了「启动时回到上次阅读」（见 `AppSettings.restoreReaderOnLaunch`，
    ///   入口在「阅读体验 → 辅助功能 → 启动恢复」，默认关闭）。
    ///
    /// 第二种情形同样要丢：键只为「冷启动把阅读器接回来」而存在，功能关掉后
    /// 留着它没有意义，反而会在读者某天重新打开开关时，把很久以前的会话
    /// 突然拽出来。**阅读位置不受影响**——那是 `PageProgress` 的职责。
    static func clearStale() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}
