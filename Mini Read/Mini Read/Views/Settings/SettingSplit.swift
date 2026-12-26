import SwiftUI
import SwiftData
internal import UIKit

// MARK: - 路由枚举
enum SettingsRoute: Hashable, CaseIterable {
    // 阅读体验
    case typography
    case themeColor
    case pageTurning
    case readingAssist
    // 书库管理
    case libraryView
    case importFormat
    case storage
    // 笔记与标注
    case highlight
    // 系统设置
    case customize
    case general
    case performance
    case about
}

// MARK: - 菜单数据模型与分组
struct SettingsItem: Identifiable, Hashable {
    var id: SettingsRoute { route }
    let route: SettingsRoute
    let label: String
    /// SF Symbol 名称。图标统一走墨色单色（见 `SettingsIcon`），不再逐项配色。
    let icon: String
}

enum SettingsGroup: String, CaseIterable, Identifiable {
    case system = "系统设置"
    case reading = "阅读体验"
    case library = "书库管理"
    case notes = "笔记与标注"
    case other = "其他"
    
    var id: String { rawValue }
    
    var items: [SettingsItem] {
        switch self {
        case .system:
            return [
                SettingsItem(route: .general,   label: "通用设置", icon: "gearshape.fill"),
                SettingsItem(route: .customize, label: "个性化",   icon: "paintpalette.fill")
            ]
        case .reading:
            return [
                SettingsItem(route: .themeColor,    label: "主题与色彩", icon: "paintbrush.fill"),
                SettingsItem(route: .typography,    label: "文字排版",   icon: "textformat.size"),
                SettingsItem(route: .pageTurning,   label: "翻页与交互", icon: "hand.tap.fill"),
                SettingsItem(route: .readingAssist, label: "辅助功能",   icon: "accessibility")
            ]
        case .library:
            return [
                SettingsItem(route: .libraryView,  label: "视图与组织", icon: "square.grid.2x2.fill"),
                SettingsItem(route: .importFormat, label: "导入与格式", icon: "arrow.down.doc.fill"),
                SettingsItem(route: .storage,      label: "存储管理",   icon: "internaldrive.fill")
            ]
        case .notes:
            return [
                SettingsItem(route: .highlight, label: "高亮与标注", icon: "highlighter")
            ]
        case .other:
            return [
                SettingsItem(route: .performance, label: "性能优化",   icon: "speedometer"),
                SettingsItem(route: .about,       label: "关于与帮助", icon: "info.circle.fill")
            ]
        }
    }
}

// MARK: - Main Settings View (Responsive Split Layout)
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query private var settings: [AppSettings]
    @State private var selectedRoute: SettingsRoute? = nil
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var detailNavigationID = UUID()
    @State private var detailEntranceStep = 0
    @State private var hasPerformedInitialEntrance = false

    /// 顶部那一行只管头像，不再是统计入口。
    ///
    /// 它原来弹出 `ProfileView`，而那一页的四张指标卡与「阅读数据」详情页重复、
    /// 且四张卡全部 push 到同一页。ProfileView 已删除：84 天热力图与「已读完 N 本」
    /// 并进 `ReadingStatsView`，换头像就地完成。统计因此只有两个出口——
    /// 首页概览卡与阅读数据详情页，设置页不再插一层。
    @State private var showPhotoPicker = false
    @State private var isSavingAvatar = false

    /// 统一走 `appSettings()`：设置页必须写入阅读器读的那一条记录，
    /// 否则改了字体书里不会变（见 ModelContext.appSettings 的说明）。
    /// 这里保留 `@Query` 只是为了设置变化时触发本视图刷新。
    private var appSettings: AppSettings {
        modelContext.appSettings()
    }

    private var isRegular: Bool { hSizeClass == .regular }

    /// 选完照片后就地落盘：缩放与 JPEG 压缩在 `AvatarImageStore` 里做，
    /// 这里只负责「保存中」的可见状态。原属 ProfileView 的 AvatarHeader。
    private func handlePickedAvatar(_ image: UIImage) {
        isSavingAvatar = true

        Task {
            guard let data = image.jpegData(compressionQuality: 0.9) else {
                isSavingAvatar = false
                return
            }

            await AvatarImageStore.shared.commit(data: data)

            withAnimation(.easeInOut) {
                isSavingAvatar = false
            }
        }
    }

    var body: some View {
        Group {
            if isRegular {
                iPadLayout
            } else {
                iPhoneLayout
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .fullScreenCover(isPresented: $showPhotoPicker) {
            PhotoPickerView { image in
                guard let image else { return }
                handlePickedAvatar(image)
            }
            .ignoresSafeArea()
        }
        .onAppear(perform: handleOnAppear)
        .onChange(of: hSizeClass) { _, _ in
            handleSizeClassChange()
        }
        .onChange(of: selectedRoute) { _, _ in
            handleCompactSelectionChange()
        }
    }

    private var iPadLayout: some View {
        GeometryReader { geometry in
            let totalWidth = geometry.size.width
            // 响应式宽度调整：窄屏按比例分栏，宽屏固定 Sidebar 宽度
            let sidebarWidth: CGFloat = totalWidth < 680 ? max(240, totalWidth * 0.38) : 320
            
            HStack(spacing: 0) {
                // MARK: - 左侧一级菜单栏
                SidebarView(
                    selectedRoute: $selectedRoute,
                    showPhotoPicker: $showPhotoPicker,
                    isSavingAvatar: isSavingAvatar,
                    onSelect: { item in
                        select(item)
                    }
                )
                .frame(width: sidebarWidth)
                .background(.clear)

                // MARK: - 中央分割线
                Divider()
                    .ignoresSafeArea(.keyboard, edges: .vertical)

                // MARK: - 右侧二级菜单/详情页
                DetailContainerView(
                    selectedRoute: selectedRoute,
                    navigationID: detailNavigationID,
                    entranceStep: detailEntranceStep,
                    appSettings: appSettings,
                    destinationBuilder: destination(for:)
                )
                .frame(maxWidth: .infinity)
                .background(.clear)
            }
            
        }
    }

    private var iPhoneLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            iPhoneSidebar
        } detail: {
            DetailContainerView(
                selectedRoute: selectedRoute,
                navigationID: detailNavigationID,
                entranceStep: detailEntranceStep,
                appSettings: appSettings,
                destinationBuilder: destination(for:)
            )
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var iPhoneSidebar: some View {
        List(selection: $selectedRoute) {
            // 头像行已暂时隐藏（2026-12-26）。要恢复，取消下面整段注释即可：
            // 整段 Section 一起注释——留一个空 Section 会渲染出一张空卡片。
            // 卡片由 insetGrouped 的 Section 画，AccountRow 不自绘同色卡（避免卡中卡）；
            // 不设 listRowInsets，沿用与 SettingsListRow 相同的默认行内边距，
            // 头像左边缘与下方图标天然对齐。
            //
//            Section {
//                Button {
//                    triggerHaptic(.light)
//                    showPhotoPicker = true
//                } label: {
//                    AccountRow(isSaving: isSavingAvatar)
//                        .padding(.vertical, 6)
//                }
//                .buttonStyle(TactileCardStyle())
//            }

            ForEach(SettingsGroup.allCases) { group in
                Section(group.rawValue) {
                    ForEach(group.items) { item in
                        SettingsListRow(item: item)
                            .tag(item.route)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
//        .toolbar {
//            // 1. 导航栏右侧组
//            ToolbarItemGroup(placement: .navigationBarTrailing) {
//                Button(action: { }) {
//                    Image(systemName: "square.and.arrow.up")
//                }
//                Button(action: { }) {
//                    Image(systemName: "ellipsis")
//                }
//            }
//        }
    }

    private func handleOnAppear() {
        applyDefaultSelectionIfNeeded()

        guard isRegular else { return }
        guard !hasPerformedInitialEntrance else { return }
        hasPerformedInitialEntrance = true
        startDetailEntrance()
    }

    private func handleSizeClassChange() {
        if isRegular {
            applyDefaultSelectionIfNeeded()
            guard !hasPerformedInitialEntrance else { return }
            hasPerformedInitialEntrance = true
            startDetailEntrance()
        } else {
            // iPhone 进入设置时应停在侧边栏，不应自动选中并 push 详情。
            selectedRoute = nil
        }
    }

    private func applyDefaultSelectionIfNeeded() {
        guard isRegular, selectedRoute == nil else { return }
        selectedRoute = .general
    }

    private func handleCompactSelectionChange() {
        guard !isRegular, selectedRoute != nil else { return }

        var resetTransaction = Transaction()
        resetTransaction.disablesAnimations = true
        withTransaction(resetTransaction) {
            detailNavigationID = UUID()
            detailEntranceStep = 0
        }

        startDetailEntrance()
    }

    private func select(_ item: SettingsItem) {
        // 强制替换 NavigationStack，确保从旧菜单的二级页面退出。
        var resetTransaction = Transaction()
        resetTransaction.disablesAnimations = true
        withTransaction(resetTransaction) {
            detailNavigationID = UUID()
            detailEntranceStep = 0
        }

        withAnimation(.easeOut(duration: 0.16)) {
            selectedRoute = item.route
        }

        startDetailEntrance()
    }

    private func startDetailEntrance() {
        guard !reduceMotion else {
            detailEntranceStep = 2
            return
        }

        let spring = Animation.spring(response: 0.34, dampingFraction: 0.86, blendDuration: 0)
        withAnimation(spring.delay(0.02)) {
            detailEntranceStep = 1
        }
        withAnimation(spring.delay(0.08)) {
            detailEntranceStep = 2
        }
    }

    // MARK: - 路由 → 页面映射
    @ViewBuilder
    private func destination(for route: SettingsRoute) -> some View {
        switch route {
        case .typography:      TypographySettingsView(settings: appSettings)
        case .themeColor:      ThemeColorSettingsView(settings: appSettings)
        case .pageTurning:     PageTurningSettingsView(settings: appSettings)
        case .readingAssist:   ReadingAssistView(settings: appSettings)
        case .libraryView:     LibraryViewSettingsView(settings: appSettings)
        case .importFormat:    ImportFormatSettingsView(settings: appSettings)
        case .storage:         StorageSettingsView(settings: appSettings)
        case .highlight:       HighlightSettingsView(settings: appSettings)
        case .general:         GeneralSettingsView(settings: appSettings)
        case .performance:     PerformanceSettingsView(settings: appSettings)
        case .about:           AboutView()
        case .customize:       CustomizeSettingsView(settings: appSettings)
        }
    }
}

// MARK: - 左侧一级菜单视图 (SidebarView)
private struct SidebarView: View {
    @Binding var selectedRoute: SettingsRoute?
    @Binding var showPhotoPicker: Bool
    let isSavingAvatar: Bool
    let onSelect: (SettingsItem) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 顶部大标题栏
            HStack {
                Text("Settings")
                    .font(.system(size: 28, weight: .bold, design: .serif))
                    .foregroundColor(.primary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ScrollView(.vertical, showsIndicators: false) {
                // 分组之间原本靠卡片边界分隔；去掉卡片后只靠标题 + 间距，
                // 所以从 16 放宽到 20，避免两组粘成一片。
                VStack(spacing: 20) {
                    // 头像行已暂时隐藏（2026-12-26）。要恢复，取消下面整段注释即可。
                    // 内边距 16 是对齐算出来的：外层 12 + 16 = 28，与分组标题
                    // 和分组行（外层 12 + 行 16 = 28）的左边缘同一条线。
                    // 恢复时保留这张自绘卡片——侧栏分组已不再有卡片，
                    // 头像行作为身份区单独一张卡正好与设置分组拉开层级。
                    //
//                    Button {
//                        triggerHaptic(.light)
//                        showPhotoPicker = true
//                    } label: {
//                        AccountRow(isSaving: isSavingAvatar)
//                            .padding(.horizontal, 16)
//                            .padding(.vertical, 14)
//                            .background(
//                                RoundedRectangle(cornerRadius: 14, style: .continuous)
//                                    .fill(Color(.secondarySystemGroupedBackground))
//                            )
//                            .contentShape(Rectangle())
//                    }
//                    .buttonStyle(TactileCardStyle())
//                    .padding(.horizontal, 12)

                    // 各个分组菜单。
                    // iPad 侧栏不再把分组包成圆角卡：行直接坐在侧栏背景上，
                    // 选中高亮才是这一栏里唯一的圆角矩形。
                    // 之前是「卡 14 → 高亮 10 → 徽章 6.3」三层，高亮距卡边只有 6pt，
                    // 视觉上成了同心却没对齐的两层；而未选中行没有高亮，
                    // 所以只在选中后出现。iPadOS 设置侧栏本身也不分组卡。
                    ForEach(SettingsGroup.allCases) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 16)

                            VStack(spacing: 2) {
                                ForEach(group.items) { item in
                                    SidebarRow(
                                        item: item,
                                        isSelected: selectedRoute == item.route
                                    ) {
                                        onSelect(item)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - 设置图标（iPad 侧栏与 iPhone 列表共用）

/// 纯字形，不画底板。
///
/// 早先有墨色淡底 + 连续圆角方块，但一级菜单本来就坐在分组里，行上再套一层
/// 方块会让选中行出现「高亮 pill → 图标方块」两层圆角矩形。现在只留 SF Symbol：
/// 未选中 `.primary` 82%（浅色下是墨、深色下是纸白），选中切 App 强调色
/// （`appTintColorHex` 经 `Tabs` 的 `.tint` 注入）。
///
/// 保留 `side` 的 28pt 方形占位：图标列的宽度由它决定，去掉它文字起始线会左移，
/// iPad 侧栏与 iPhone 列表也就对不齐了。边长仍走 `@ScaledMetric`。
private struct SettingsIcon: View {
    let symbol: String
    var isHighlighted: Bool = false

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 28

    private var tint: Color { isHighlighted ? .accentColor : .primary }

    var body: some View {
        Image(systemName: symbol)
            // 没有底板后字形要自己撑住视觉重量：0.5 → 0.6（28pt 下约 17pt）。
            .font(.system(size: side * 0.6, weight: .semibold))
            .foregroundStyle(tint.opacity(isHighlighted ? 1 : 0.82))
            .minimumScaleFactor(0.6)
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

// MARK: - 左侧菜单行组件 (SidebarRow)
private struct SidebarRow: View {
    let item: SettingsItem
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SettingsIcon(symbol: item.icon, isHighlighted: isSelected)

                Text(item.label)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .accentColor : .primary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            // 横向 16 是对齐算出来的：外层 12 + 16 = 28，与分组标题
            // （外层 12 + 标题 16 = 28）同一条起始线。去掉分组卡后行内边距
            // 直接决定这条线，所以从 10 改成 16。
            .padding(.vertical, 8)
            .padding(.horizontal, 16)
            .background {
                if isSelected {
                    // 侧栏里唯一的圆角矩形。不再加 chevron：iPad 上选中是切换右侧
                    // detail 列，不是 push，箭头会把语义说反。
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - iPhone 侧栏列表行
private struct SettingsListRow: View {
    let item: SettingsItem

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: item.icon)

            Text(item.label)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.label)
    }
}

// MARK: - 右侧二级菜单/详情容器视图 (DetailContainerView)
private struct DetailContainerView<Content: View>: View {
    let selectedRoute: SettingsRoute?
    let navigationID: UUID
    let entranceStep: Int
    let appSettings: AppSettings
    let destinationBuilder: (SettingsRoute) -> Content

    var body: some View {
        NavigationStack {
            ZStack {
                if let route = selectedRoute {
                    destinationBuilder(route)
                        .transition(.opacity)
                } else {
                    ContentUnavailableView(
                        "请选择设置项",
                        systemImage: "book.pages",
                        description: Text("在左侧菜单中选择一项以调整阅读器与书库设置。")
                    )
                    .transition(.opacity)
                }
            }
            .modifier(DetailEntranceModifier(step: entranceStep))
        }
        .id(navigationID)
    }
}

private struct DetailEntranceModifier: ViewModifier {
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .opacity(step > 0 ? 1 : 0)
                .offset(y: step > 1 ? 0 : 12)
        }
    }
}

// MARK: - Account Card
struct AccountRow: View {
    /// 头像落盘中。由 `SettingsView` 持有，两端共用同一个状态。
    var isSaving: Bool = false

    @ObservedObject private var avatarStore = AvatarImageStore.shared

    /// 头像边长跟随动态字体；两种状态共用同一个尺寸，切换时布局不跳。
    @ScaledMetric(relativeTo: .body) private var avatarSide: CGFloat = 48

    var body: some View {
        HStack(spacing: 12) {
            avatar

            // 字号用文本样式，随动态字体缩放；副标题允许两行，窄侧栏不再截断。
            VStack(alignment: .leading, spacing: 2) {
                Text("个人头像")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(.primary)

                Text("仅存于本机，不会上传")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("更换头像")
    }

    /// 先定尺寸再裁圆：`scaledToFill` 的内容会溢出自身 bounds，
    /// 先 `clipShape` 再 `frame` 会让裁剪形状与最终尺寸对不上。
    /// 深色下照片边缘与卡片同色，补一条极淡描边把轮廓收住。
    @ViewBuilder
    private var avatar: some View {
        ZStack {
            if let img = avatarStore.avatarImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .fill(Color.accentColor.opacity(0.16))

                Text(AvatarImageStore.placeholderInitial)
                    .font(.system(size: avatarSide * 0.4, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: avatarSide, height: avatarSide)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .overlay(alignment: .bottomTrailing) { editBadge }
        .accessibilityHidden(true)
    }

    /// 相机徽标：没有它，这一行看起来只是个静态头像。
    private var editBadge: some View {
        ZStack {
            Circle()
                .fill(.thickMaterial)

            if isSaving {
                ProgressView()
                    .scaleEffect(0.55)
                    .tint(Color.accentColor)
            } else {
                Image(systemName: "camera.fill")
                    .font(.system(size: avatarSide * 0.19, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: avatarSide * 0.38, height: avatarSide * 0.38)
        .overlay(
            Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .offset(x: 2, y: 2)
    }
}

// MARK: - 按压效果

/// 触觉反馈卡片样式，模拟真实物理按压。
/// 原在 `ProfileSheet.swift`，那一页删除后只剩设置页在用，随使用方收在这里。
private struct TactileCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
