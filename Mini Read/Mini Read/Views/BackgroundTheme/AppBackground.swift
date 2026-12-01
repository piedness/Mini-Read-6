//
//  AppBackgroundView.swift
//  TheNewVellium
//
//  Created by Max Piednes on 2026/5/3.
//

import SwiftUI
internal import UIKit

struct AppBackgroundView: View {

    @Bindable var settings: AppSettings
    
    let BGradius: CGFloat

    /// 图片缓存：避免每次 body 重算时重新读盘
    @State private var cachedImage: UIImage? = nil
    /// 上一次加载的文件名，用于判断是否需要重新读盘
    @State private var loadedFilename: String = ""
    /// 当前背景图的平均亮度（线性 0…1）。用来决定是否需要压一层对比度蒙层。
    @State private var imageLuminance: CGFloat? = nil
    /// 内置兜底图（Assets 里的 AppBG.jpg）的亮度，只量一次。
    @State private var fallbackLuminance: CGFloat? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            switch settings.appBackgroundMode {
            case "gradient":
                gradientBackground
            case "image":
                imageBackground
            default: // "color"
                colorBackground
            }
        }
        // 外观从「强制深色」放开后，背景不能再假设正文是白字：
        // 亮色系统下用户可能选了一张夜景图或深色底，黑字会直接消失。
        // 蒙层按背景亮度把明暗推到正文可读的一侧，图片本身仍然可见。
        .overlay { contrastScrim }
        .clipShape(RoundedRectangle(cornerRadius: BGradius, style: .continuous))
        // 模式或来源变化时平滑过渡
        .animation(.easeInOut(duration: 0.35), value: settings.appBackgroundMode)
        .animation(.easeInOut(duration: 0.35), value: settings.appBackgroundImageSource)
        .ignoresSafeArea()
        // 当图片来源变化时重新加载
        .onAppear {
            loadImageIfNeeded(filename: settings.appBackgroundImageSource)
            measureFallbackIfNeeded()
        }
        .onChange(of: settings.appBackgroundImageSource) { _, newFilename in
            loadImageIfNeeded(filename: newFilename)
        }
    }

    // MARK: - 纯色背景

    private var colorBackground: some View {
        let currentColor = Color(hex: settings.appBackgroundColorHex) ?? Color(.white)
        
        return RoundedRectangle(cornerRadius: BGradius)
            .fill(currentColor)
            .ignoresSafeArea()
    }

    // MARK: - 渐变背景

    private var gradientBackground: some View {
        RoundedRectangle(cornerRadius: BGradius)
            .fill(
                LinearGradient(
                    colors: [
                        Color(hex: settings.appBackgroundGradientStartHex) ?? Color(.systemBackground),
                        Color(hex: settings.appBackgroundGradientEndHex) ?? Color(.secondarySystemBackground)
                    ],
                    startPoint: .topLeading,
                    endPoint:   .bottomTrailing
                )
            )
    }

    // MARK: - 图片背景

    @ViewBuilder
    private var imageBackground: some View {
        if let uiImage = cachedImage {
            GeometryReader { geo in
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: BGradius, style: .continuous))
                    .clipped()
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        } else {
            GeometryReader { geo in
                Image("AppBG.jpg")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: BGradius, style: .continuous))
                    .clipped()
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
    }

    // MARK: - 对比度蒙层

    /// 背景之上、内容之下的一层纯色蒙层。
    ///
    /// 判据是**背景亮度**而不是外观档位：用户自定义的深色底、夜景照片在
    /// 浅色系统下同样需要抬亮，浅色渐变在深色系统下同样需要压暗。
    /// 图片亮度在加载时量一次（1×1 取样），颜色 / 渐变直接按十六进制算。
    @ViewBuilder
    private var contrastScrim: some View {
        if let scrim = scrimStyle {
            scrim.color
                .opacity(scrim.opacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var scrimStyle: (color: Color, opacity: Double)? {
        let luminance: CGFloat

        switch settings.appBackgroundMode {
        case "image":
            // 还没量出亮度时按「中性偏暗」估：宁可多压一点，也不要先闪一帧黑底黑字。
            luminance = imageLuminance ?? fallbackLuminance ?? 0.25

        case "gradient":
            let start = BackgroundContrast.relativeLuminance(hex: settings.appBackgroundGradientStartHex)
            let end = BackgroundContrast.relativeLuminance(hex: settings.appBackgroundGradientEndHex)
            // 浅色下取较暗的一端、深色下取较亮的一端：单层蒙层也要保证最坏位置可读。
            luminance = colorScheme == .light ? min(start, end) : max(start, end)

        default:
            luminance = BackgroundContrast.relativeLuminance(hex: settings.appBackgroundColorHex)
        }

        guard let scrim = BackgroundContrast.scrim(
            forLuminance: luminance,
            isDark: colorScheme == .dark
        ) else { return nil }

        return (scrim.isWhite ? .white : .black, scrim.opacity)
    }

    private func measureFallbackIfNeeded() {
        guard fallbackLuminance == nil, let image = UIImage(named: "AppBG.jpg") else { return }

        Task.detached(priority: .utility) {
            let value = BackgroundContrast.averageLuminance(of: image)
            await MainActor.run { fallbackLuminance = value }
        }
    }

    // MARK: - 图片读盘（后台线程）

    private func loadImageIfNeeded(filename: String) {
        // 文件名未变 → 跳过，复用缓存
        guard filename != loadedFilename else { return }
        loadedFilename = filename

        guard !filename.isEmpty else {
            cachedImage = nil
            return
        }

        Task.detached(priority: .utility) {
            let url = FileManager.default
                .urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(filename)
            let image = UIImage(contentsOfFile: url.path)
            let luminance = image.flatMap { BackgroundContrast.averageLuminance(of: $0) }

            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.3)) {
                    cachedImage = image
                }
                imageLuminance = luminance
            }
        }
    }
}

// MARK: - 修饰符版本（便捷调用）

extension View {
    func appBackground(settings: AppSettings, radius: CGFloat) -> some View {
        self.background {
            AppBackgroundView(settings: settings, BGradius: radius)
        }
    }
}
