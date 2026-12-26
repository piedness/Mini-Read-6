//
//  StoreSchema.swift
//  Mini Read
//
//  持久化 schema 的显式版本与迁移计划。
//
//  ## 为什么要显式版本
//  在此之前容器直接由「当前 model 类型」构建（`Schema([bookItem.self, …])`），没有
//  版本号、没有迁移计划，每次加字段都靠 SwiftData 在打开时做隐式轻量迁移。轻量迁移
//  只覆盖「加可空字段 / 加带默认值字段」这类变化；一旦某次改动超出范围（改类型、加非空
//  约束），老用户的 store 会在启动时打不开——而启动路径上是 fatalError，进程直接死，
//  读者连「出了什么事」都看不到。
//  显式版本之后，每一次 schema 变化都落在一条可见的 MigrationStage 上：能轻量迁移的
//  走 lightweight，不能的在这里写 custom。失败则由 `StoreBootstrap` 降级到错误页，
//  而不是崩溃。
//
//  ## 版本的形状必须互不相同（2026-11-29 实测，务必记住）
//  Core Data 的 staged migration 用**模型校验和**（不是版本号字符串）来判断一个
//  旧 store 走到了哪一段：`-[NSStagedMigrationManager _findCurrentMigrationStageFromModelChecksum:]`。
//  两个版本的模型形状完全相同时，它们的校验和也相同；一旦迁移计划里有**两条以上的
//  stage**，就会命中
//
//      NSInvalidArgumentException: Duplicate version checksums across stages detected.
//
//  这是 ObjC 异常，Swift 的 `do/catch` 接不住——进程直接 abort。
//
//  P0-4 当初把 V2 定义成「与 V1 形状相同的空版本戳」，只留一条 stage，所以当时能跑通；
//  但那等于在计划里埋了一颗雷：只要下一次真改 schema 加上第二条 stage，所有旧库打开
//  都会崩。P0-3 落地时把它拆了：**不再保留形状相同的空版本**，版本号只出现在形状真正
//  不同的地方。
//
//  因此当前有四级（相邻形状互不相同）：
//    V1（1.0.0）历史形状，`PageProgress` 没有 `characterOffset`、`AppSettings` 61 字段
//    V2（2.0.0）`PageProgress.characterOffset: Int?`（P0-3）
//    V3（3.0.0）`AppSettings.appAppearanceMode`，62 字段（P1-2）
//    V4（4.0.0）`AppSettings.tocPanelUsesSystemSheet`，63 字段（当前形状）
//  P0-4 期间打过 2.0.0 戳的 store 形状与 V1 相同，校验和也因此与 V1 相同，
//  打开时会被识别成 V1 并正常迁到当前版本（harness 有专项验证）。
//
//  ## 历史形状要冻结成独立类型
//  版本枚举里直接引用顶层模型类型，只有在「该模型从此不再改」时才成立。`PageProgress`
//  在 P0-3 增加了字段，若 V1 仍引用顶层类型，V1 的形状会跟着变——历史 store 的校验和
//  就再也匹配不上任何 stage，升级路径断掉。
//  所以 V1 引用 `LegacyStoreModels.PageProgress`（一份**冻结**的字段副本，仅在迁移
//  时使用）。SwiftData 的实体名取类型名本身（嵌套也不会带上外层枚举），与旧 store
//  里的 `PageProgress` 一致。
//
//  ## 下一次改 schema 时怎么加版本（给后来者）
//  1. 先用 `Schema(versionedSchema: CurrentStoreSchema.self)` 建一个真实 store 做基线；
//  2. 复制被改动的模型为冻结副本（放 `LegacyStoreModels`，或在新的旧版本枚举里），
//     让**旧版本**引用冻结副本、新版本引用顶层类型。不要改已有冻结副本的字段；
//  3. 新增下一个版本枚举 `StoreSchemaV5`（5.0.0），`models` 指向改完之后的类型；
//  4. `StoreMigrationPlan.schemas` 追加 V5，`stages` 追加 V4 → V5；
//  5. 把 `CurrentStoreSchema` 改指向 V5；
//  6. **不要**为了"补一个版本戳"新增形状相同的版本——见上面那条崩溃；
//  7. DEBUG 下有守卫：版本号严格递增、相邻版本都有 stage、CurrentStoreSchema 指向最新。
//

import Foundation
import SwiftData

// MARK: - 冻结的历史模型

/// 迁移专用的历史模型形状。**字段冻结**：这里描述的是已经发布到用户设备上的 store，
/// 改一个字段就等于宣布旧库"不合法"。
///
/// 只在 `VersionedSchema.models` 里出现，业务代码一律用顶层的当前类型。
nonisolated enum LegacyStoreModels {

    /// `PageProgress` 在 P0-3 之前的形状：没有 `characterOffset`。
    @Model
    final class PageProgress {

        var bookKey: String = ""
        var src: String
        var pageIndex: Int
        var updatedAt: Date

        init(bookKey: String, src: String, pageIndex: Int) {
            self.bookKey   = bookKey
            self.src       = src
            self.pageIndex = pageIndex
            self.updatedAt = .now
        }
    }

    /// `AppSettings` 在 P1-2 之前的形状：没有 `appAppearanceMode`，`followSystemAppearance`
    /// 仍是唯一的外观字段。
    ///
    /// P1-2 新增 `appAppearanceMode`（String，带默认值）是一次 schema 变化。若 V1/V2 继续
    /// 引用顶层 `AppSettings`，它们的形状会跟着漂移（61 字段 → 62 字段），历史 store 的
    /// 校验和就再也匹配不上任何 stage，升级路径断掉（见文件头的「漂移」说明）。因此这里
    /// 冻结一份 61 字段的副本，V1/V2 引用它；V3 及之后的形状见 `LegacyStoreModelsV3`。
    ///
    /// 字段名、类型与顺序必须和 P1-1 时代的 `AppSettings` 一字不差；默认值只在新实体
    /// 创建时用到（迁移不会新建），但为求忠实也一并照抄。
    @Model
    final class AppSettings {

        var fontFamily: String = "LXGWWenKai"
        var fontSize: Double = 28.0
        var lineSpacing: Double = 20
        var paragraphSpacing: Double = 30
        var letterSpacing: Double = 0.0
        var marginTop: Double = 110.0
        var marginBottom: Double = 85.0
        var marginLeft: Double = 40.0
        var marginRight: Double = 40.0
        var textAlignment: String = "justified"
        var firstLineIndent: Bool = true

        var currentTheme: String = "default"
        var customBackgroundColor: String = "#FFFFFF"
        var customTextColor: String = "#000000"
        var customLinkColor: String = "#007AFF"
        var customSelectionColor: String = "#FFD700"

        var followSystemAppearance: Bool = true

        var readingBackgroundMode: String = "color"
        var readingBackgroundColorHex: String = "#F8F2E8"
        var readingBackgroundImageSource: String = "PageBackground2.jpg"

        var pageTransitionStyle: String = "slide"
        var volumeKeysTurn: Bool = false

        var showPageNumber: Bool = true
        var pageNumberPosition: String = "bottom center"
        var pageNumberFormat: String = "book"
        var showChapterTitle: Bool = false
        var chapterTitlePosition: String = "top center"
        var autoHideToolbar: Bool = true
        var toolbarHideDelay: Double = 3.0
        var keepScreenOn: Bool = true
        var restoreReaderOnLaunch: Bool = false

        var libraryViewMode: String = "grid"
        var listViewStyle: String = "standard"
        var sortBy: String = "dateAddedNew"

        var duplicateHandling: String = "skip"

        var storageLocation: String = "local"
        var cacheSizeLimit: Int = 500
        // 冻结值 2 = P1-1 时 `AppSettings.defaultPreloadPages` 的取值。
        var preloadPages: Int = 2
        var imageCacheQuality: String = "standard"
        var autoCleanCache: Bool = true

        var defaultHighlightColor: String = "yellow"
        var highlightOpacity: Double = 0.3
        var defaultAnnotationStyle: String = "highlight"
        var annotationLineWeight: String = "standard"
        var showNoteIndicators: Bool = true
        var noteIndicatorStyle: String = "bar"
        var showNoteCount: Bool = true

        var appLanguage: String = "system"
        var dateFormat: String = "system"
        var hapticFeedback: Bool = true
        var developerMode: Bool = false

        var appTintColorHex: String = "#6B7280"
        var appBackgroundMode: String = "image"
        var appBackgroundColorHex: String = "#242424"
        var appBackgroundGradientStartHex: String = "#F8FAFF"
        var appBackgroundGradientEndHex: String = "#E2E9F7"
        var appBackgroundImageSource: String = "AppBG.jpg"
        var maxImageCacheCount: Int = 5

        var appBackgroundColorHex_Dark: String = "#242424"
        var appBackgroundGradientStartHex_Dark: String = "#F8FAFF"
        var appBackgroundGradientEndHex_Dark: String = "#E2E9F7"

        init() {}
    }
}

/// V3 时代（P1-2 → 2026-12-26）`AppSettings` 的冻结形状：62 字段。
///
/// 与 `LegacyStoreModels.AppSettings`（61 字段）的差别只有 `appAppearanceMode`；
/// 与顶层 `AppSettings`（63 字段）的差别只有 `tocPanelUsesSystemSheet`。
/// V3 引用这份副本、V4 起引用顶层类型——顶层再加字段时，V3 的形状不能跟着漂移。
///
/// 为什么另起一个枚举而不是塞进 `LegacyStoreModels`：SwiftData 的实体名取类型名本身
/// （嵌套不带外层名），两个冻结副本都必须叫 `AppSettings` 才能对上旧 store 的实体名，
/// 同一个枚举里放不下两个同名嵌套类。
nonisolated enum LegacyStoreModelsV3 {

    @Model
    final class AppSettings {

        var fontFamily: String = "LXGWWenKai"
        var fontSize: Double = 28.0
        var lineSpacing: Double = 20
        var paragraphSpacing: Double = 30
        var letterSpacing: Double = 0.0
        var marginTop: Double = 110.0
        var marginBottom: Double = 85.0
        var marginLeft: Double = 40.0
        var marginRight: Double = 40.0
        var textAlignment: String = "justified"
        var firstLineIndent: Bool = true

        var currentTheme: String = "default"
        var customBackgroundColor: String = "#FFFFFF"
        var customTextColor: String = "#000000"
        var customLinkColor: String = "#007AFF"
        var customSelectionColor: String = "#FFD700"

        // 冻结值 "system" = 当时 `AppAppearanceMode.system.rawValue`。
        var appAppearanceMode: String = "system"
        var followSystemAppearance: Bool = true

        var readingBackgroundMode: String = "color"
        var readingBackgroundColorHex: String = "#F8F2E8"
        var readingBackgroundImageSource: String = "PageBackground2.jpg"

        var pageTransitionStyle: String = "slide"
        var volumeKeysTurn: Bool = false

        var showPageNumber: Bool = true
        var pageNumberPosition: String = "bottom center"
        var pageNumberFormat: String = "book"
        var showChapterTitle: Bool = false
        var chapterTitlePosition: String = "top center"
        var autoHideToolbar: Bool = true
        var toolbarHideDelay: Double = 3.0
        var keepScreenOn: Bool = true
        var restoreReaderOnLaunch: Bool = false

        var libraryViewMode: String = "grid"
        var listViewStyle: String = "standard"
        var sortBy: String = "dateAddedNew"

        var duplicateHandling: String = "skip"

        var storageLocation: String = "local"
        var cacheSizeLimit: Int = 500
        // 冻结值 2 = 当时 `AppSettings.defaultPreloadPages` 的取值。
        var preloadPages: Int = 2
        var imageCacheQuality: String = "standard"
        var autoCleanCache: Bool = true

        var defaultHighlightColor: String = "yellow"
        var highlightOpacity: Double = 0.3
        var defaultAnnotationStyle: String = "highlight"
        var annotationLineWeight: String = "standard"
        var showNoteIndicators: Bool = true
        var noteIndicatorStyle: String = "bar"
        var showNoteCount: Bool = true

        var appLanguage: String = "system"
        var dateFormat: String = "system"
        var hapticFeedback: Bool = true
        var developerMode: Bool = false

        var appTintColorHex: String = "#6B7280"
        var appBackgroundMode: String = "image"
        var appBackgroundColorHex: String = "#242424"
        var appBackgroundGradientStartHex: String = "#F8FAFF"
        var appBackgroundGradientEndHex: String = "#E2E9F7"
        var appBackgroundImageSource: String = "AppBG.jpg"
        var maxImageCacheCount: Int = 5

        var appBackgroundColorHex_Dark: String = "#242424"
        var appBackgroundGradientStartHex_Dark: String = "#F8FAFF"
        var appBackgroundGradientEndHex_Dark: String = "#E2E9F7"

        init() {}
    }
}

// MARK: - V1 · 历史形状（所有已发布版本写出的 store）

/// 历史上每个已发布版本写出的 store 形状。无显式版本号，等同 SwiftData 默认的 1.0.0。
///
/// 这份列表必须与旧代码手写的 8 个模型**一字不差**：少一个，旧 store 里对应的表就成了
/// 「未知实体」，容器直接打不开；多一个（例如 `UserBackgroundImage`，它虽是 @Model
/// 但从未进过容器），则是一次本不该发生的 schema 变化。
nonisolated enum StoreSchemaV1: VersionedSchema {

    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            bookItem.self,
            ReadingProgressRecord.self,
            LegacyStoreModels.AppSettings.self,
            LegacyStoreModels.PageProgress.self,
            ReadingSession.self,
            Bookmark.self,
            ReaderAnnotation.self,
            BookCollection.self
        ]
    }
}

// MARK: - V2 · PageProgress 带字符锚点

/// `PageProgress` 增加 `characterOffset: Int?`（P0-3）。
///
/// 其余模型与 V1 相同——它们尚未发生过形状变化，因此继续引用与 V1 相同的冻结类型。
/// 注意：**任何一个模型将来加/改字段，都必须像 `PageProgress` / `AppSettings` 一样
/// 为旧版本冻结副本**，否则旧版本的形状会跟着漂移，历史 store 就再也匹配不上迁移计划。
nonisolated enum StoreSchemaV2: VersionedSchema {

    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            bookItem.self,
            ReadingProgressRecord.self,
            LegacyStoreModels.AppSettings.self,
            PageProgress.self,
            ReadingSession.self,
            Bookmark.self,
            ReaderAnnotation.self,
            BookCollection.self
        ]
    }
}

// MARK: - V3 · AppSettings 带三态外观

/// V3 形状：`AppSettings` 增加 `appAppearanceMode: String`（P1-2），62 字段。
///
/// `AppSettings` 从「冻结的 61 字段副本」切到 `LegacyStoreModelsV3.AppSettings`
/// （冻结的 62 字段副本）；`followSystemAppearance` 列仍保留，只是数值由
/// `AppAppearanceMigration` 一次性折算后冻结。
nonisolated enum StoreSchemaV3: VersionedSchema {

    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            bookItem.self,
            ReadingProgressRecord.self,
            LegacyStoreModelsV3.AppSettings.self,
            PageProgress.self,
            ReadingSession.self,
            Bookmark.self,
            ReaderAnnotation.self,
            BookCollection.self
        ]
    }
}

// MARK: - V4 · 当前版本（AppSettings 带目录面板呈现偏好）

/// 当前形状：`AppSettings` 增加 `tocPanelUsesSystemSheet: Bool`（设置 → 个性化 → 强迫症选项），
/// 63 字段。
///
/// `AppSettings` 从「冻结的 62 字段副本」切回顶层类型（63 字段）；新增列带默认值
/// `false`，轻量迁移自动给旧行补上，行为与迁移前（iPad 用自绘浮层）一致。
nonisolated enum StoreSchemaV4: VersionedSchema {

    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            bookItem.self,
            ReadingProgressRecord.self,
            AppSettings.self,
            PageProgress.self,
            ReadingSession.self,
            Bookmark.self,
            ReaderAnnotation.self,
            BookCollection.self
        ]
    }
}

// MARK: - 当前版本入口

/// 代码里唯一应当引用的「当前版本」。
///
/// 容器一律用 `Schema(versionedSchema: CurrentStoreSchema.self)` 构建，而不是手写
/// `Schema([...])`：前者带着版本号，迁移计划才知道要迁到哪。
typealias CurrentStoreSchema = StoreSchemaV4

// MARK: - 迁移计划

/// V1 → V2 → …（未来）的迁移计划。容器通过 `StoreBootstrap` 使用它。
nonisolated enum StoreMigrationPlan: SchemaMigrationPlan {

    /// 所有已知版本，**按时间顺序**排列（旧 → 新）。SwiftData 据此定位 store 当前在哪一级。
    ///
    /// 硬约束：相邻版本形状不同。形状相同的两个版本无法区分，见文件头的崩溃说明。
    static var schemas: [any VersionedSchema.Type] {
        [StoreSchemaV1.self, StoreSchemaV2.self, StoreSchemaV3.self, StoreSchemaV4.self]
    }

    /// 相邻版本之间的迁移步骤。`schemas` 里每一对相邻版本都应当在这里有一条 stage。
    static var stages: [MigrationStage] {
        [
            // P0-3：给 PageProgress 加 Optional Int。Core Data 的轻量迁移能直接推导
            // （新增可空列，旧行填 NULL），不需要 custom。
            .lightweight(fromVersion: StoreSchemaV1.self, toVersion: StoreSchemaV2.self),

            // P1-2：给 AppSettings 加带默认值的 String（appAppearanceMode）。轻量迁移
            // 自动给旧行补上默认值 "system"（跟随系统），与迁移前的强制深色行为在
            // 外观层一致；真正的旧布尔折算由 `AppAppearanceMigration` 在启动时完成。
            .lightweight(fromVersion: StoreSchemaV2.self, toVersion: StoreSchemaV3.self),

            // 2026-12-26：给 AppSettings 加带默认值的 Bool（tocPanelUsesSystemSheet）。
            // 轻量迁移自动给旧行补上 false = 保持原行为（iPad 目录走 ZStack 自绘浮层）。
            .lightweight(fromVersion: StoreSchemaV3.self, toVersion: StoreSchemaV4.self)
        ]
    }
}

#if DEBUG

// MARK: - DEBUG 守卫

/// 版本表与迁移计划的自检。只读、不碰 store。
///
/// 改 schema 时最容易出的三类错：加了 V3 却忘了把 `CurrentStoreSchema` 指过去
/// （容器还在用旧版本打开，迁移计划白写）；`schemas` 里加了版本、`stages` 里漏了那一段
/// （SwiftData 找不到从上一级过来的路）；两个版本形状相同（Core Data 抛
/// `Duplicate version checksums` 直接 abort，连错误页都进不去）。三类都在启动时点名。
nonisolated enum StoreSchemaGuard {

    /// 有问题就返回第一条问题描述；全部正常返回 nil。
    static func issues() -> String? {
        let schemas = StoreMigrationPlan.schemas

        guard let latest = schemas.last else {
            return "StoreMigrationPlan.schemas 为空：至少要有一个版本。"
        }
        guard latest == CurrentStoreSchema.self else {
            return "CurrentStoreSchema 指向 \(CurrentStoreSchema.self)，但计划里的最新版本是 \(latest)。"
        }

        // 版本号必须严格递增，否则 SwiftData 无法判断 store 该走哪条 stage。
        // 用闭包而不是 key path：存在元类型上的静态成员 key path 会让 SILGen 崩溃。
        let versions = schemas.map { $0.versionIdentifier }
        for (older, newer) in zip(versions, versions.dropFirst()) where !(older < newer) {
            return "版本号没有严格递增：\(older) → \(newer)。"
        }

        // 每一对相邻版本都要有一条 stage 把它们接起来。
        let stages = StoreMigrationPlan.stages
        for (from, to) in zip(schemas, schemas.dropFirst()) {
            let connected = stages.contains { stage in
                switch stage {
                case .lightweight(let f, let t): return f == from && t == to
                case .custom(let f, let t, _, _):   return f == from && t == to
                @unknown default:                  return false
                }
            }
            guard connected else {
                return "缺少迁移 stage：\(from.versionIdentifier) → \(to.versionIdentifier)。"
            }
        }

        // 每个版本的 schema 都要能被 SwiftData 实体化。`Schema(versionedSchema:)` 对非法模型
        // 的表现是致命错误而不是抛错，所以这一步主要防「模型列表为空 / 重复」这类低级错误。
        for schema in schemas {
            let entityCount = Schema(versionedSchema: schema).entities.count
            guard entityCount > 0 else {
                return "版本 \(schema.versionIdentifier) 没有任何实体。"
            }
            guard entityCount == schema.models.count else {
                return "版本 \(schema.versionIdentifier)：models 有 \(schema.models.count) 个，实体化后只有 \(entityCount) 个（模型类型重复？）。"
            }
        }

        // 相邻版本形状必须不同：形状相同 = 校验和相同 = Core Data 无法定位 stage。
        // 比较实体名 + 属性名集合，足以发现「复制了一份空版本戳」这类错误。
        for (older, newer) in zip(schemas, schemas.dropFirst()) {
            if entityFingerprint(of: older) == entityFingerprint(of: newer) {
                return "版本 \(older.versionIdentifier) 与 \(newer.versionIdentifier) 形状完全相同："
                    + "Core Data 会因校验和重复抛出 Duplicate version checksums 并 abort。"
                    + "请让版本号只出现在形状真正不同的地方。"
            }
        }

        return nil
    }

    /// 版本的形状指纹：实体名 → 属性名（排序后）。不含类型细节，够用即可。
    private static func entityFingerprint(of schema: any VersionedSchema.Type) -> [String] {
        Schema(versionedSchema: schema).entities
            .map { entity in
                let attributes = entity.attributes.map(\.name).sorted().joined(separator: ",")
                return "\(entity.name){\(attributes)}"
            }
            .sorted()
    }
}

#endif
