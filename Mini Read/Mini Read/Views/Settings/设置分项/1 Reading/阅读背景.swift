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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 12)], spacing: 14) {
                ForEach(ReadingSolidPreset.all) { preset in
                    SolidColorSwatch(
                        preset: preset,
                        isSelected: isSelected(preset)
                    ) {
                        select(preset)
                    }
                }
            }
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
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
            PaperPresetGrid(
                // 选中态走 `readingBackground` 的解析结果而不是直接比对原始字符串：
                // 存量数据里可能是无扩展名的旧资源名，阅读器会回退到默认纸纹，
                // 设置页若自己比对就会「书里用着经典纸纹、这里一张都没选中」。
                selectedPreset: settings.readingBackground.paperPreset,
                onSelect: { select($0) }
            )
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


// MARK: - 纯色色卡

private struct SolidColorSwatch: View {
    let preset: ReadingSolidPreset
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(preset.color)
                        .frame(height: 56)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        }

                    if isSelected {
                        // 对勾用该色自身的对比墨色画：白纸上画深勾、夜读上画浅勾
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(
                                ReadingTextTone(contrastingFor: preset.hex).swiftUIInk
                            )
                            .transition(.scale.combined(with: .opacity))
                    }
                }

                Text(preset.name)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - 内置纸张网格

/// 内置纸张的自适应网格。
///
/// 旧实现把 8 张固定 80pt 的卡片塞进一条 `HStack`：列表行会把超出的部分裁掉，
/// iPhone 上只露出 4 张、两侧还各切掉半张；iPad 分栏 / 台前调度变窄时同样被裁，
/// 宽屏上则缩在左侧留出一大片空白。这里改成按可用宽度算列数的网格——
/// 窄屏 4 列两行、宽屏 8 列一行，任何尺寸下 8 张纸都完整可见并铺满整行。
private struct PaperPresetGrid: View {
    let selectedPreset: ReadingPaperPreset?
    let onSelect: (ReadingPaperPreset) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var availableWidth: CGFloat = 0

    private let presets = ReadingPaperPreset.allCases

    private var columns: [GridItem] {
        let count = PaperGridLayout.columnCount(
            for: availableWidth,
            itemCount: presets.count,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
        return Array(
            repeating: GridItem(.flexible(), spacing: PaperGridLayout.spacing, alignment: .top),
            count: count
        )
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .center, spacing: 14) {
            ForEach(presets) { preset in
                PaperPresetCard(
                    preset: preset,
                    isSelected: selectedPreset == preset
                ) {
                    onSelect(preset)
                }
            }
        }
        .padding(.vertical, 4)
        // 只读取宽度、不参与布局：列数随列表行宽变化，旋转 / 分栏 / 台前调度改窗口大小时即时重排。
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            availableWidth = width
        }
    }
}

/// 纸张网格的列数计算。
///
/// 没有用 `GridItem(.adaptive)`：自适应列只按最小宽度往里塞列，
/// 8 张卡在宽屏上会被分进 10 列、右侧空出两列，在窄屏上又可能排成 3+3+2 的残行。
/// 这里按可用宽度枚举列数并打分：卡片边长离理想值越近越好，出现残行要扣分——
/// 于是 8 张纸在手机上自然排成 4×2，在 iPad 横屏上排成一行 8 张。
private enum PaperGridLayout {
    /// 卡片间距，与纯色色卡网格的列间距保持一致。
    static let spacing: CGFloat = 12
    /// 卡片最小宽度：再窄，「纸纹 0214」这类名称就放不下一行了。
    static let minCardWidth: CGFloat = 64
    /// 视觉上最舒服的卡片边长。
    static let idealCardWidth: CGFloat = 96
    /// 最多列数：与内置纸张数量一致，再多单张卡片就小于最小宽度了。
    static let maxColumns: Int = 8

    static func columnCount(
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
        let cardWidth: (Int) -> CGFloat = { columns in
            (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        }
        let fitting = (1...upperBound).filter { cardWidth($0) >= minimum }
        guard !fitting.isEmpty else { return 1 }

        func cost(_ columns: Int) -> CGFloat {
            let deviation = abs(cardWidth(columns) - idealCardWidth)
            // 残行扣分：宁可换一种列数，也不要为了凑近理想边长留下「6 + 2」这种尾巴。
            return deviation + (itemCount % columns == 0 ? 0 : 30)
        }

        return fitting.min { lhs, rhs in
            let lhsCost = cost(lhs), rhsCost = cost(rhs)
            return lhsCost == rhsCost ? lhs < rhs : lhsCost < rhsCost
        } ?? fallback
    }
}

// MARK: - 纸张纹理卡片

/// 单张内置纸张：方形纸样 + 名称。
///
/// 选中态同时用三处信号表达——强调色描边、纸样右上角的对勾徽标、名称加粗——
/// 不靠颜色单独承载状态。对勾放在纸样角上而不是名称旁边：选中时名称宽度不变，
/// 卡片和相邻卡片都不会跟着抖一下。
private struct PaperPresetCard: View {
    let preset: ReadingPaperPreset
    let isSelected: Bool
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var thumbnail: UIImage?

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 8) {
                thumbnailView

                Text(preset.displayName)
                    .font(.footnote.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PaperCardButtonStyle())
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72),
            value: isSelected
        )
        .task {
            await loadThumbnailIfNeeded()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(preset.displayName)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(isSelected ? "" : "设为阅读背景")
    }

    // MARK: 纸样

    private var thumbnailView: some View {
        // 边长跟随列宽的正方形：iPhone 上约 75pt，iPad 横屏约 90–112pt，不再写死 80pt。
        (Color(hex: preset.fallbackColorHex) ?? .white)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                }
            }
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
    }

    private var selectionBadge: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Color.accentColor))
            .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5))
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

        // 占位先用兜底色铺着，位图解好后淡入，避免卡片在滚动 / 重建时闪一下。
        if reduceMotion {
            thumbnail = image
        } else {
            withAnimation(.easeOut(duration: 0.2)) { thumbnail = image }
        }
    }
}

/// 纸张卡片的按压反馈：轻微缩小并压暗，松手回弹；Reduce Motion 下不做缩放。
private struct PaperCardButtonStyle: ButtonStyle {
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
