//
//  ReadingStatsActivityCard.swift
//  Mini Read
//
//  84 天日历热力图。
//
//  ## 为什么在这里
//  它原本长在 `ProfileView`（设置页账户行弹出的那张 sheet）。那一页的四张
//  指标卡与本详情页重复，且四张卡全部 push 到同一页——本质是四个按钮而不是
//  四份信息。ProfileView 删除后，只有这张日历热力图是别处没有的，于是并进
//  统计页，而不是跟着一起消失。数据仍是引擎现成的 `overview.heatmapDays`，
//  不额外算一遍。
//
//  ## 窗口是固定的，所以放在「详细统计」之上
//  「最近 84 天」不随范围选择变化。那条分隔标题承诺「以下数据按所选范围统计」，
//  把固定窗口的卡放在它下面等于说谎——因此它与 Hero 同属首屏。
//
//  ## 周对齐（修掉旧实现的一个错）
//  引擎给的是「今天往前 83 天」，起点并不落在周日。旧实现直接按 7 天切列、
//  硬写「日一二三四五六」，只有当天恰好是周六时标签才对得上。这里按首日的
//  真实 weekday 在开头补空位，每一列才是真的自然周。
//

import SwiftUI

struct ReadingStatsActivityCard: View {

    let overview: ReadingStatsOverview
    let accent: Color

    @Environment(\.dynamicTypeSize) private var typeSize

    private var days: [ReadingStatsDay] { overview.heatmapDays }

    /// 30 分钟作为满格参照：只有几十秒的记录不该把整张图点亮。
    /// 与「阅读时段」卡同一套口径。
    private var peak: Int {
        max(days.map(\.seconds).max() ?? 0, 30 * 60)
    }

    private var activeDays: Int {
        days.filter { $0.seconds > 0 }.count
    }

    private var totalSeconds: Int {
        days.reduce(0) { $0 + $1.seconds }
    }

    var body: some View {
        StatsCard(title: "阅读活跃度", subtitle: "最近 84 天") {
            if typeSize.isAccessibilitySize {
                // 大字号下 13 列格子会被压成一条线，格子失去意义——
                // 降级成两个数字，而不是把格子挤小。与「阅读时段」卡同一策略。
                metrics
            } else {
                grid
                legend
                footer
            }
        }
    }

    // MARK: - 网格

    private var grid: some View {
        HStack(alignment: .top, spacing: 6) {
            weekdayLabels

            HStack(alignment: .top, spacing: 3) {
                ForEach(columns) { column in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { row in
                            cell(column.days[row])
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("阅读活跃度")
        .accessibilityValue(summary)
    }

    private var weekdayLabels: some View {
        VStack(spacing: 3) {
            ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { day in
                Text(day)
                    .font(.caption2)
                    .foregroundStyle(StatsPalette.tertiaryText)
                    .frame(width: 16, height: 16)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cell(_ day: ReadingStatsDay?) -> some View {
        if let day {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(cellColor(day.seconds))
                .frame(height: 16)
                .overlay {
                    // 今天描一圈：84 个格子里得能一眼找到「现在」。
                    if day.isToday {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.45), lineWidth: 1)
                    }
                }
        } else {
            // 窗口外的补位：占住高度，列才是完整的自然周。
            Color.clear
                .frame(height: 16)
        }
    }

    private func cellColor(_ seconds: Int) -> Color {
        guard seconds > 0 else { return Color.primary.opacity(0.05) }
        let ratio = Double(seconds) / Double(peak)
        // 开方压缩：低值的日子也要看得见，否则整张图只剩几个孤零零的深色格子。
        return accent.opacity(0.20 + 0.72 * pow(ratio, 0.55))
    }

    // MARK: - 列（按真实周对齐）

    private struct Column: Identifiable {
        let id: Int
        /// 固定 7 格，`nil` = 窗口外。
        let days: [ReadingStatsDay?]
    }

    private var columns: [Column] {
        guard let first = days.first else { return [] }

        // Calendar.weekday：1 = 周日。补在最前面，让第一列从周日开始。
        let lead = Calendar.current.component(.weekday, from: first.date) - 1
        var slots: [ReadingStatsDay?] = Array(repeating: nil, count: lead)
        slots.append(contentsOf: days.map { Optional($0) })
        while slots.count % 7 != 0 { slots.append(nil) }

        return stride(from: 0, to: slots.count, by: 7).enumerated().map { index, start in
            Column(id: index, days: Array(slots[start..<start + 7]))
        }
    }

    // MARK: - 图例与页脚

    private var legend: some View {
        HStack(spacing: 4) {
            Text("少")
                .font(.caption2)
                .foregroundStyle(StatsPalette.tertiaryText)

            ForEach(0..<5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accent.opacity(legendOpacity(level)))
                    .frame(width: 10, height: 10)
            }

            Text("多")
                .font(.caption2)
                .foregroundStyle(StatsPalette.tertiaryText)

            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }

    private func legendOpacity(_ level: Int) -> Double {
        [0.10, 0.26, 0.44, 0.62, 0.86][min(max(level, 0), 4)]
    }

    private var footer: some View {
        Text(summary)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(StatsPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// VoiceOver 不需要逐格朗读 84 个方块；一句汇总比 84 个「0 分钟」有用得多。
    private var summary: String {
        guard !days.isEmpty else { return "还没有阅读记录" }
        return "有阅读 \(activeDays) 天 · 合计 \(StatsFormat.duration(totalSeconds))"
    }

    private var metrics: some View {
        HStack(spacing: 16) {
            StatsMetric(label: "有阅读的天数", value: "\(activeDays) / \(days.count)")
            StatsMetric(label: "合计时长", value: StatsFormat.duration(totalSeconds))
        }
    }
}