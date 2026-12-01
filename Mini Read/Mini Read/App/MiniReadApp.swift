//
//  TheNewVelliumApp.swift
//  TheNewVellium
//
//  Created by Max Piednes on 2026/4/11.
//

import SwiftUI
import SwiftData
internal import UIKit

@main
struct Mini_ReadApp: App {

    /// 容器打开的结果。启动时定一次；错误页上的「重试」「以只读模式打开」会重新赋值。
    ///
    /// 用 `@State` 而不是像以前那样把容器做成存储属性：容器可能**根本打不开**，
    /// 而 App 的 `body` 必须在两种情况下都能渲染——要么正常书库，要么错误页。
    @State private var storeOutcome: StoreOpenOutcome

    init() {
        // 导航栏字体是全局外观（`UINavigationBar.appearance()`），必须在启动时
        // 一次性定好。它原先写在 `SettingSplit.init()` 里——那等于「设置页被
        // 构造」的副作用：首页 / 书库的导航栏能否拿到衬线标题，取决于 TabView
        // 有没有提前把设置页的视图值建出来。现在这两个 tab 都走系统导航栏，
        // 依赖必须确定，所以挪到这里。
        Self.applySerifNavigationAppearance()

        // 启动时把用户导入的字体重新注册进当前进程（.process 作用域不跨进程保留），
        // 保证重启后正文 / 预览仍能按名字解析到这些字体。
        ImportedFontStore.registerAll()

        // 打开容器（当前 schema 版本 + 迁移计划），再跑依赖容器的启动任务。
        // 这里不再 fatalError：打不开时 outcome 是 `.failed`，根视图会换成
        // `StoreFailureView`（重试 / 只读打开 / 导出日志），进程继续活着。
        let outcome = StoreBootstrap.open()
        Self.performStartupTasks(for: outcome)
        _storeOutcome = State(initialValue: outcome)
    }

    /// 依赖容器的启动任务。
    ///
    /// 只读模式只跑**纯读取**的那一项：其余任务会写 store（补设置、补默认书单）
    /// 或动磁盘（清理分页缓存），在「容器打不开、数据可能有问题」的时刻都不该执行。
    private static func performStartupTasks(for outcome: StoreOpenOutcome) {
        switch outcome {
        case .ready(let container):
            let context = container.mainContext

            // P1-1：把「从未生效过」的设置字段在首次启动时归位，
            // 避免接通后老用户的存量值突然生效（见 SettingsWiringMigration）。
            SettingsWiringMigration.runIfNeeded(in: context)

            // P1-2：旧外观布尔折算成三态外观。必须在首帧渲染前完成，
            // 否则首帧会先按「跟随系统」画一遍再跳成用户选过的深色。
            AppAppearanceMigration.runIfNeeded(in: context)

            // 播种触觉反馈总闸。必须在这里做，不能只靠"设置变更时同步"：
            // 用户把开关关掉后冷启动 App，若闸门一直停在默认值上，
            // 第一帧起的所有震动都会照常发出——开关形同虚设。
            Haptics.seed(from: context)

            // 翻页样式字段此前从未被阅读器读取，存量值只是 schema 默认值。
            // 接通前先归位，避免老用户升级后翻页方式被静默改掉（见 PageTurnStyle.swift）。
            PageTurnStyleMigration.runIfNeeded(in: context)

            // P1-1 接通的缓存偏好：封面画质要在首帧前就位（书库第一屏就要解码封面）；
            // 分页缓存超限清理丢后台，不阻塞启动。
            let settings = context.appSettings()
            CoverThumbnail.applyImageCacheQuality(settings.imageCacheQuality)
            StorageCleaner.autoCleanPaginationCacheIfNeeded(
                limitMB: settings.cacheSizeLimit,
                enabled: settings.autoCleanCache
            )

            // 默认书单「my favorite」：长按书籍的「Add to My Favorite」直接写进它。
            // 菜单目标是写死的，目标不存在就等于那条菜单失效，所以启动时补齐。
            DefaultCollection.ensure(in: context)

        case .readOnly(let container):
            Haptics.seed(from: container.mainContext)

        case .failed:
            break
        }
    }

    /// 导航栏（inline + large）统一用衬线体，与正文的 Georgia 语汇一致。
    ///
    /// 只改字体与前景色，不配背景：背景留给系统的 scroll edge effect，
    /// 内容滚到栏下时才会有那层渐进模糊；自己塞一块材质会和它打架。
    private static func applySerifNavigationAppearance() {
        let appearance = UINavigationBarAppearance()

        // MARK: - inline title（小标题）
        let inlineBase = UIFont.preferredFont(forTextStyle: .body)
        let inlineDescriptor = (inlineBase.fontDescriptor.withDesign(.serif) ?? inlineBase.fontDescriptor)
            .withSymbolicTraits(.traitBold) ?? inlineBase.fontDescriptor
        appearance.titleTextAttributes = [
            .font: UIFont(descriptor: inlineDescriptor, size: 0),
            .foregroundColor: UIColor.label
        ]

        // MARK: - large title（大标题）
        let largeBase = UIFont.preferredFont(forTextStyle: .largeTitle)
        let largeDescriptor = (largeBase.fontDescriptor.withDesign(.serif) ?? largeBase.fontDescriptor)
            .withSymbolicTraits(.traitBold) ?? largeBase.fontDescriptor
        appearance.largeTitleTextAttributes = [
            .font: UIFont(descriptor: largeDescriptor, size: 0),
            .foregroundColor: UIColor.label
        ]

        let navBar = UINavigationBar.appearance()
        navBar.standardAppearance = appearance
        navBar.scrollEdgeAppearance = appearance
        navBar.compactAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            rootContent
        }
    }

    /// 根视图由容器打开结果决定。`.modelContainer` 跟着各自的分支走：
    /// 失败分支没有容器，也绝不实例化任何读 `modelContext` 的视图。
    @ViewBuilder
    private var rootContent: some View {
        switch storeOutcome {
        case .ready(let container):
            ContentView()
                .modelContainer(container)

        case .readOnly(let container):
            ContentView()
                .environment(\.isReadOnlyStore, true)
                .modelContainer(container)

        case .failed(let failure):
            StoreFailureView(
                failure: failure,
                history: StoreBootstrap.failures,
                onRetry: retry(StoreBootstrap.open),
                onOpenReadOnly: retry(StoreBootstrap.openReadOnly)
            )
        }
    }

    /// 错误页上的动作：重新打开容器，成功后补跑启动任务并切换根视图。
    private func retry(_ open: @escaping () -> StoreOpenOutcome) -> () -> Void {
        {
            let outcome = open()
            Self.performStartupTasks(for: outcome)
            storeOutcome = outcome
        }
    }
}
