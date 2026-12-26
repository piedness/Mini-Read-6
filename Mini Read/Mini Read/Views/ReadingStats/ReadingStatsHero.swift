//
//  ReadingStatsHero.swift
//  TheNewVellium
//
//  统计页首屏：今天读了多少、连着读了几天、最近两周稳不稳。
//
//  刻意不放累计小时数当主角：那是个只会变大、不会给下一步动作的数字。
//  累计退到副标题，够用就好。
//

import SwiftUI

// MARK: - 今日

struct ReadingStatsHero: View {

    /// `nil` = 数据还没算好。此时数字显示「—」，布局不跳。
    let overview: ReadingStatsOverview?
    let accent: Color
    /// 近 14 天柱高。iPad 宽版把卡片拉宽后，44pt 会变成一条扁带，
    /// 这里让调用方按可用宽度给一个更合适的高度。
    var sparklineHeight: CGFloat = 44
    /// 主数字的额外倍率。iPad 宽版卡片更宽，52pt 会显得不够压场。
    var numberScale: CGFloat = 1

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 首屏数字跟着 Dynamic Type 一起长，而不是钉死在 52pt。
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 52

    private var accentText: Color { StatsPalette.readable(accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            number
            caption
            sparkline
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(background)
        .accessibilityElement(children: .contain)
    }

    // MARK: 顶部

    @ViewBuilder
    private var header: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                todayLabel
                streakBadge
            }
        } else {
            HStack(alignment: .center, spacing: 8) {
                todayLabel
                Spacer(minLength: 8)
                streakBadge
            }
        }
    }

    private var todayLabel: some View {
        Text("今日阅读")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(StatsPalette.secondaryText)
            .accessibilityHidden(true)
    }

    // MARK: 主数字

    private var number: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(todayValue)
                .font(.system(size: numberSize * numberScale, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text(todayUnit)
                .font(.title3.weight(.medium))
                .foregroundStyle(StatsPalette.secondaryText)
                .lineLimit(1)
        }
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.35),
            value: overview?.todaySeconds
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今日阅读")
        .accessibilityValue(overview == nil ? "正在统计" : "\(todayValue) \(todayUnit)")
        // 视觉上连续天数在右上角，但它不该抢在今日时长之前被读出来。
        .accessibilitySortPriority(3)
    }

    private var todayValue: String {
        guard let seconds = overview?.todaySeconds else { return "—" }
        let minutes = Int((Double(seconds) / 60).rounded())
        guard minutes >= 600 else { return "\(minutes)" }
        return String(format: "%.1f", Double(minutes) / 60)
    }

    private var todayUnit: String {
        guard let seconds = overview?.todaySeconds else { return "分钟" }
        return Int((Double(seconds) / 60).rounded()) >= 600 ? "小时" : "分钟"
    }

    private var caption: some View {
        Text(captionText)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(StatsPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilitySortPriority(1)
    }

    private var captionText: String {
        guard let overview else { return " " }
        guard overview.totalSeconds > 0 else {
            return "读上几分钟，今天就会出现在这里"
        }
        var parts = [
            "本周 \(StatsFormat.duration(overview.weekSeconds))",
            "累计 \(StatsFormat.duration(overview.totalSeconds))"
        ]
        // 「已读完 N 本」原本只在个人页的四张卡里；那一页与本详情页重复被删，
        // 这个别处没有的指标并到累计旁边——同为全量口径，不与本期数字混排。
        if overview.finishedBooks > 0 {
            parts.append("读完 \(overview.finishedBooks) 本")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: 连续天数

    @ViewBuilder
    private var streakBadge: some View {
        if let streak = overview?.currentStreak, streak > 0 {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)

                Text("\(streak) 天")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(accentText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(accent.opacity(colorScheme == .dark ? 0.22 : 0.12))
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("连续阅读 \(streak) 天")
            .accessibilitySortPriority(2)
        }
    }

    // MARK: 近 14 天

    private var sparkline: some View {
        let days = overview?.recentDays ?? []
        // 用 15 分钟作为刻度下限：只有几十秒记录时，按峰值归一化会把
        // 那一条画成满格，看起来像「读了一整天」。
        let scale = max(days.map(\.seconds).max() ?? 0, 15 * 60)

        return VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days) { day in
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(fillColor(for: day))
                        .frame(maxWidth: .infinity)
                        .frame(height: barHeight(for: day, scale: scale))
                }
            }
            .frame(height: sparklineHeight, alignment: .bottom)

            captionRow(days)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("近 14 天阅读趋势")
        .accessibilityValue(summary(days))
    }

    /// 大字号下「近 14 天」和「日均 39 分」并排会互相挤到换行，
    /// 改成上下两行——这两句都不是可以截断的装饰。
    @ViewBuilder
    private func captionRow(_ days: [ReadingStatsDay]) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                Text("近 14 天")
                    .font(.caption)
                    .foregroundStyle(StatsPalette.tertiaryText)

                if !days.isEmpty {
                    Text("日均 \(StatsFormat.duration(average(days)))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(StatsPalette.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("近 14 天")
                    .font(.caption)
                    .foregroundStyle(StatsPalette.tertiaryText)

                Spacer(minLength: 8)

                if !days.isEmpty {
                    Text("日均 \(StatsFormat.duration(average(days)))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(StatsPalette.secondaryText)
                }
            }
        }
    }

    private func fillColor(for day: ReadingStatsDay) -> Color {
        guard day.seconds > 0 else { return Color.primary.opacity(0.07) }
        return day.isToday ? accent : accent.opacity(0.45)
    }

    private func barHeight(for day: ReadingStatsDay, scale: Int) -> CGFloat {
        guard day.seconds > 0 else { return 4 }
        let ratio = CGFloat(day.seconds) / CGFloat(max(scale, 1))
        return max(5, sparklineHeight * ratio)
    }

    private func average(_ days: [ReadingStatsDay]) -> Int {
        guard !days.isEmpty else { return 0 }
        return days.reduce(0) { $0 + $1.seconds } / days.count
    }

    private func summary(_ days: [ReadingStatsDay]) -> String {
        guard let peak = days.max(by: { $0.seconds < $1.seconds }), peak.seconds > 0 else {
            return "最近 14 天还没有阅读记录"
        }
        return "日均 \(StatsFormat.duration(average(days)))，最多的一天是 \(StatsFormat.day(peak.date))，\(StatsFormat.duration(peak.seconds))"
    }

    // MARK: 背景

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        // 暗色下需要更高的染色浓度，否则渐变会消失在 #1C1C1E 里。
        let topOpacity = colorScheme == .dark ? 0.22 : 0.14

        return shape
            .fill(StatsPalette.cardFill)
            .overlay {
                shape.fill(
                    LinearGradient(
                        colors: [accent.opacity(topOpacity), accent.opacity(0.01)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(StatsPalette.hairline, lineWidth: 0.5)
            }
    }
}
