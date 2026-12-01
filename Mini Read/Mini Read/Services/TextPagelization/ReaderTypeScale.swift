//
//  ReaderTypeScale.swift
//  TheNewVellium
//
//  「读者字号」的唯一解析口径：用户基准字号 × 系统字号档位的缩放因子。
//  （2026-11-30 随 P0-2 VoiceOver / Dynamic Type 新增。）
//
//  为什么是乘法、不是加法：
//  - `AppSettings.fontSize` 是读者对**正文**的偏好（10...50pt），单位就是字号；
//  - `UIContentSizeCategory` 是系统级可访问性偏好，表达的是"相对默认档要放大多少"，
//    本身没有字号单位。
//  把档位折算成 pt 再与基准相加，等于让两次偏好各算一遍绝对值：基准 50pt 在
//  AX5 会得到 50 + 43 = 93pt，读者只调了系统字号却拿到完全不可读的版面，而且
//  两个偏好会互相污染（下次调基准字号时又会叠一次）。乘法只表达一件事：
//  「读者说基准多大」×「系统说要放大多少倍」。
//
//  极端档位要有上界：系统正文在 AX5 的放大倍率约 3.1×，direct 乘到 28pt 基准上
//  是 87pt——一页只剩三四个字，翻页成本高于收益。这里把最终字号夹在
//  10...72pt：读者仍可继续调大系统字号，只是阅读器不再线性跟满。
//
//  纯值表 + 纯函数：不读 UIApplication、不碰视图，可被探针逐档验证。
//

internal import UIKit

nonisolated enum ReaderTypeScale {

    /// 正文可用字号下界。与设置页滑块的下界一致，避免缩放把正文压到不可读。
    static let minimumFontSize: CGFloat = 10

    /// 正文可用字号上界。
    ///
    /// 72pt 在 iPhone 竖屏版心下约每行 4~5 个汉字，仍能翻页；再大就只剩
    /// 标点级别的信息量，且极易触发 TextKit 的行高/缩进边界问题。
    static let maximumFontSize: CGFloat = 72

    /// 页眉/页脚（页码、章节标题）的字号上界。
    ///
    /// 这两个元素是页面的"家具"，跟着正文一起长是应该的，但不能长到与
    /// 正文抢版面：26pt 在极端档位下仍只占一行高度。
    static let maximumChromeFontSize: CGFloat = 26

    /// 系统字号档位 → 缩放因子。`.large`（系统默认档）为 1.0。
    ///
    /// 小档位收得比系统更缓（0.82 而不是 14/17≈0.82 —— 实际一致），大档位
    /// 明显收敛：AX5 取 2.1 而不是 53/17≈3.1，配合字号上界保证正文可翻页。
    static func factor(for category: UIContentSizeCategory) -> CGFloat {
        switch category {
        case .extraSmall:                     return 0.82
        case .small:                          return 0.88
        case .medium:                         return 0.94
        case .large:                          return 1.00
        case .extraLarge:                     return 1.10
        case .extraExtraLarge:                return 1.20
        case .extraExtraExtraLarge:           return 1.30
        case .accessibilityMedium:            return 1.50
        case .accessibilityLarge:             return 1.65
        case .accessibilityExtraLarge:        return 1.80
        case .accessibilityExtraExtraLarge:   return 1.95
        case .accessibilityExtraExtraExtraLarge: return 2.10
        default:                              return 1.00
        }
    }

    /// 缩放后的正文字号。
    ///
    /// 先乘后夹：下界保证小档位 + 小基准仍然可读，上界保证极端档位仍能排版。
    static func effectiveFontSize(base: Double, scale: CGFloat) -> CGFloat {
        let safeBase = CGFloat(max(0, base))
        let safeScale = min(max(scale, 0.1), 4)
        return min(max(safeBase * safeScale, minimumFontSize), maximumFontSize)
    }

    /// 页眉/页脚字号：与正文同比例放大，但收在 `maximumChromeFontSize`。
    static func chromeFontSize(base: CGFloat, scale: CGFloat) -> CGFloat {
        let safeScale = min(max(scale, 0.1), 4)
        return min(max(base * safeScale, base), maximumChromeFontSize)
    }
}
