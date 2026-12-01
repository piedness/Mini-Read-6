import SwiftUI
import PhotosUI
internal import UIKit
import SwiftData

struct ProfileView: View {

    @Query private var books: [bookItem]
    @Query private var progressRecords: [ReadingProgressRecord]
    @Query(sort: \ReadingSession.endedAt)
    private var readingSessions: [ReadingSession]
    @Query private var bookmarks: [Bookmark]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable var settings: AppSettings

    /// 与首页、统计详情同一份聚合结果（`ReadingStatsEngine`）。
    /// 个人页不再自己算今日 / 连续 / 总时长——旧实现只扫 session，
    /// 与首页用「session + 已读章节 + 最近打开」算出来的连续天数天然对不上。
    @State private var snapshot: ReadingStatsSnapshot?

    /// 统计卡点击进入「阅读数据」详情。所有卡片都通向同一页：
    /// 那一页本来就按区块回答了「读了什么 / 读得怎么样」，
    /// 为一个数字再造四个详情页只会让信息分叉。
    @State private var showsStatsDetail = false

    // 动画状态控制：用于递进式出场动效
    @State private var appearStep: Int = 0

    private var themeColor: Color {
        Color(hex: settings.appTintColorHex) ?? .blue
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    
                    // 1. 视差头像 (带向下拖拽放大效果)
                    parallaxAvatar
                        .offset(y: appearStep > 0 ? 0 : 20)
                        .opacity(appearStep > 0 ? 1 : 0)
                    
                    // 2. 热力图
                    heatmapSection
                        .padding(.horizontal)
                        .offset(y: appearStep > 1 ? 0 : 20)
                        .opacity(appearStep > 1 ? 1 : 0)
                    
                    // 3. 统计网格
                    statsGrid
                        .padding(.horizontal)
                        .offset(y: appearStep > 2 ? 0 : 20)
                        .opacity(appearStep > 2 ? 1 : 0)
                        .padding(.bottom, 40)
                }
                .padding(.top)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        triggerHaptic(.light)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .navigationDestination(isPresented: $showsStatsDetail) {
                ReadingStatsView(settings: settings)
            }
            .onAppear {
                triggerEntranceAnimation()
            }
            .task(id: reloadKey) {
                await reload()
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
    
    // MARK: - 触发递进动画
    
    private func triggerEntranceAnimation() {
        // 「减弱动态效果」下不做位移与延迟：内容直接到位。
        guard !reduceMotion else {
            appearStep = 3
            return
        }

        let spring = Animation.spring(response: 0.5, dampingFraction: 0.8, blendDuration: 0)
        
        withAnimation(spring.delay(0.05)) { appearStep = 1 }
        withAnimation(spring.delay(0.15)) { appearStep = 2 }
        withAnimation(spring.delay(0.25)) { appearStep = 3 }
        
        // 界面加载完毕后给一个轻微的震动反馈，建立潜意识的物理连接
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            triggerHaptic(.medium)
        }
    }
    
    // MARK: - 视差头像包装
    
    private var parallaxAvatar: some View {
        GeometryReader { proxy in
            let minY = proxy.frame(in: .scrollView).minY
            // 向下拉动时放大，向上滑动时平滑跟随移出
            let scale = minY > 0 ? 1 + (minY / 100) : 1.0
            let offset = minY > 0 ? -minY : 0

            AvatarHeader(themeColor: themeColor)
                .scaleEffect(scale)
                .offset(y: offset)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(height: 120) // 固定占位高度，防止 GeometryReader 坍塌
    }
}

// MARK: - Stats UI

extension ProfileView {

    private var statsGrid: some View {

        let overview = snapshot?.overview
        let insights = snapshot?.insights

        return LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 16),
                GridItem(.flexible(), spacing: 16)
            ],
            spacing: 16
        ) {

            statCard(
                value: overview.map { "\($0.finishedBooks)" } ?? "—",
                label: "已读完",
                icon: "book.closed.fill",
                accessibility: overview.map { "已读完 \($0.finishedBooks) 本" }
            )

            statCard(
                value: insights.map { formatK($0.chaptersReadTotal) } ?? "—",
                label: "已读章节",
                icon: "text.book.closed.fill",
                accessibility: insights.map { "已读章节 \($0.chaptersReadTotal) 章" }
            )

            statCard(
                value: overview.map { StatsFormat.duration($0.totalSeconds) } ?? "—",
                label: "总时长",
                icon: "hourglass",
                accessibility: overview.map { "总阅读时长 \(StatsFormat.duration($0.totalSeconds))" }
            )

            statCard(
                value: overview.map { "\($0.currentStreak)天" } ?? "—",
                label: "连续阅读",
                icon: "flame.fill",
                // 「最长连续」此前算出来没有展示；它是连续天数这张卡最好的注脚。
                note: overview.map { "最长 \($0.longestStreak) 天" },
                accessibility: overview.map {
                    "连续阅读 \($0.currentStreak) 天，最长连续 \($0.longestStreak) 天"
                }
            )
        }
    }

    /// 一张指标卡。整张卡是一个按钮：点进「阅读数据」详情，
    /// 不再只是震一下——那会让人以为界面没反应。
    private func statCard(
        value: String,
        label: String,
        icon: String,
        note: String? = nil,
        accessibility: String? = nil
    ) -> some View {

        Button {
            triggerHaptic(.light)
            showsStatsDetail = true
        } label: {
            HStack(spacing: 14) {

                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(themeColor)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 4) {

                    Text(value)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .multilineTextAlignment(.leading)

                    Text(label)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)

                    if let note {
                        Text(note)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 4)
            )
        }
        .buttonStyle(TactileCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility ?? "\(label) \(value)")
        .accessibilityHint("打开阅读数据详情")
    }
}

// MARK: - Heatmap

extension ProfileView {

    private var heatmapSection: some View {

        VStack(alignment: .center, spacing: 18) {

            VStack(alignment: .center, spacing: 4) {

                Text("阅读活跃度")
                    .font(.headline)

                Text("最近 84 天")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HeatmapGridView(
                days: heatmapDays,
                themeColor: themeColor
            )

            heatmapLegend
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    /// 逐日数据来自引擎的 `heatmapDays`（按本地日边界切分），
    /// 不在视图里再扫一遍 session——两套按天切分迟早会差一小时。
    private var heatmapDays: [ReadingStatsDay] {
        snapshot?.overview.heatmapDays ?? []
    }

    private var heatmapLegend: some View {

        HStack(spacing: 6) {

            Text("少")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ForEach(0..<5) { level in

                RoundedRectangle(cornerRadius: 3)
                    .fill(themeColor.opacity(opacity(for: level)))
                    .frame(width: 12, height: 12)
            }

            Text("多")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func opacity(for level: Int) -> Double {

        switch level {
        case 0: return 0.12
        case 1: return 0.28
        case 2: return 0.45
        case 3: return 0.7
        default: return 1.0
        }
    }
}

// MARK: - Data Logic

extension ProfileView {

    /// 只用一个 key 驱动重算：条数 + 最后一条结束时间覆盖「新增」与「合并」，
    /// 其余计数覆盖书籍、章节与书签的变化。
    private var reloadKey: String {
        let lastEnd = readingSessions.last?.endedAt.timeIntervalSince1970 ?? 0
        return [
            "\(readingSessions.count)",
            "\(lastEnd)",
            "\(books.count)",
            "\(progressRecords.count)",
            "\(bookmarks.count)"
        ].joined(separator: "|")
    }

    private func reload() async {
        let input = ReadingStatsInput(
            range: .month,
            sessions: readingSessions,
            books: books,
            progressRecords: progressRecords,
            bookmarks: bookmarks
        )

        let result = await Task.detached(priority: .utility) {
            ReadingStatsEngine.build(input)
        }.value

        guard !Task.isCancelled else { return }
        snapshot = result
    }

    private func formatK(_ value: Int) -> String {

        if value >= 1000 {
            return String(
                format: "%.1fk",
                Double(value) / 1000.0
            )
        }

        return "\(value)"
    }
}

// MARK: - Heatmap Grid

private struct HeatmapGridView: View {

    let days: [ReadingStatsDay]
    let themeColor: Color

    private let rows = 7

    private var columns: [[ReadingStatsDay]] {

        stride(from: 0, to: days.count, by: rows).map {
            start in

            Array(
                days[start..<min(start + rows, days.count)]
            )
        }
    }

    var body: some View {

        let maxMinutes = max(
            days.map(minutes).max() ?? 0,
            1
        )

        HStack(alignment: .center, spacing: 10) {
            weekdayLabels
            
            HStack(alignment: .center, spacing: 5) {

                ForEach(columns.indices, id: \.self) {
                    columnIndex in

                    VStack(spacing: 5) {

                        let column = columns[columnIndex]

                        ForEach(column) {
                            item in

                            cell(
                                item: item,
                                maxMinutes: maxMinutes
                            )
                        }
                    }
                }
            }
            
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("阅读活跃度")
        .accessibilityValue(summary)
    }

    /// VoiceOver 不需要逐格朗读 84 个方块；一句汇总比 84 个「0 分钟」有用得多。
    private var summary: String {
        guard !days.isEmpty else { return "还没有数据" }
        let active = days.filter { $0.seconds > 0 }.count
        let total = days.reduce(0) { $0 + $1.seconds }
        return "最近 \(days.count) 天中有 \(active) 天阅读，合计 \(StatsFormat.duration(total))"
    }

    private func minutes(_ day: ReadingStatsDay) -> Int {
        day.seconds / 60
    }

    private var weekdayLabels: some View {

        VStack(spacing: 5) {

            ForEach(
                ["日", "一", "二", "三", "四", "五", "六"],
                id: \.self
            ) {
                day in

                Text(day)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(height: 16)
            }
        }
    }

    private func cell(
        item: ReadingStatsDay,
        maxMinutes: Int
    ) -> some View {

        let opacity = intensity(
            minutes: minutes(item),
            maxMinutes: maxMinutes
        )

        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(themeColor.opacity(opacity))
            .frame(width: 18, height: 18)
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(
                        Color.primary.opacity(0.04)
                    )
            }
    }

    private func intensity(
        minutes: Int,
        maxMinutes: Int
    ) -> Double {

        guard minutes > 0 else {
            return 0.12
        }

        let normalized = Double(minutes) / Double(maxMinutes)

        switch normalized {
        case 0..<0.2: return 0.25
        case 0.2..<0.4: return 0.4
        case 0.4..<0.6: return 0.6
        case 0.6..<0.8: return 0.8
        default: return 1.0
        }
    }
}

// MARK: - Avatar Header

private struct AvatarHeader: View {

    let themeColor: Color

    @ObservedObject
    private var avatarStore = AvatarImageStore.shared

    @State private var isSavingAvatar = false
    @State private var showPhotoPicker = false

    var body: some View {

        Button {
            triggerHaptic(.medium)
            showPhotoPicker = true
        } label: {

            avatarCircle
                .overlay(alignment: .bottomTrailing) {
                    
                    ZStack {
                        Circle()
                            .fill(.thickMaterial)
                            .frame(width: 32, height: 32)
                            .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
                        
                        if isSavingAvatar {
                            ProgressView()
                                .tint(themeColor)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(themeColor)
                        }
                    }
                    .offset(x: 2, y: 2)
                }
        }
        .buttonStyle(TactileCardStyle())
        .fullScreenCover(isPresented: $showPhotoPicker) {

            PhotoPickerView { image in

                guard let image else {
                    return
                }

                handlePickedAvatar(image)
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var avatarCircle: some View {

        ZStack {

            LinearGradient(
                colors: [
                    themeColor.opacity(0.5),
                    themeColor
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let image = avatarStore.avatarImage {

                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity.combined(with: .scale))

            } else {

                Text(AvatarImageStore.placeholderInitial)
                    .font(
                        .system(
                            size: 42,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
            }
        }
        .frame(width: 100, height: 100)
        .clipShape(Circle())
        .shadow(
            color: themeColor.opacity(0.25),
            radius: 20,
            x: 0,
            y: 10
        )
        .overlay(
            Circle()
                .stroke(Color.white.opacity(0.2), lineWidth: 0.5)
        )
        .animation(
            .spring(response: 0.4, dampingFraction: 0.7),
            value: avatarStore.avatarImage
        )
    }

    private func handlePickedAvatar(
        _ image: UIImage
    ) {

        isSavingAvatar = true

        Task {

            guard let data = image.jpegData(
                compressionQuality: 0.9
            ) else {

                await MainActor.run {
                    isSavingAvatar = false
                }

                return
            }

            await avatarStore.commit(data: data)

            await MainActor.run {

                withAnimation(.easeInOut) {
                    isSavingAvatar = false
                }
            }
        }
    }
}

// MARK: - Utilities & Models

/// 触觉反馈卡片样式，模拟真实物理按压
struct TactileCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// `triggerHaptic` 已移入 `Utils/Haptics.swift`：它现在承载「触觉反馈」开关的
// 判断，不再是本文件私有的小工具，放在视图文件里会让人误以为只有这里用。
