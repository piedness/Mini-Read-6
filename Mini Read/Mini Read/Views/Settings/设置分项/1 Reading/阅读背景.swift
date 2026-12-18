//
//  阅读背景.swift
//  TheNewVellium
//
//  阅读背景设置页。
//
//  页面的职责只有三件：让用户**看见**当前纸面、**挑**一张新纸面、**退回**默认。
//  所有解析规则与预设定义都在 `ReadingBackground.swift`，
//  这里只负责呈现，不重复任何回退逻辑。
//
//  Created by Max Piednes on 2026/2/16.
//

import SwiftUI
import SwiftData
internal import UIKit

// MARK: - 模式展示名

extension ReadingBackgroundMode {
    var shortName: String {
        switch self {
        case .solidColor: return "纯色"
        case .image:      return "纸张纹理"
        }
    }
}

// MARK: - 阅读背景

struct ThemeColorSettingsView: View {
    @Bindable var settings: AppSettings

    /// 上一次已经同步给阅读器的色值。
    ///
    /// 取色盘拖动是连续事件，这里记下"已送达"的值，把中间的连续变更合并成一次重排。
    @State private var syncedColorHex: String?

    private var mode: ReadingBackgroundMode {
        ReadingBackgroundMode(rawValue: settings.readingBackgroundMode) ?? ReadingBackgroundDefaults.mode
    }

    private var selectedColorHex: String { settings.readingBackgroundColorHex }

    // MARK: - Body

    var body: some View {
        List {
            Section {
                Picker("背景类型", selection: $settings.readingBackgroundMode) {
                    ForEach(ReadingBackgroundMode.allCases) { mode in
                        Text(mode.shortName).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .padding(.vertical, 4)
            } header: {
                Text("背景类型")
            }

            if mode == .image {
                paperSections
            } else {
                solidColorSections
            }

            Section {
                Button(role: .destructive) {
                    resetToDefaults()
                } label: {
                    HStack {
                        Spacer()
                        Text("恢复默认背景")
                        Spacer()
                    }
                }
                .accessibilityLabel("恢复默认阅读背景")
            }
        }
        .modifier(CustomListModifier(title: "阅读背景"))
        .onChange(of: settings.readingBackgroundMode) { _, _ in
            postChange()
        }
        .task(id: settings.readingBackgroundColorHex) {
            await syncColorChange()
        }
    }

    // MARK: - 纯色

    @ViewBuilder
    private var solidColorSections: some View {
        Section {
            PresetGrid(
                items: ReadingSolidPreset.all,
                isSelected: { isSelected($0) }
            ) { preset, selected in
                SolidColorPresetCard(preset: preset, isSelected: selected) {
                    select(preset)
                }
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        } header: {
            Text("预设纸色")
        }

        Section {
            ColorPicker(
                "自定义颜色",
                selection: customColorBinding,
                supportsOpacity: false
            )
        } header: {
            Text("自定义")
        }
    }

    // MARK: - 纸张纹理

    @ViewBuilder
    private var paperSections: some View {
        Section {
            PresetGrid(
                items: ReadingPaperPreset.allCases,
                // 选中态走 `readingBackground` 的解析结果而不是直接比对原始字符串：
                // 存量数据里可能是无扩展名的旧资源名，阅读器会回退到默认纸纹，
                // 设置页若自己比对就会「书里用着经典纸纹、这里一张都没选中」。
                isSelected: { settings.readingBackground.paperPreset == $0 }
            ) { preset, selected in
                PaperPresetCard(preset: preset, isSelected: selected) {
                    select(preset)
                }
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        } header: {
            Text("内置纸张")
        }
    }

    // MARK: - 选择

    private func isSelected(_ preset: ReadingSolidPreset) -> Bool {
        selectedColorHex.caseInsensitiveCompare(preset.hex) == .orderedSame
    }

    private func select(_ preset: ReadingSolidPreset) {
        guard !isSelected(preset) || mode != .solidColor else { return }

        settings.readingBackgroundMode     = ReadingBackgroundMode.solidColor.rawValue
        settings.readingBackgroundColorHex = preset.hex
        syncedColorHex                     = preset.hex

        triggerHaptic(.light)
        postChange()
    }

    private func select(_ preset: ReadingPaperPreset) {
        let alreadyApplied = mode == .image && settings.readingBackgroundImageSource == preset.rawValue
        guard !alreadyApplied else { return }

        settings.readingBackgroundMode        = ReadingBackgroundMode.image.rawValue
        settings.readingBackgroundImageSource = preset.rawValue

        // 先把位图解好，真正进书时建页发生在缓存命中之后
        ReadingBackgroundImageLoader.shared.prewarm(preset)

        triggerHaptic(.light)
        postChange()
    }

    // MARK: - 色盘同步

    /// 尾随去抖：拖动停止 0.5s 后才通知阅读器重排。
    ///
    /// `task(id:)` 在新值到来时会取消上一个任务，因此天然只保留最后一次。
    private func syncColorChange() async {
        guard let synced = syncedColorHex else {
            syncedColorHex = settings.readingBackgroundColorHex   // 首帧只建立基线
            return
        }
        guard synced != settings.readingBackgroundColorHex else { return }

        try? await Task.sleep(nanoseconds: ReadingBackgroundTiming.changeDebounceNanoseconds)
        guard !Task.isCancelled else { return }

        syncedColorHex = settings.readingBackgroundColorHex
        triggerHaptic(.light)
        postChange()
    }

    private var customColorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: settings.readingBackgroundColorHex) ?? .white },
            set: { newValue in
                settings.readingBackgroundColorHex = UIColor(newValue).srgbHexString
                    ?? ReadingBackgroundDefaults.colorHex
            }
        )
    }

    // MARK: - 重置

    private func resetToDefaults() {
        settings.resetReadingBackgroundToDefaults()
        syncedColorHex = ReadingBackgroundDefaults.colorHex
        triggerHaptic(.light)
        postChange()
    }

    // MARK: - 通知

    // 这里原本有一个判断开关的 `haptic()` 包装，现已删除：
    // 开关的判断收进了 `triggerHaptic` 内部（见 `Utils/Haptics.swift`），
    // 各页再包一层就是第二份真值，迟早会和总闸不一致。
    private func postChange() {
        NotificationCenter.default.post(name: .appSettingsDidChange, object: nil)
    }
}


// MARK: - 纯色预设卡片

/// 单张预设纸色。
///
/// 与内置纸张共用 `PresetTile` 外壳：方形色样、选中描边、角标对勾与加粗名称，
/// 两种背景类型切换时列表的观感、尺寸与交互保持一致。
private struct SolidColorPresetCard: View {
    let preset: ReadingSolidPreset
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        PresetTile(
            title: preset.name,
            isSelected: isSelected,
            hint: "设为阅读背景",
            onTap: onTap
        ) {
            preset.color
        }
    }
}

// MARK: - 预设网格

/// 预设卡片网格（内置纸张与纯色预设共用）。
///
/// 早先纸张列表把 8 张固定 80pt 的卡片塞进一条 `HStack`：列表行会把超出的部分裁掉，
/// iPhone 上只露出 4 张、两侧还各切掉半张；iPad 分栏 / 台前调度变窄时同样被裁，
/// 宽屏上则缩在左侧留出一大片空白。纯色列表则是固定高度的横条色块，
/// 与纸张卡片不是一套视觉语言。现在两边都走这个网格：卡片边长统一按
/// 8 张内置纸张的基准网格来定（同一宽度下两种卡片一样大），列数按可用宽度排，
/// 项数不足一行时整块左对齐（与纸张网格第一列对齐），任何尺寸下全部预设都完整可见。
private struct PresetGrid<Item: Identifiable, Card: View>: View {
    let items: [Item]
    let isSelected: (Item) -> Bool
    @ViewBuilder let card: (Item, Bool) -> Card

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var availableWidth: CGFloat = 0

    private var arrangement: PresetGridLayout.Arrangement {
        PresetGridLayout.arrangement(
            for: availableWidth,
            itemCount: items.count,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
    }

    private var columns: [GridItem] {
        let arrangement = arrangement
        // 首帧还没量到宽度：先用弹性列铺满，量到宽度后再切成固定边长。
        guard availableWidth > 0 else {
            return Array(
                repeating: GridItem(.flexible(), spacing: PresetGridLayout.spacing, alignment: .top),
                count: arrangement.columns
            )
        }
        return Array(
            repeating: GridItem(.fixed(arrangement.cardSide), spacing: PresetGridLayout.spacing, alignment: .top),
            count: arrangement.columns
        )
    }

    var body: some View {
        // `.leading`：iPad 横屏上纯色卡片只有 6 张、不足一行时，整块贴左排，
        // 第一张与纸张网格的第一列对齐，而不是在行内居中。
        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                card(item, isSelected(item))
            }
        }
        .padding(.vertical, 4)
        // 只读取宽度、不参与布局：列数与边长随列表行宽变化，旋转 / 分栏 / 台前调度改窗口大小时即时重排。
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            availableWidth = width
        }
    }
}

/// 预设网格的排版计算。
///
/// 卡片边长只由「8 张内置纸张」这套基准网格决定：同一宽度下，纯色卡片与纸张卡片
/// 的边长完全相同，不会因为纯色只有 6 个就排得更少、卡片更大。
/// 基准列数按可用宽度枚举打分（边长离理想值越近越好，残行扣分）——
/// 8 张纸在手机上排成 4×2、在 iPad 横屏上排成一行 8 张。
///
/// 实际列数分两种情形：
/// - 项数多于基准列数（如 iPhone 上的 6 个纯色、窄屏上的 8 张纸）：直接用基准列数，
///   每一格都与纸张卡片列对齐（iPhone 上两种列表都是 4 列，纯色排成 4 + 2）；
/// - 项数不超过基准列数（如 iPad 横屏的 6 个纯色）：取不超过基准列数的最大约数，
///   每行都排满（6 → 6×1），整块左对齐。
private enum PresetGridLayout {
    /// 卡片间距。
    static let spacing: CGFloat = 12
    /// 卡片最小宽度：再窄，「纸纹 0214」这类名称就放不下一行了。
    static let minCardWidth: CGFloat = 64
    /// 视觉上最舒服的卡片边长。
    static let idealCardWidth: CGFloat = 96
    /// 最多列数：与内置纸张数量一致，再多单张卡片就小于最小宽度了。
    static let maxColumns: Int = 8
    /// 卡片尺寸基准：内置纸张固定 8 张。
    static let referenceItemCount: Int = 8

    /// 一次排版的结论：列数与卡片边长。
    struct Arrangement: Equatable {
        /// 实际列数
        let columns: Int
        /// 卡片边长（正方形，宽 = 高）
        let cardSide: CGFloat
    }

    static func arrangement(
        for width: CGFloat,
        itemCount: Int,
        spacing: CGFloat = spacing,
        isAccessibilitySize: Bool = false
    ) -> Arrangement {
        let referenceColumns = self.referenceColumns(
            for: width,
            spacing: spacing,
            isAccessibilitySize: isAccessibilitySize
        )
        guard width > 0, itemCount > 0 else {
            return Arrangement(columns: referenceColumns, cardSide: 0)
        }

        let side = cardWidth(for: referenceColumns, width: width, spacing: spacing)
        // 项数放得下基准列数时直接按基准列数排（iPhone 上纯色与纸张同为 4 列）；
        // 项数比基准列数少时，按能整除项数的列数排（iPad 横屏 6 个纯色排成一行 6 张，左对齐）。
        let columns = itemCount > referenceColumns
            ? referenceColumns
            : largestDivisor(of: itemCount, notExceeding: referenceColumns)
        return Arrangement(columns: columns, cardSide: side)
    }

    /// 基准列数：8 项基准网格在当前宽度下的列数。
    static func referenceColumns(
        for width: CGFloat,
        spacing: CGFloat = spacing,
        isAccessibilitySize: Bool = false
    ) -> Int {
        columnCount(
            for: width,
            itemCount: referenceItemCount,
            spacing: spacing,
            isAccessibilitySize: isAccessibilitySize
        )
    }

    /// 列宽，即卡片边长。
    static func cardWidth(for columns: Int, width: CGFloat, spacing: CGFloat = spacing) -> CGFloat {
        guard columns > 0 else { return 0 }
        return max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    /// 不超过上限的最大约数：保证每行都排满。
    static func largestDivisor(of itemCount: Int, notExceeding limit: Int) -> Int {
        let upper = max(1, min(itemCount, limit))
        return (1...upper).reversed().first { itemCount % $0 == 0 } ?? 1
    }

    /// 按宽度打分选基准列数（只用于 8 项基准网格）。
    private static func columnCount(
        for width: CGFloat,
        itemCount: Int,
        spacing: CGFloat = spacing,
        isAccessibilitySize: Bool = false
    ) -> Int {
        let upperBound = max(1, min(itemCount, maxColumns))
        let fallback = isAccessibilitySize ? min(2, upperBound) : min(4, upperBound)
        guard itemCount > 0, width > 0 else { return fallback }

        // 辅助功能字号下名称本身会大一圈，列宽下限同步抬高，让卡片少排几列。
        let minimum = isAccessibilitySize ? minCardWidth * 2 : minCardWidth
        let fitting = (1...upperBound).filter {
            cardWidth(for: $0, width: width, spacing: spacing) >= minimum
        }
        guard !fitting.isEmpty else { return 1 }

        func cost(_ columns: Int) -> CGFloat {
            let deviation = abs(cardWidth(for: columns, width: width, spacing: spacing) - idealCardWidth)
            // 残行扣分：宁可换一种列数，也不要为了凑近理想边长留下「6 + 2」这种尾巴。
            return deviation + (itemCount % columns == 0 ? 0 : 30)
        }

        return fitting.min { lhs, rhs in
            let lhsCost = cost(lhs), rhsCost = cost(rhs)
            return lhsCost == rhsCost ? lhs < rhs : lhsCost < rhsCost
        } ?? fallback
    }
}

// MARK: - 预设卡片外壳

/// 预设卡片的共用外壳：方形色样 + 名称。
///
/// 选中态同时用三处信号表达——强调色描边、色样右上角的对勾徽标、名称加粗——
/// 不靠颜色单独承载状态。对勾放在色样角上而不是名称旁边：选中时名称宽度不变，
/// 卡片和相邻卡片都不会跟着抖一下。
private struct PresetTile<Swatch: View>: View {
    let title: String
    let isSelected: Bool
    let hint: String
    let onTap: () -> Void
    @ViewBuilder let swatch: () -> Swatch

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 8) {
                // 边长跟随列宽的正方形：手机上约 75–105pt，iPad 横屏约 90–150pt，不再写死尺寸。
                swatch()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                            lineWidth: isSelected ? 2.5 : 1
                        )
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            selectionBadge
                                .padding(5)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }

                Text(title)
                    .font(.footnote.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PresetCardButtonStyle())
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72),
            value: isSelected
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isSelected ? "" : hint)
    }

    private var selectionBadge: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Color.accentColor))
            .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
    }
}

// MARK: - 纸张纹理卡片

/// 单张内置纸张：方形纸样 + 名称，外壳与纯色预设共用 `PresetTile`。
private struct PaperPresetCard: View {
    let preset: ReadingPaperPreset
    let isSelected: Bool
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thumbnail: UIImage?

    var body: some View {
        PresetTile(
            title: preset.displayName,
            isSelected: isSelected,
            hint: "设为阅读背景",
            onTap: onTap
        ) {
            // 缩略图未就绪时先铺兜底色，避免卡片出现空白或闪色。
            (Color(hex: preset.fallbackColorHex) ?? .white)
                .overlay {
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    }
                }
        }
        .task {
            await loadThumbnailIfNeeded()
        }
    }

    // MARK: 缩略图

    @MainActor
    private func loadThumbnailIfNeeded() async {
        guard thumbnail == nil else { return }

        let image = await ReadingBackgroundImageLoader.shared.imageAsync(
            for: preset,
            pixelDimension: ReadingBackgroundImageLoader.thumbnailPixelDimension
        )
        guard !Task.isCancelled, let image else { return }

        // 位图解好后淡入，避免卡片在滚动 / 重建时闪一下。
        if reduceMotion {
            thumbnail = image
        } else {
            withAnimation(.easeOut(duration: 0.2)) { thumbnail = image }
        }
    }
}

/// 预设卡片的按压反馈：轻微缩小并压暗，松手回弹；Reduce Motion 下不做缩放。
private struct PresetCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.15),
                value: configuration.isPressed
            )
    }
}
