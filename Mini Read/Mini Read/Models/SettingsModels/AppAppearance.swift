//
//  AppAppearance.swift
//  Mini Read
//
//  App 外观偏好（P1-2）。
//
//  ## 为什么是三态而不是 Bool
//  旧字段 `followSystemAppearance` 只能表达「跟随系统 / 不跟随」，而「不跟随」
//  时是浅色还是深色没有地方存——根视图干脆写死了 `.preferredColorScheme(.dark)`，
//  于是「个性化」页的浅色分支从上线起就没生效过。
//
//  三态枚举是这件事的最小完整表达：system / light / dark。
//  `system` 映射为 nil（交给系统），另外两态映射成显式配色方案，
//  根视图只做一次 `preferredColorScheme(settings.appAppearance.colorScheme)`。
//
//  ## 与阅读器的边界
//  阅读器的纸面与墨色由 `ReadingBackground` 独立决定（见 `readerChromeColorScheme`），
//  不受这里影响。系统外观只作用于 App 外壳（首页、书库、设置、统计）。
//

import Foundation
import SwiftData
import SwiftUI

// MARK: - 三态

nonisolated enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light:  return "浅色"
        case .dark:   return "深色"
        }
    }

    /// `nil` = 跟随系统。`preferredColorScheme` 的原生语义就是这样。
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    /// 未知值（手改配置、未来版本回退）一律按「跟随系统」处理。
    static func resolve(_ rawValue: String) -> AppAppearanceMode {
        AppAppearanceMode(rawValue: rawValue) ?? .system
    }
}

extension AppSettings {

    var appAppearance: AppAppearanceMode {
        AppAppearanceMode.resolve(appAppearanceMode)
    }

    /// 根视图直接消费的配色方案。
    var preferredAppColorScheme: ColorScheme? {
        appAppearance.colorScheme
    }
}

// MARK: - 一次性存量折算

/// 把旧布尔字段折算进三态字段。
///
/// 旧字段从未有过 UI，唯一能写成 `false` 的路径是手改 / 导入配置文件；
/// 而「不跟随系统」时代 App 的实际外观是**强制深色**，所以 false → 深色。
/// `true`（默认值，绝大多数用户）→ 跟随系统。
///
/// 只跑一次：此后用户在「个性化 → 外观」里的选择不会被启动流程覆盖。
enum AppAppearanceMigration {

    /// 记账键。`internal` 而不是 private：验证 harness 需要在同一进程里
    /// 清掉记账、重跑迁移（见 record-evidence/p12）。
    static let didMigrateKey = "vellium.appAppearance.didMigrateToP12"

    /// App 启动时调一次（仅 `.ready` 容器）。没有设置行（全新安装）时直接记账。
    static func runIfNeeded(in context: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: didMigrateKey) else { return }

        var descriptor = FetchDescriptor<AppSettings>()
        descriptor.fetchLimit = 1
        guard let settings = try? context.fetch(descriptor).first else {
            defaults.set(true, forKey: didMigrateKey)
            return
        }

        settings.appAppearanceMode = settings.followSystemAppearance
            ? AppAppearanceMode.system.rawValue
            : AppAppearanceMode.dark.rawValue

        try? context.save()
        defaults.set(true, forKey: didMigrateKey)
    }
}
