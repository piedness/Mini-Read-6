//
//  BackgroundContrast.swift
//  Mini Read
//
//  背景可读性：把任意背景亮度推到「正文可读」的一侧。
//
//  ## 为什么需要
//  P1-2 之前 App 全局强制深色，背景只服务白字：默认的夜景图、#242424 纯色
//  都不会出问题。外观放开成三态后，同一张夜景图会被浅色系统配上**黑字**，
//  正文直接消失。这不是某一页的样式瑕疵，而是「背景与墨色没有约定」。
//
//  这里的约定：浅色外观下背景线性亮度 ≥ `lightTarget`，深色下 ≤ `darkTarget`；
//  不够就压一层纯白 / 纯黑蒙层，透明度按亮度差算。图片本身仍然可见
//  （深色图在浅色下会被抬成浅灰，仍能看出轮廓），但正文始终可读。
//
//  纯函数、`nonisolated`：亮度计算可以在后台线程量图片，也方便 harness 断言。
//

import CoreGraphics
import Foundation
internal import UIKit

nonisolated enum BackgroundContrast {

    /// 浅色外观下的目标亮度（线性）。0.62 ≈ sRGB 0.82，黑字与次级灰字都有余量。
    static let lightTarget: CGFloat = 0.62

    /// 深色外观下的目标亮度（线性）。0.16 时白字对比度约 5:1。
    static let darkTarget: CGFloat = 0.16

    struct Scrim: Equatable {
        /// true = 白色蒙层（浅色外观用），false = 黑色蒙层（深色外观用）。
        let isWhite: Bool
        let opacity: Double
    }

    /// 需要多厚的一层蒙层才能让背景落到可读区间；`nil` = 已经够，不用蒙。
    static func scrim(forLuminance luminance: CGFloat, isDark: Bool) -> Scrim? {
        let clamped = min(max(luminance, 0), 1)

        if isDark {
            guard clamped > darkTarget else { return nil }
            // 解 L' = L·(1-α) ≤ target
            let opacity = Double((clamped - darkTarget) / max(clamped, 0.0001))
            return Scrim(isWhite: false, opacity: min(max(opacity, 0), 1))
        } else {
            guard clamped < lightTarget else { return nil }
            // 解 L' = L + α·(1-L) ≥ target
            let opacity = Double((lightTarget - clamped) / max(1 - clamped, 0.0001))
            return Scrim(isWhite: true, opacity: min(max(opacity, 0), 1))
        }
    }

    /// 十六进制颜色的相对亮度（WCAG 公式，sRGB 线性化）。
    /// 解析规则复用 `UIColor(hex:)`，不另写一套十六进制语法。
    static func relativeLuminance(hex: String) -> CGFloat {
        guard let color = UIColor(hex: hex) else { return 0.5 }
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return 0.5 }
        return luminance(red: red, green: green, blue: blue)
    }

    static func luminance(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGFloat {
        linear(red) * 0.2126 + linear(green) * 0.7152 + linear(blue) * 0.0722
    }

    static func linear(_ channel: CGFloat) -> CGFloat {
        channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    /// 图片平均亮度：把整张图缩到 1×1 取样。
    ///
    /// 不用 CoreImage / CIAreaAverage：这里只需要一个数量级正确的判断
    /// （决定蒙层深浅），1×1 双线性取样在后台线程跑，几毫秒就够。
    static func averageLuminance(of image: UIImage) -> CGFloat? {
        guard let cgImage = image.cgImage else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        return luminance(
            red: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255
        )
    }
}
