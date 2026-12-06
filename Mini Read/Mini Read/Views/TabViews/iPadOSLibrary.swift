//
//  iPadOSLibrary.swift
//  TheNewVellium
//
//  iPad 书库。导航栏在 tab 骨架里（iPad 不设页面标题），这里只排内容。
//
//  与 iPhone 版的差别不只是边距：iPad 的窗口宽度是用户拖出来的，
//  一行放几本由 `BookCardFlowView` 按可用宽度算，所以这里只决定
//  「网格与窗口边缘之间留多少」，不写死列数。
//

import SwiftUI

struct iPadOSLibraryView: View {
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

            HStack {
                Text("Library")
                    .font(.largeTitle)
                    .fontDesign(.serif)
                    .bold()
                Spacer()
            }
            .padding(.horizontal, 40)
            .padding(.top, 12)

            if isEmpty {
                // 左对齐：窗口是用户拖出来的，居中会让整块飘在上千点的空白中央。
                // 与网格同一组边距，空书位就落在首列第一本的位置上。
                LibraryEmptyStateView(onImport: onImport, alignment: .leading)
                    .padding(.horizontal, 40)
                    .transition(.opacity)
            } else {
                BookCardFlowView(sortOption: sortOption)
                    // 40pt：iPad 上网格贴着窗口边缘会显得局促，
                    // 也给右侧的浮动按钮留出视觉余量（Home 用的是同一个值）。
                    .padding(.horizontal, 40)

                // 0 本时不显示：空态已经交代了书架空着。
                LibraryBookCountLabel(bookCount: bookCount)
            }
        }
        // 与 iPhone 版同一个理由：分支切换的动画挂在共同祖先上，
        // 曲线复用网格那条，两处同速。
        .animation(BookCardFlowView.gridAnimation(reduceMotion: reduceMotion), value: isEmpty)
    }
}
