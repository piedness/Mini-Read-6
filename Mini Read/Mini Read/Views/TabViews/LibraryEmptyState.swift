//
//  LibraryEmptyState.swift
//  Mini Read
//
//  书库空态：书架上还没有书时，占据网格原本位置的那块内容。

import SwiftUI
internal import UIKit

struct LibraryEmptyStateView: View {

    /// 整块内容在可用宽度里的对齐方式。
    ///
    /// - `centered`：iPhone。列宽约 166，左对齐会显得像"缺了一角"。
    /// - `leading`：iPad。窗口宽度是用户拖出来的，居中会让整块飘在上千点的
    ///   空白中央；左对齐读作"首列第一本"。
    enum ContentAlignment: Equatable {
        case centered
        case leading
    }

    /// 导入动作。
    ///
    /// 由平台视图从 `LibraryTabView` 一路传下来的**同一条**链路，最终落在
    /// `TabsView` 的 `.fileImporter` 上。这里绝不自己挂一个 picker：
    /// 判重（内容哈希）、安全作用域、失败提示都只应有一份，
    /// 第二份必然与第一份漂移。
    let onImport: () -> Void

    let alignment: ContentAlignment

    /// 只读会话（容器 `allowsSave == false`）。见 `readOnlyNotice`。
    @Environment(\.isReadOnlyStore) private var isReadOnlyStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: - 尺寸

    /// 空书位的几何。
    ///
    /// 130 × 195 既是 2:3 的书衣开本，也是 `BookCardFlowView` 里 `minCardWidth`
    /// 的取值：书位与一张封面同高，读者才会把它读成"这里能放一本书"，
    /// 而不是"这里有个按钮"。
    private enum Metrics {
        static let slotWidth: CGFloat = 130
        static let slotHeight: CGFloat = 195
        /// 与封面同一族的圆角（封面走 `premiumHardcoverStyle` 的 4pt，
        /// 书卡容器 6pt）：导入第一本书时，书位与封面几乎同轮廓。
        static let slotCornerRadius: CGFloat = 6
        /// 加号圆盘。它不是命中目标（整块书位都是），只是把这枚图标托住：
        /// 44pt 在 130×195 的留白里有分量，又不至于抢成一颗独立的图标按钮。
        static let plusDiameter: CGFloat = 44
        /// 书位与书名之间的缝。比书卡的 6pt 略宽：空态只有这一个元素，
        /// 留白多一点才不显得挤。
        static let slotToCaption: CGFloat = 12
    }

    // MARK: - 派生

    private var horizontalAlignment: HorizontalAlignment {
        alignment == .centered ? .center : .leading
    }

    private var textAlignment: TextAlignment {
        alignment == .centered ? .center : .leading
    }

    private var frameAlignment: Alignment {
        Alignment(horizontal: horizontalAlignment, vertical: .center)
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: horizontalAlignment, spacing: 0) {
            if isReadOnlyStore {
                readOnlyNotice
            } else {
                importButton
            }
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
    }

    // MARK: - 主按钮

    /// 主按钮：一颗"空书位"。
    ///
    /// 它同时是两件事——书架上那个还空着的位置，和唯一的导入入口。
    /// 合成一个控件、而不是"空书位 + 下面再摆一颗按钮"，是因为两者本来就指着
    /// 同一件事：点这块空白，书就填进这块空白。分成两个元素，读者要先读完
    /// 两段说明才知道该点哪个。
    ///
    /// ## 为什么不用 `.borderedProminent`
    /// 系统会把强调色铺满整个 130×195 的边框形状（外面还要再垫一圈内边距），
    /// 得到一大块实心色板：书位的轮廓被它吃掉，用户选的强调色还会把书架
    /// 压成一块背景板。空态里一本书都没有，这块就是全屏唯一的内容，
    /// 它该像"空位"，不该像"色块"。
    ///
    /// ## 为什么书名在书位外面
    /// 书位的尺寸是固定的（要贴合网格），而文字要跟随 Dynamic Type 长大。
    /// 把书名塞进 130×195 里，辅助功能大字号下只剩截断一条路；放到书位下方，
    /// 它可以自由换行，位置又正好落在一本书的书名/作者那一行上。
    private var importButton: some View {
        Button {
            // 与「切换排序」同一档触感：这是一次轻点，不是结果通知。
            // 开关判断在 `triggerHaptic` 内部（见 `Utils/Haptics.swift`）。
            triggerHaptic(.light)
            onImport()
        } label: {
            VStack(alignment: horizontalAlignment, spacing: Metrics.slotToCaption) {
                emptySlot
            }
            // 书位下沿与书名之间那道 12pt 的缝也算命中区域：
            // 手指落在两者之间不该落空。
            .contentShape(Rectangle())
        }
        .buttonStyle(ImportSlotButtonStyle(reduceMotion: reduceMotion))
        // 自定义按钮样式不会自带指针悬停效果（系统样式有）。iPad 接上触控板/
        // 鼠标时，整块书位在指针下亮一下，才和别的按钮是同一类东西。
        .hoverEffect(.highlight)
        // 与导航栏那颗按钮对**同一动作**的描述逐字一致：两个入口说的是同一件事，
        // 就不该有两种说法。
        .accessibilityLabel("Import Book")
        .accessibilityHint("Adds an EPUB file to your library")
    }

    /// 空书位：虚线的书形留白 + 一枚加号。
    ///
    /// ## 为什么是虚线
    /// 实心块在这个尺寸上会被读成"封面加载失败"——`BookCardView` 的占位封面
    /// 正是一块实心材质 + 一枚 `book.closed`。虚线是留白语汇，说的是
    /// "这里还没有书"，与"这本书坏了"区分得开。
    ///
    /// 线稿还有一层实际好处：书库背景可能是用户选的任意照片，实心填充在
    /// 照片上要么消失、要么糊成一块，只有描边在任何底色上都立得住。
    private var emptySlot: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Metrics.slotCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.045))

            RoundedRectangle(cornerRadius: Metrics.slotCornerRadius, style: .continuous)
                // `strokeBorder` 而不是 `stroke`：描边向内收半个线宽，
                // 落在书位轮廓以内，与上面那层填充严丝合缝。
                .strokeBorder(
                    Color.primary.opacity(0.24),
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                )

            // 加号落在书位正中，用一枚 44pt 的圆盘托住：
            // 裸加号飘在 130×195 的空白里会显得没有着落。
            //
            // 圆盘铺强调色（用户在「个性化」里选的那个，与书卡上"未读"圆点
            // 同一套语汇），加号本身用 `.primary`：强调色可以是任意颜色，
            // 浅黄或亮绿压在同一色的淡底上就看不见了。空态里只有这一枚图标，
            // 它的可读性不能交给用户的选择。
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: Metrics.plusDiameter, height: Metrics.plusDiameter)
                .background {
                    Circle()
                        .fill(.tint)
                        .opacity(0.16)
                }
        }
        .frame(width: Metrics.slotWidth, height: Metrics.slotHeight)
        // 书位里没有可读的文字：动作由下方的书名和按钮的 label 交代，
        // 这里再念一次"加号"只是噪音。
        .accessibilityHidden(true)
    }

    // MARK: - 只读

    /// 只读会话的空态。
    ///
    /// 这条分支以前什么都不画：0 本书 + 只读 = 一整页空白，读者既不知道
    /// 书库是空的，也不知道为什么导不进来。而导入在只读会话里必然失败
    /// （磁盘写成功、`save()` 失败，留下 `StorageAnalyzer` 统计的孤儿目录），
    /// 所以这里给的是说明，不是一颗按下去只会出错的按钮。
    private var readOnlyNotice: some View {
        Text("This session is read-only, so books can't be added.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(textAlignment)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            // 300 是这段说明的阅读宽度上限：再宽，iPad 上会拉成一整行长文。
            .frame(maxWidth: 300, alignment: frameAlignment)
    }
}

// MARK: - 按压反馈

/// 空书位的按压反馈：轻微内缩 + 变淡。
///
/// 不复用 `GlassPressButtonStyle`：那个样式是给阅读页的玻璃圆盘用的，反馈由
/// 玻璃自己给；这里是一块线稿留白，没有表面可以"亮起来"，只能靠整体收缩与
/// 变淡表达"按进去了"。
///
/// 收缩幅度取 0.97 而非 0.94：它是整块书位（130×195），幅度再大就会和网格里
/// 卡片的缩放转场撞在一起，读起来像"整页在动"。
private struct ImportSlotButtonStyle: ButtonStyle {

    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion || !configuration.isPressed ? 1 : 0.97)
            // 减弱动态效果下仍保留变淡：透明度不是前庭刺激，不属于该系统设置
            // 要压制的那类动效，只是把时长压短（与 `BookCard` 的角标归位同一取舍）。
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(animation, value: configuration.isPressed)
    }

    private var animation: Animation {
        reduceMotion ? .easeOut(duration: 0.12)
                     : .spring(response: 0.3, dampingFraction: 0.72)
    }
}
