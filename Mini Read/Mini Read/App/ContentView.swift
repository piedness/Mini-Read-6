//
//  ContentView.swift
//  TheNewVellium
//
//  Created by Max Piednes on 2026/4/11.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.isReadOnlyStore) private var isReadOnlyStore

    /// 只为外观偏好变化时重算根配色方案。
    ///
    /// `preferredColorScheme` 必须挂在**窗口内容的根**上才会改写整个 App；
    /// 放在设置页里只能改设置页自己。设置行的创建仍在 onAppear，首帧
    /// 没有设置时按「跟随系统」渲染，下一帧就与设置对齐。
    @Query private var settings: [AppSettings]

    private var preferredScheme: ColorScheme? {
        settings.first?.preferredAppColorScheme
    }

    var body: some View {
        TabsView()
            .preferredColorScheme(preferredScheme)
            // 只读会话（容器 `allowsSave == false`）顶部常驻一条说明。用 safeAreaInset
            // 而不是 overlay：内容整体下移，横幅永远不会盖住导航栏或任何控件。
            .safeAreaInset(edge: .top, spacing: 0) {
                if isReadOnlyStore {
                    ReadOnlyStoreBanner()
                }
            }
            .onAppear {
                initializeDefaultSettings()
                AvatarImageStore.shared.load()   // App 启动即加载，所有 View 首帧就有头像
            }
    }

    // 初始化默认设置（并确保 AppSettings 只有一条）
    private func initializeDefaultSettings() {
        // 走统一入口：既保证存在、又会在启动时收敛历史遗留的重复记录
        _ = modelContext.appSettings()
        try? modelContext.save()
    }
    
    
}

// MARK: - 只读横幅

/// 书库以只读方式打开时的顶部提示。
private struct ReadOnlyStoreBanner: View {
    var body: some View {
        Label("只读模式：本次不会保存任何更改", systemImage: "lock.fill")
            .font(.footnote.weight(.medium))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .secondarySystemBackground))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("只读模式")
            .accessibilityValue("书库以只读方式打开，本次会话不会保存任何更改；重启 App 后回到错误页")
    }
}
