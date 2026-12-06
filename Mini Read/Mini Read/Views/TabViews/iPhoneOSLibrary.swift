//
//  iPhoneOSLibrary.swift
//  TheNewVellium
//
//  iPhone 书库。标题与动作项在 tab 骨架的导航栏里，这里只排内容。
//
//  20pt 与 `iPhoneOSHomeView` 的水平边距是同一个值：切 tab 时网格
//  与统计卡的左右边缘对齐，不会出现「换了一页、内容往两边跳」。
//

import SwiftUI

struct iPhoneOSLibraryView: View {
    let sortOption: LibrarySortOption
    /// 总数由 `LibraryTabView` 的 `@Query` 统一取，书架自己不再 fetch 一遍。
    ///
    /// 它同时是空态的判据：0 本时网格整块换成 `LibraryEmptyStateView`。
    /// 两个 `@Query`（这里与 `BookCardFlowView` 内部）都是无谓词查询、跑在
    /// 同一个 `ModelContext` 上，同一轮更新里不会出现「计数为 0、网格却有书」。
    let bookCount: Int
    /// 导入入口。与导航栏那颗按钮是**同一个闭包**，最终落在 `TabsView` 的
    /// `.fileImporter` 上——空态不另开一条导入链路。
    let onImport: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isEmpty: Bool { bookCount == 0 }

    var body: some View {
        ScrollView {
            if isEmpty {
                LibraryEmptyStateView(onImport: onImport, alignment: .centered)
                    // 与网格同一组边距：空书位的顶边正好落在第一张封面的顶边，
                    // 导入第一本书时它填进的就是这个位置。
                    .padding(.vertical)
                    .padding(.horizontal, 20)
                    .transition(.opacity)
            } else {
                BookCardFlowView(sortOption: sortOption)
                    .padding(.vertical)
                    .padding(.horizontal, 20)

                // 0 本时不显示：空态已经交代了书架空着，再挂一个 "0 Books"
                // 只是把同一件事说第二遍，而且是更消极的那一遍。
                LibraryBookCountLabel(bookCount: bookCount)
            }
        }
        // 分支切换的动画必须挂在共同祖先上（与 `BookCardFlowView` 内部网格重排
        // 同一个道理）：空态退场与网格入场要落在同一个事务里，否则看起来像
        // 两件事先后发生。曲线复用网格那条，两处同速。
        .animation(BookCardFlowView.gridAnimation(reduceMotion: reduceMotion), value: isEmpty)
    }
}
