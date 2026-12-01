//
//  ReadingStats.swift
//  TheNewVellium
//
//  Created by Max Piednes on 2026/4/25.
//

// ============================================================
// MARK: - 首页阅读数据卡
// ============================================================

import SwiftUI
import SwiftData

// ============================================================
// MARK: - Font Helpers
// ============================================================
extension Font {
    /// 首页与统计页共用的衬线数字。Georgia 在两套系统外观下都有稳定的字形宽度。
    static func appSerif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Georgia", size: size).weight(weight)
    }
}

// ============================================================
// MARK: - 首页统计行（取数）
// ============================================================

/// 首页顶部的两张卡：今天读了多少、本周读了多少。
///
/// ## 为什么不再自己算
/// 旧实现自带一套 `reduce`：今日 = 日历日窗口、本周 = 自然周、而副标题却是
/// 「30d avg」——三个数字来自三个窗口，互相之间没有关系。更糟的是连续天数
/// 算出来却没有任何地方展示（编译器也在警告 `streak` 未使用）。
///
/// 现在所有数字都来自 `ReadingStatsEngine` 的同一份快照：
/// 与「阅读数据」详情页、个人页读的是同一个 `ReadingStatsOverview`，
/// 因此「今日 / 本周 / 连续天数」在三处必然一致。
struct ReadingStatsRow: View {

    @Query(sort: \ReadingSession.endedAt)
    private var sessions: [ReadingSession]
    @Query private var books: [bookItem]
    @Query private var progressRecords: [ReadingProgressRecord]
    @Query private var bookmarks: [Bookmark]

    /// 引擎聚合结果。`nil` = 还没算完，此时数字显示「—」，布局不跳。
    @State private var overview: ReadingStatsOverview?

    var body: some View {
        ReadingStatsCardsView(overview: overview)
            .task(id: reloadKey) {
                await reload()
            }
    }

    /// 条数 + 最后一条结束时间覆盖「新增」与「合并」，其余计数覆盖书与书签变化。
    private var reloadKey: String {
        let lastEnd = sessions.last?.endedAt.timeIntervalSince1970 ?? 0
        return [
            "\(sessions.count)",
            "\(lastEnd)",
            "\(books.count)",
            "\(progressRecords.count)",
            "\(bookmarks.count)"
        ].joined(separator: "|")
    }

    private func reload() async {
        let input = ReadingStatsInput(
            range: .week,
            sessions: sessions,
            books: books,
            progressRecords: progressRecords,
            bookmarks: bookmarks
        )

        let snapshot = await Task.detached(priority: .utility) {
            ReadingStatsEngine.build(input)
        }.value

        guard !Task.isCancelled else { return }
        overview = snapshot.overview
    }
}

// ============================================================
// MARK: - 卡面（展示）
// ============================================================

/// 两张卡的纯展示层：给一份 `overview` 就渲染。
///
/// 与取数分开是为了能离屏渲染做视觉回归（`record-evidence/p12`）：
/// 快照不需要 modelContainer，也不会因为 `.task` 没跑而只剩「—」。
struct ReadingStatsCardsView: View {

    let overview: ReadingStatsOverview?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// 辅助功能字号下两张卡并排会被压成两条竖线，改为上下堆叠。
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    todayCard
                        .frame(maxWidth: .infinity)
                    weekCard
                        .frame(maxWidth: .infinity)
                }
            } else {
                HStack(spacing: 10) {
                    todayCard
                    weekCard

                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: 今日

    private var todayCard: some View {
        let display = Self.display(overview?.todaySeconds)
        let streak = overview?.currentStreak ?? 0
        let note = streak > 0 ? "连续 \(streak) 天" : "今天还没读"

        return statCard(
            label: "TODAY",
            value: display.value,
            unit: display.unit,
            note: note
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今日阅读")
        .accessibilityValue(
            overview == nil
                ? "正在统计"
                : "\(display.value) \(display.unit)，\(note)"
        )
    }

    // MARK: 本周

    private var weekCard: some View {
        let display = Self.display(overview?.weekSeconds)
        let average = StatsFormat.duration(overview?.weekAverageSeconds ?? 0)
        let note = (overview?.weekSeconds ?? 0) > 0 ? "日均 \(average)" : "本周还没读"

        return statCard(
            label: "WEEK",
            value: display.value,
            unit: display.unit,
            note: note
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("本周阅读")
        .accessibilityValue(
            overview == nil
                ? "正在统计"
                : "\(display.value) \(display.unit)，\(note)"
        )
    }

    // MARK: 卡面

    /// 表面用系统材质的玻璃：亮/暗外观下由材质自己选边，
    /// 文字用语义色（`.primary` / `secondaryText`），不再有「深色卡配黑字」的硬编码。
    private func statCard(
        label: String,
        value: String,
        unit: String,
        note: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(StatsPalette.secondaryText)
                .padding(.bottom, 6)

            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.appSerif(26, weight: .bold))
                    .kerning(-0.8)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.primary)

                Text(unit)
                    .font(.system(size: 12))
                    .foregroundStyle(StatsPalette.secondaryText)
                    .lineLimit(1)
            }
            .padding(.bottom, 5)

            Text(note)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(accentText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(16)
        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 200, alignment: .leading)
        .glassSurface(.regular, interactive: true,  in: .rect(cornerRadius: 20))
    }

    /// 副标题的强调色。暖琥珀在浅色玻璃上只有约 3:1，
    /// 直接当 12pt 文字太虚——`readable` 会把它按 WCAG 推到 5:1。
    private var accentText: Color {
        StatsPalette.readable(StatsPalette.amber)
    }

    // MARK: 数字口径

    /// 分钟为默认单位；超过 10 小时改用小时，避免首页出现「1240 分钟」。
    /// 与统计页 Hero 的换算规则一致（`ReadingStatsHero.todayValue`）。
    private static func display(_ seconds: Int?) -> (value: String, unit: String) {
        guard let seconds else { return ("—", "分钟") }
        let minutes = Int((Double(max(0, seconds)) / 60).rounded())
        guard minutes >= 600 else { return ("\(minutes)", "分钟") }
        return (String(format: "%.1f", Double(minutes) / 60), "小时")
    }
}
