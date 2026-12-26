//
//  StoreBootstrap.swift
//  Mini Read
//
//  打开持久化容器的唯一入口，以及打不开时的降级。
//
//  ## 三条路径
//  1. `open()`          当前版本 + 迁移计划。正常启动走这里；旧 store 在这一步被迁到当前版本。
//  2. `openReadOnly()`  当前版本的模型、不迁移、`allowsSave == false`。错误页上「以只读模式
//                       打开」走这里：数据库本身没坏时读者仍能进书库阅读，而 store 一个
//                       字节都不会被改写。形状比当前版本旧的 store 打不开——原因见该方法注释。
//  3. 都失败            返回 `.failed`，App 根视图换成 `StoreFailureView`：重试 / 只读 / 导出日志。
//
//  ## 为什么不再 fatalError
//  容器打不开的原因里有相当一部分是临时的（备份恢复正在写这个目录、磁盘满、系统升级后的
//  权限修复），重启一次就好。以前这些场景全部变成「一点图标就闪退」，读者既不知道原因，
//  也没有任何自救手段；开发者也拿不到任何诊断信息。
//

import Foundation
import SwiftData
import SwiftUI
internal import UIKit
import os

// MARK: - 失败快照

/// 容器打开时走的是哪条路径。
nonisolated enum StoreOpenPath: String, Sendable {
    /// 当前版本 + 迁移计划（正常启动路径）。
    case current
    /// 当前版本、不迁移、不保存（只读兜底路径）。
    case readOnly
}

/// 容器打不开时留下的诊断快照。
///
/// 用值类型而不是揣着一个 `Error`：错误页要展示、日志要导出、重试要累计，这些都不该
/// 依赖某个具体错误类型的生命周期。
nonisolated struct StoreOpenFailure: Sendable {

    let path: StoreOpenPath
    /// 面向开发者：错误链（域 / 码 / 底层描述）。
    let diagnostics: String
    let occurredAt: Date
    /// 本次进程内第几次尝试打开（含本次）。
    let attempt: Int

    /// 面向读者的一句话。读者不需要知道 SQLite 是什么，只需要知道「现在怎样、数据在不在」。
    var message: String {
        switch path {
        case .current:
            return "Mini Read 无法打开书库数据库。你的书籍、书签和笔记仍保存在本机，没有被删除或修改。"
        case .readOnly:
            return "连只读方式也无法打开书库：数据文件可能已损坏，或它来自一个只读模式下无法迁移的旧版本。Mini Read 不会擅自删除它——请先导出错误日志，再决定下一步。"
        }
    }
}

// MARK: - 打开结果

/// 容器打开的三种结局。App 根视图据此决定展示什么。
enum StoreOpenOutcome {
    /// 正常打开；旧 store 已迁移到当前版本。
    case ready(ModelContainer)
    /// 以只读方式打开：本次会话不会保存任何更改，store 未被改写。
    case readOnly(ModelContainer)
    /// 打不开：进入错误页。
    case failed(StoreOpenFailure)
}

// MARK: - 启动

enum StoreBootstrap {

    private static let logger = Logger(subsystem: "com.piednes.Mini-Read", category: "StoreBootstrap")

    /// 本次进程内所有打开失败（按时间顺序），供错误页与导出日志使用。成功后不清空：
    /// 「第一次失败、重试成功」本身就是有价值的诊断信息。
    private(set) static var failures: [StoreOpenFailure] = []

    /// 本次进程内尝试打开的总次数（成功也算）。
    private(set) static var attempts = 0

    /// 正常启动：当前版本 + 迁移计划，默认位置的 store。App 启动走这里。
    static func open() -> StoreOpenOutcome {
        let schema = Schema(versionedSchema: CurrentStoreSchema.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return openCurrent(schema: schema, configuration: configuration)
    }

    /// 正常启动，但打开指定位置的 store。给迁移实测用；App 启动走 `open()`。
    static func openCurrent(at storeURL: URL) -> StoreOpenOutcome {
        let schema = Schema(versionedSchema: CurrentStoreSchema.self)
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        return openCurrent(schema: schema, configuration: configuration)
    }

    /// 正常启动，但 store 只在内存里。给预览 / 测试用。
    static func openCurrentInMemory() -> StoreOpenOutcome {
        let schema = Schema(versionedSchema: CurrentStoreSchema.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return openCurrent(schema: schema, configuration: configuration)
    }

    private static func openCurrent(schema: Schema, configuration: ModelConfiguration) -> StoreOpenOutcome {
        attempts += 1
        #if DEBUG
        if let simulated = simulatedFailure(for: .current) { return .failed(record(.current, simulated)) }
        #endif
        do {
            let container = try ModelContainer(
                for: schema,
                migrationPlan: StoreMigrationPlan.self,
                configurations: [configuration]
            )
            if !failures.isEmpty {
                logger.notice("Store opened on attempt \(attempts) after \(failures.count) failure(s).")
            }
            return .ready(container)
        } catch {
            return .failed(record(.current, error))
        }
    }

    /// 只读兜底：用**当前版本**的模型打开，不迁移、不允许保存。
    ///
    /// ## 为什么不能像以前那样用 V1 打开
    /// P0-3 给 `PageProgress` 加字段时，为了保住旧库的升级路径，V1 引用的是一份**冻结的**
    /// 历史类型（`LegacyStoreModels.PageProgress`），它和 App 正在用的 `PageProgress` 是两个
    /// 不同的 Swift 类（实体名同为 `PageProgress`）。容器用 V1 打开后，App 只要 fetch
    /// `PageProgress`，SwiftData 就会在把行实体化成当前类型时抛
    ///
    ///     Fatal error: Failed to cast model PageProgress ... to PageProgress
    ///
    /// ——进程直接死，而且这是 `fatalError`，`do/catch` 接不住。换句话说：
    /// **容器用哪一版模型打开，App 就只能用那一版的类型取数据**，所以只读兜底必须与
    /// 业务代码用同一套类型，也就是当前版本。
    ///
    /// ## 代价（如实记录）
    /// 形状比当前版本旧的 store 无法只读打开：Core Data 会尝试就地迁移，只读库上必然失败
    /// （`attempt to write a readonly database`），且失败后它走「addPersistentStore 出错后
    /// 恢复」的路径，容器能建成、首次 fetch 却是上面那条 fatal error。所以这里**只试当前
    /// 版本一次**，宁可让读者退回错误页（数据仍在），也不给他一个一进阅读器就崩的库。
    ///
    /// 形状更新的 store（装过更高版本的构建）同理：只读打不开时报 `backwardMigration`，
    /// 由错误页提示。
    static func openReadOnly() -> StoreOpenOutcome {
        let schema = Schema(versionedSchema: CurrentStoreSchema.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, allowsSave: false)
        return openReadOnly(schema: schema, configuration: configuration)
    }

    /// 只读兜底，但打开指定位置的 store。给迁移实测用；错误页走 `openReadOnly()`。
    static func openReadOnly(at storeURL: URL) -> StoreOpenOutcome {
        let schema = Schema(versionedSchema: CurrentStoreSchema.self)
        let configuration = ModelConfiguration(schema: schema, url: storeURL, allowsSave: false)
        return openReadOnly(schema: schema, configuration: configuration)
    }

    private static func openReadOnly(schema: Schema, configuration: ModelConfiguration) -> StoreOpenOutcome {
        attempts += 1
        #if DEBUG
        if let simulated = simulatedFailure(for: .readOnly) { return .failed(record(.readOnly, simulated)) }
        #endif
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return .readOnly(container)
        } catch {
            return .failed(record(.readOnly, error))
        }
    }

    // MARK: - 记录

    private static func record(_ path: StoreOpenPath, _ error: any Error) -> StoreOpenFailure {
        let failure = StoreOpenFailure(
            path: path,
            diagnostics: describe(error),
            occurredAt: .now,
            attempt: attempts
        )
        failures.append(failure)
        // 进程级的可诊断信息：Console.app / sysdiagnose 都能按 subsystem 捞到。
        // 错误描述里只有域、码和 SwiftData 的内部说明，不含书籍内容。
        logger.error("Store open failed [\(path.rawValue, privacy: .public)] attempt \(attempts):\n\(failure.diagnostics, privacy: .public)")
        return failure
    }

    /// 把一条错误（连同它的底层错误链）摊平成可读文本，最多追 5 层。
    static func describe(_ error: any Error) -> String {
        var lines: [String] = []
        var current: NSError? = error as NSError
        var depth = 0
        while let err = current, depth < 5 {
            var line = "[\(depth)] \(err.domain) #\(err.code): \(err.localizedDescription)"
            if let reason = err.localizedFailureReason { line += " | \(reason)" }
            lines.append(line)
            lines.append("    \(String(describing: err))")
            // SwiftData 抛出来的错误不带 NSUnderlyingErrorKey：底层 Core Data 的说明
            // （文件损坏 / 格式不对 / 权限）只打到控制台。这里把错误码翻译成人话，
            // 否则日志里只剩一个 `SwiftDataError error 1`，没法据此判断下一步。
            if let swiftDataError = err as? SwiftDataError {
                lines.append("    含义: \(hint(for: swiftDataError))")
            }
            current = err.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return lines.joined(separator: "\n")
    }

    /// 容器打不开时最常见的几种 SwiftData 错误。
    static func hint(for error: SwiftDataError) -> String {
        switch error {
        case .loadIssueModelContainer:
            return "store 无法加载。常见原因：文件损坏或不是 SQLite、权限 / 磁盘问题、迁移失败。底层说明见 Console 中 CoreData 的输出。"
        case .backwardMigration:
            return "store 的 schema 版本比当前代码新：设备上装过更新的构建，又回退到旧版本。"
        case .unknownSchema:
            return "store 的 schema 版本不在迁移计划里：检查 StoreMigrationPlan.schemas 是否漏了历史版本。"
        case .modelValidationFailure:
            return "模型定义校验失败：通常是 @Model 上出现了 SwiftData 不支持的属性类型。"
        case .duplicateConfiguration:
            return "ModelConfiguration 重名。"
        case .configurationSchemaNotFoundInContainerSchema:
            return "配置引用的 schema 不在容器 schema 里。"
        case .configurationFileNameTooLong, .configurationFileNameContainsInvalidCharacters:
            return "store 文件名非法。"
        default:
            return "未归类的 SwiftDataError。"
        }
    }

    // MARK: - 诊断报告

    /// 导出用的诊断报告文本。
    ///
    /// **不含任何书籍内容**：只有 App / 系统版本、schema 版本、store 文件大小与错误链。
    /// 刻意不读磁盘剩余空间——那是 Required Reason API，且其规则禁止随报告离开设备。
    static func diagnosticReport() -> String {
        var lines: [String] = []
        lines.append("Mini Read · 书库诊断报告")
        lines.append("生成时间: \(ISO8601DateFormatter().string(from: .now))")
        lines.append("App 版本: \(appVersion)（build \(buildNumber)）")
        lines.append("系统: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("设备: \(UIDevice.current.model)")
        lines.append("当前 schema 版本: \(CurrentStoreSchema.versionIdentifier)")
        // 用闭包而不是 key path 字面量：`\ (any VersionedSchema.Type).versionIdentifier`
        // 这种「存在元类型上的静态成员」key path 会让 SILGen 直接崩溃（swiftlang-6.3.3 实测）。
        let planVersions = StoreMigrationPlan.schemas.map { $0.versionIdentifier.description }
        lines.append("迁移计划版本: \(planVersions.joined(separator: " → "))")
        lines.append("打开尝试: \(attempts) 次，其中失败 \(failures.count) 次")

        lines.append("")
        lines.append("store 文件（Application Support）:")
        let files = storeFiles
        if files.isEmpty {
            lines.append("  （没有找到 default.store* 文件）")
        } else {
            for file in files {
                lines.append("  \(file.name)  \(file.bytes) bytes")
            }
        }

        for failure in failures {
            lines.append("")
            lines.append("── 第 \(failure.attempt) 次尝试 · \(failure.path == .current ? "当前版本 + 迁移计划" : "只读（当前版本，不保存）") · \(ISO8601DateFormatter().string(from: failure.occurredAt))")
            lines.append(failure.diagnostics)
        }
        return lines.joined(separator: "\n")
    }

    /// 把诊断报告写进临时目录，返回文件 URL（供分享 / 保存到文件）。可能抛错。
    static func writeDiagnosticReport() throws -> URL {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let stamp = formatter.string(from: .now).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniRead-diagnostics-\(stamp).txt")
        try Data(diagnosticReport().utf8).write(to: url, options: .atomic)
        return url
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    /// Application Support 下的 store 文件（`default.store*`）及其大小。
    private static var storeFiles: [(name: String, bytes: Int64)] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: StoragePath.applicationSupport,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return contents
            .filter { $0.lastPathComponent.hasPrefix("default.store") }
            .compactMap { url in
                guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
                return (url.lastPathComponent, Int64(size))
            }
            .sorted { $0.name < $1.name }
    }
}

// MARK: - 只读标记

/// 容器是否以只读方式打开。只读会话里 UI 要把「不会保存」告诉读者。
nonisolated private struct ReadOnlyStoreKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// `true` 表示本次会话的容器 `allowsSave == false`：任何更改都不会保存。
    nonisolated var isReadOnlyStore: Bool {
        get { self[ReadOnlyStoreKey.self] }
        set { self[ReadOnlyStoreKey.self] = newValue }
    }
}

#if DEBUG

// MARK: - DEBUG：人为制造失败

extension StoreBootstrap {

    /// 人为制造容器打开失败，用来验证错误页（Debug 构建专用，Release 不编译这段）。
    ///
    /// 环境变量 `MINIREAD_STORE_OPEN`：
    /// - `1`：正常路径失败（可继续验证「以只读模式打开」兜底）；
    /// - `2`：正常路径与只读路径都失败（验证错误页终态）。
    ///
    /// 用法：`SIMCTL_CHILD_MINIREAD_STORE_OPEN=1 xcrun simctl launch <udid> com.piednes.Mini-Read`
    private static func simulatedFailure(for path: StoreOpenPath) -> (any Error)? {
        guard let raw = ProcessInfo.processInfo.environment["MINIREAD_STORE_OPEN"] else { return nil }
        switch (raw, path) {
        case ("1", .current), ("2", .current), ("2", .readOnly):
            return SimulatedStoreOpenFailure(path: path)
        default:
            return nil
        }
    }

    private nonisolated struct SimulatedStoreOpenFailure: LocalizedError {
        let path: StoreOpenPath
        var errorDescription: String? { "[DEBUG 人为模拟] \(path.rawValue) 路径打开失败" }
    }
}

#endif
