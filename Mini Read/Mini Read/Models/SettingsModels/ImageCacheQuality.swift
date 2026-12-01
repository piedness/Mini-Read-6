//
//  ImageCacheQuality.swift
//  Mini Read
//
//  封面缓存画质档位：持久化字符串 → 降采样倍率与内存预算。
//
//  背景：`AppSettings.imageCacheQuality` 原先只在「存储管理」页有一个
//  Picker，选完没有任何下游读取——封面始终按显示尺寸解码一次。
//  P1-1 把它接到 `CoverThumbnail`：
//    - `pixelScale` 乘在显示尺寸预算上，决定解码分辨率（清晰度 / 内存）；
//    - `costLimitBytes` 直接设给 NSCache 的 totalCostLimit（缓存上限）。
//  换档会清空封面缓存，并以新的倍率进入缓存 key，不会出现「刚换了档、
//  屏幕上还是旧倍率的图」。
//
//  `standard` 的倍率刻意取 1.0：这是本字段接通前全 App 的实际行为，
//  默认值不改变任何人的书架观感。
//

import CoreGraphics

nonisolated enum ImageCacheQuality: String, CaseIterable, Identifiable, Sendable {

    case low
    case standard
    case high
    case original

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low:      return "低（省内存）"
        case .standard: return "标准"
        case .high:     return "高"
        case .original: return "高清（最清晰）"
        }
    }

    /// 解码分辨率相对「显示尺寸 × 屏幕倍率」的倍数。
    ///
    /// 大于 1 是为了给书架卡片裁切 / 旋转 / 分屏放大留余量；小于 1 会在
    /// 大屏上肉眼可见地发糊，所以下限只到 0.75。
    var pixelScale: CGFloat {
        switch self {
        case .low:      return 0.75
        case .standard: return 1.0
        case .high:     return 1.25
        case .original: return 1.5
        }
    }

    /// `NSCache.totalCostLimit`（解码后的字节数预算）。
    var costLimitBytes: Int {
        switch self {
        case .low:      return  64 * 1024 * 1024
        case .standard: return  96 * 1024 * 1024
        case .high:     return 144 * 1024 * 1024
        case .original: return 192 * 1024 * 1024
        }
    }

    /// 无法识别的值（旧配置、手改文件）回退到标准档：与字段接通前一致。
    static func resolve(_ raw: String) -> ImageCacheQuality {
        ImageCacheQuality(rawValue: raw) ?? .standard
    }
}
