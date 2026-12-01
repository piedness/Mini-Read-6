//
//  SettingsWiringMigration.swift
//  Mini Read
//
//  P1-1「设置字段接通」的一次性存量归位。
//
//  背景：textAlignment / preloadPages / imageCacheQuality 三个字段从加入
//  schema 起就没有任何读取方——用户即使改过（或通过配置文件导入过非默认值），
//  也不会有任何可见效果。一旦把它们接到排版与缓存上，存量值会突然生效，
//  等于替用户做了一次他没做过的选择。
//
//  处理方式与 `PageTurnStyleMigration` 同构（见 PageTurnStyle.swift）：
//  首次启动时把这三个字段统一写回**接通后的安全默认值**（两端对齐 / 预取 2 章 /
//  标准画质），此后用户的修改才是真实意图。全新安装没有设置行，直接记账跳过。
//
//  唯一的例外是 `maxImageCacheCount`：它此前与「个性化 → 保留历史图片」
//  真正写盘的 UserDefaults 键 `bgImageCacheLimit` 并存。这里做单向往迁——
//  把用户已经选过的张数搬进字段，再删掉旧键，而不是把用户的真实选择抹掉。
//

import Foundation
import SwiftData

enum SettingsWiringMigration {

    private static let didMigrateKey = "vellium.settingsWiring.didMigrateToWiredP11"

    /// 「个性化 → 保留历史图片」旧存储键。P1-1 起改存 `AppSettings.maxImageCacheCount`。
    private static let legacyBackgroundHistoryLimitKey = "bgImageCacheLimit"

    /// 「保留历史图片」的可选范围（与设置页 Stepper 一致）。
    private static let backgroundHistoryLimitRange = 3...20

    /// App 启动时调一次（仅 `.ready` 容器）。幂等；只写一次。
    static func runIfNeeded(in context: ModelContext) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: didMigrateKey) else { return }

        // `integer(forKey:)` 对缺失键返回 0，无法区分"没设置过"与"设成 0"；
        // `object(forKey:)` 能。
        let legacyLimit = (defaults.object(forKey: legacyBackgroundHistoryLimitKey) as? NSNumber)?.intValue

        var descriptor = FetchDescriptor<AppSettings>()
        descriptor.fetchLimit = 1
        let existing = try? context.fetch(descriptor).first

        // 全新安装：没有设置行、也没有历史键，没有需要归位的东西。
        guard existing != nil || legacyLimit != nil else {
            defaults.set(true, forKey: didMigrateKey)
            return
        }

        // 有历史键但没有设置行（重装 / 容器重建）：此时才创建设置行，
        // 否则为了一个键盘值凭空插一行不值得。
        let settings = existing ?? context.appSettings()

        // 1. 从未生效过的三个字段 → 接通后的默认值
        settings.textAlignment    = ReaderTextAlignment.justified.rawValue
        settings.preloadPages     = AppSettings.defaultPreloadPages
        settings.imageCacheQuality = ImageCacheQuality.standard.rawValue

        // 2. 背景图历史张数：用户真实选过的值优先
        if let legacyLimit {
            settings.maxImageCacheCount = min(
                max(legacyLimit, backgroundHistoryLimitRange.lowerBound),
                backgroundHistoryLimitRange.upperBound
            )
            defaults.removeObject(forKey: legacyBackgroundHistoryLimitKey)
        }

        try? context.save()
        defaults.set(true, forKey: didMigrateKey)
    }
}
