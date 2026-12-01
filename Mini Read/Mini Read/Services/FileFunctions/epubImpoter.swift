//
//  epubImpoter.swift
//  TheNewVellium
//
//  EPUB 导入的唯一执行体。（2026-10-13 重写，修复「无去重 / 无错误 UI / 路径外泄」。）
//
//  原实现的三个问题：
//  1. **无去重**：同名文件再次导入时，解压目录先删再建。若同名却是另一本书，
//     旧书册的解压内容当场被覆盖——旧 bookItem 还在书架上，点开来已是新书的内容。
//  2. **无错误 UI**：每一步失败只 `print`，调用方拿不到原因，用户侧零提示（N8）。
//  3. **路径外泄**：调用方（Tabs）自己拼 `Documents/EpubReader/...` 字面量，
//     违背 `StoragePath` 路径收口纪律。
//
//  现在的契约：
//  - 去重键 = 源文件内容 SHA-256（随 `bookItem.importHash` 持久化）；
//    老书哈希为空串，永不与新导入的书相撞。
//  - 备份文件名与解压目录名都带唯一后缀（哈希前缀 + 冲突计数），
//    任何两次导入互不覆盖——keepBoth 语义因此天然成立。
//  - 所有磁盘工作串行在一条专用后台队列上（fileImporter 支持多选，
//     并发 staging 会撞目录竞争）。
//  - 返回结构化结果：成功（含全部元数据）/ 失败（用户可读中文原因）。
//    取消安全作用域、重复判定等需要主线程/SwiftData 的决策留给调用方。
//
//  2026-11-30（P0-5）加固：导入前先读 zip 中央目录做边界预检（条目数 /
//  单文件体积 / 总体积 / 压缩比 / 路径穿越 / 符号链接 / 加密条目），
//  解压期再按同一套限额复查一遍；XML 元数据走编码嗅探（UTF-16 合规书可导入）；
//  DRM / 加密内容在写库之前识别并明确拒绝；失败原因细分为
//  「格式不支持 / 体积超限 / 疑似恶意包 / 已加密 DRM / XML 编码错误」，
//  所有失败路径统一清理 staging 与备份，不留孤儿目录。
//

import Foundation
import ZipArchive
import CryptoKit

// MARK: - 路径常量（唯一定义处）

/// 导入相关的相对路径常量。`StoragePath` 的 backupRoot / extractedRoot 引用这里，
/// 保证「导入写入方」「存储统计方」「清理方」三方永远指向同一目录。
enum AppDirectory {
    static let root      = "EpubReader"
    static let backup    = "EpubReader/epubBackup"
    static let extracted = "EpubReader/epubExtr"
}

// MARK: - 错误（用户可读）

/// 导入失败的用户可读原因。原实现只有 `print`，UI 无从提示。
///
/// `noticeTitle` 是提示框标题，`errorDescription` 是正文。标题按失败类别分组，
/// 让用户一眼分得清「这书我不支持」和「这包可能有问题」。
enum EPUBImportError: LocalizedError {
    /// 源文件读不了（被移动/删除、无权限）
    case sourceUnreadable
    /// 复制到备份目录失败（空间不足等）
    case copyFailed(String)
    /// 解压失败：不是 zip，或 zip 损坏
    case unzipFailed
    /// 解压成功但结构不对：没有 META-INF/container.xml，不是 EPUB
    case notAnEPUB
    /// 解压结构合法但 OPF 读不出来（半截文件、格式怪异）
    case metadataParseFailed

    // MARK: P0-5 新增

    /// 条目数超限
    case archiveTooManyEntries(limit: Int, actual: Int)
    /// 单个文件解压后超限
    case archiveEntryTooLarge(name: String, bytes: UInt64)
    /// 整包解压后超限
    case archiveTooLarge(bytes: UInt64)
    /// 压缩比异常（zip 炸弹特征）
    case archiveSuspiciousCompression(name: String, ratio: Double)
    /// 路径穿越 / 绝对路径 / 盘符
    case archiveUnsafePath(name: String)
    /// 符号链接条目
    case archiveSymbolicLink(name: String)
    /// 条目被加密（zip 密码）
    case archiveEncrypted(name: String)
    /// 内容被 DRM 加密，无法阅读
    case drmProtected(reason: String)
    /// XML 元数据的编码判定不了
    case xmlEncodingUnreadable(file: String)

    /// 提示框标题。UI 用它区分失败类别（`errorDescription` 只说明细节）。
    var noticeTitle: String {
        switch self {
        case .sourceUnreadable:
            return "无法读取文件"
        case .copyFailed:
            return "无法写入书库"
        case .unzipFailed:
            return "文件已损坏"
        case .notAnEPUB, .metadataParseFailed:
            return "格式不支持"
        case .archiveTooManyEntries, .archiveEntryTooLarge, .archiveTooLarge:
            return "体积超限"
        case .archiveSuspiciousCompression, .archiveUnsafePath, .archiveSymbolicLink:
            return "疑似恶意文件"
        case .archiveEncrypted, .drmProtected:
            return "已加密 / DRM 保护"
        case .xmlEncodingUnreadable:
            return "XML 编码错误"
        }
    }

    var errorDescription: String? {
        switch self {
        case .sourceUnreadable:
            return "无法读取所选文件，它可能已被移动、删除或无权访问。"
        case .copyFailed(let reason):
            return "无法把文件复制进书库（\(reason)）。请检查设备可用空间后重试。"
        case .unzipFailed:
            return "这个文件解压失败，可能已损坏或根本不是 EPUB。"
        case .notAnEPUB:
            return "这个文件不是有效的 EPUB（缺少 META-INF/container.xml）。"
        case .metadataParseFailed:
            return "EPUB 解压成功，但读不出书籍信息，文件可能不完整。"

        case .archiveTooManyEntries(let limit, let actual):
            return "这个文件包含 \(actual) 个条目，超过单本书 \(limit) 个的上限。正常的 EPUB 不会有这么多文件。"
        case .archiveEntryTooLarge(let name, let bytes):
            return "包内文件「\(name)」解压后有 \(Self.megabytes(bytes))，超过单个文件的上限。"
        case .archiveTooLarge(let bytes):
            return "这个文件解压后超过 \(Self.megabytes(bytes))，超出可处理范围。请换一个体积正常的版本。"
        case .archiveSuspiciousCompression(let name, let ratio):
            return "包内「\(name)」的压缩比异常（约 \(Int(ratio))∶1），与正常电子书差异过大，已中止导入。"
        case .archiveUnsafePath(let name):
            return "包内路径「\(name)」指向书库目录之外，已中止导入以保护设备上的其它文件。"
        case .archiveSymbolicLink(let name):
            return "包内含符号链接「\(name)」，EPUB 不应包含这类条目，已中止导入。"
        case .archiveEncrypted(let name):
            return "包内「\(name)」被密码加密，Mini Read 无法解开，也就无法显示正文。"
        case .drmProtected(let reason):
            return "这本书带有 DRM 版权保护（\(reason)），需要专用阅读器才能打开。Mini Read 不解密受保护的内容。"
        case .xmlEncodingUnreadable(let file):
            return "无法确定「\(file)」的文字编码（既不是 UTF-8 也不是 UTF-16），可能是一个损坏或不规范的 EPUB。"
        }
    }

    /// 失败类别的稳定标识，供日志与 harness 断言使用。
    var category: String {
        switch self {
        case .sourceUnreadable:                       return "source"
        case .copyFailed:                             return "storage"
        case .unzipFailed:                            return "corrupt"
        case .notAnEPUB, .metadataParseFailed:        return "format"
        case .archiveTooManyEntries,
             .archiveEntryTooLarge,
             .archiveTooLarge:                        return "size"
        case .archiveSuspiciousCompression,
             .archiveUnsafePath,
             .archiveSymbolicLink:                    return "malicious"
        case .archiveEncrypted, .drmProtected:        return "encrypted"
        case .xmlEncodingUnreadable:                  return "encoding"
        }
    }

    private static func megabytes(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / (1024 * 1024)
        return mb >= 1024
            ? String(format: "%.1f GB", mb / 1024)
            : String(format: "%.0f MB", mb)
    }
}

// MARK: - 成功结果（Sendable，跨线程回传）

/// 一次成功 staging 的全部产物。纯值类型，可安全从后台队列带回主线程。
struct EPUBImportOutcome: Sendable {
    /// 源 .epub 内容的 SHA-256，书库去重键
    let contentHash: String
    /// 解压内容目录（已存在且含合法 EPUB 结构）
    let extrSubdir: URL
    /// 原件备份文件
    let backupURL: URL
    /// OPF 所在目录（阅读器拼接章节相对路径的基准）
    let resourceBaseURL: URL
    let title: String
    let author: String
    let publisher: String
    let coverImageURLs: [URL]
}

// MARK: - 导入主入口

/// 把用户选中的 .epub 落进书库目录并解析出元数据。
///
/// 只做「文件系统 + 解析」；不碰 SwiftData、不判断重复——
/// 去重需要查 `bookItem.importHash`，那是调用方（主线程）的职责。
func importEPUB(from sourceURL: URL) async -> Result<EPUBImportOutcome, EPUBImportError> {
    await withCheckedContinuation { continuation in
        EPUBImportQueue.sync {
            continuation.resume(returning: stageEPUBImport(from: sourceURL))
        }
    }
}

/// Staging 专用**串行**队列：fileImporter 允许多选，会连续调多次 staging。
/// 目录命名虽带唯一后缀，串行执行仍是最简单的正确性保证。
private let EPUBImportQueue = DispatchQueue(label: "com.vellium.epubimport", qos: .userInitiated)

/// 清掉一次 staging 的磁盘产物（重复跳过、失败回退时调用）。
/// 后台执行；万一删除失败也无妨——孤儿扫描按「目录在、书库无记录」回收。
func removeImportArtifacts(extrSubdir: URL, backupURL: URL) {
    EPUBImportQueue.async {
        discardImportArtifacts(extrSubdir: extrSubdir, backupURL: backupURL, context: "调用方回退")
    }
}

/// 同步删除 staging 产物。失败只记日志：孤儿目录由 `StorageCleaner` 按
/// 「目录在、书库无记录」回收，绝不能因为删不掉而让导入流程抛错。
private func discardImportArtifacts(extrSubdir: URL, backupURL: URL, context: String) {
    let fileManager = FileManager.default
    for url in [extrSubdir, backupURL] {
        guard fileManager.fileExists(atPath: url.path) else { continue }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            print("⚠️ 导入清理失败（\(context)）：\(url.lastPathComponent) — \(error.localizedDescription)")
        }
    }
}

// MARK: - Staging（同步，只在 EPUBImportQueue 上跑）

private func stageEPUBImport(from sourceURL: URL) -> Result<EPUBImportOutcome, EPUBImportError> {
    // 0. 兜底两个根目录。原实现里有这一步，重写时差点漏掉——
    //    全新安装（或清理过数据）时 backupRoot/extractedRoot 都不存在，
    //    后面 copyItem 会连错都没处说。pathExists 判断放在 try? 之后无意义，
    //    createDirectory 对已存在目录是幂等成功。
    do {
        try FileManager.default.createDirectory(
            at: StoragePath.backupRoot, withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: StoragePath.extractedRoot, withIntermediateDirectories: true
        )
    } catch {
        return .failure(.copyFailed(error.localizedDescription))
    }

    // 1. 压缩包预检——在动盘（复制/解压）之前完成。
    //    只读 EOCD 与中央目录，不解压任何条目：zip 炸弹不会有机会写满磁盘，
    //    路径穿越条目也不会被「净化」成一个看起来正常的包。
    switch ZIPPreflight.inspect(url: sourceURL) {
    case .success:
        break
    case .failure(let failure):
        return .failure(EPUBImportError(preflight: failure))
    }

    // 2. 内容哈希——先算再动盘，重复导入可以零落盘直接跳过
    guard let hash = EPUBHasher.sha256(ofFileAt: sourceURL) else { return .failure(.sourceUnreadable) }

    // 3. 唯一命名：同名不同书、同书 keepBoth 两种场景都不互覆盖
    let baseName = EPUBImportNaming.sanitizedBaseName(
        sourceURL.deletingPathExtension().lastPathComponent
    ) + "-" + String(hash.prefix(8))
    let backupURL = EPUBImportNaming.uniqueURL(
        for: baseName, extension: "epub", in: StoragePath.backupRoot
    )
    let extrSubdir = EPUBImportNaming.uniqueDirectoryURL(
        for: baseName, in: StoragePath.extractedRoot
    )

    // 4. 复制原件进备份目录
    do {
        if FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.removeItem(at: backupURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: backupURL)
    } catch {
        return .failure(.copyFailed(error.localizedDescription))
    }

    // 5. 解压（带限额复查）
    do {
        try FileManager.default.createDirectory(
            at: extrSubdir, withIntermediateDirectories: true
        )
        let guardDelegate = EPUBUnzipGuard()
        let ok = SSZipArchive.unzipFile(
            atPath: backupURL.path,
            toDestination: extrSubdir.path,
            delegate: guardDelegate
        )
        guard ok else {
            // delegate 拒绝时 SSZipArchive 也返回 NO：优先报出真正的越界原因，
            // 否则用户看到的只是「文件已损坏」。
            discardImportArtifacts(extrSubdir: extrSubdir, backupURL: backupURL, context: "解压失败")
            if let rejection = guardDelegate.rejection {
                return .failure(EPUBImportError(preflight: rejection))
            }
            return .failure(.unzipFailed)
        }

        // 6. 结构预检：META-INF/container.xml 是合法 EPUB 的硬性标志。
        //    原来「是不是 EPUB」要等解析 OPF 才知道，且失败时解压产物已经落盘。
        guard FileManager.default.fileExists(
            atPath: extrSubdir.appendingPathComponent("META-INF/container.xml").path
        ) else {
            discardImportArtifacts(extrSubdir: extrSubdir, backupURL: backupURL, context: "缺 container.xml")
            return .failure(.notAnEPUB)
        }

        // 7. DRM / 加密探测。放在解析元数据之前：加密书的 OPF 往往仍然可读，
        //    若先写库再发现「正文全是密文」，用户会得到一本打不开的假书。
        let protection = EPUBContentProtection.inspect(extractedRoot: extrSubdir)
        if case .drm(let reason) = protection {
            discardImportArtifacts(extrSubdir: extrSubdir, backupURL: backupURL, context: "DRM")
            return .failure(.drmProtected(reason: reason))
        }

        // 8. 解析元数据（严格模式：编码判定不了要报出来，不能默默按 UTF-8 解）。
        //    EPUBBook 的 lazy 属性全部在这一步访问——值取出来后装进 Sendable
        //    结构体，不跨线程触碰 lazy 缓存。
        let book: EPUBBook
        switch EPUBBook.load(contentsOf: extrSubdir) {
        case .success(let loaded):
            book = loaded
        case .failure(let failure):
            discardImportArtifacts(extrSubdir: extrSubdir, backupURL: backupURL, context: "元数据解析")
            return .failure(EPUBImportError(load: failure))
        }

        let outcome = EPUBImportOutcome(
            contentHash: hash,
            extrSubdir: extrSubdir,
            backupURL: backupURL,
            resourceBaseURL: book.resourceBaseURL,
            title: book.opf.metadata.titles.first ?? sourceURL.deletingPathExtension().lastPathComponent,
            author: book.opf.metadata.creators.first ?? "Unknown Author",
            publisher: book.opf.metadata.publisher ?? "Unknown Publisher",
            coverImageURLs: book.coverImageURLs
        )
        return .success(outcome)
    } catch {
        discardImportArtifacts(extrSubdir: extrSubdir, backupURL: backupURL, context: "未预期异常")
        return .failure(.copyFailed(error.localizedDescription))
    }
}

// MARK: - 失败原因映射

private extension EPUBImportError {

    /// zip 预检 / 解压复查的拒绝原因 → 用户可读错误。
    init(preflight failure: ZIPPreflightFailure) {
        switch failure {
        case .notAZIP:
            self = .notAnEPUB
        case .unreadable:
            self = .sourceUnreadable
        case .tooManyEntries(let limit, let actual):
            self = .archiveTooManyEntries(limit: limit, actual: actual)
        case .entryTooLarge(let name, let bytes):
            self = .archiveEntryTooLarge(name: name, bytes: bytes)
        case .archiveTooLarge(let bytes):
            self = .archiveTooLarge(bytes: bytes)
        case .suspiciousCompression(let name, let ratio):
            self = .archiveSuspiciousCompression(name: name, ratio: ratio)
        case .unsafePath(let name):
            self = .archiveUnsafePath(name: name)
        case .symbolicLink(let name):
            self = .archiveSymbolicLink(name: name)
        case .encryptedEntry(let name):
            self = .archiveEncrypted(name: name)
        // 中央目录本身坏了：与「解压失败」同义，用户能做的都是换文件。
        case .malformed:
            self = .unzipFailed
        }
    }

    /// 元数据加载失败 → 用户可读错误。
    init(load failure: EPUBBook.LoadFailure) {
        switch failure {
        case .container(.unreadable):
            // container.xml 都不存在：结构预检已经挡过一次，走到这里说明是
            // 权限/IO 层面的问题，按「不是 EPUB」报最不容易误导。
            self = .notAnEPUB
        case .container(.encodingUndetermined):
            self = .xmlEncodingUnreadable(file: "META-INF/container.xml")
        case .container(.structureInvalid):
            self = .notAnEPUB
        case .container(.opfPathUnsafe(let path)), .opfPathUnsafe(let path):
            self = .archiveUnsafePath(name: path)
        case .opf(.unreadable):
            self = .metadataParseFailed
        case .opf(.encodingUndetermined):
            self = .xmlEncodingUnreadable(file: "OPF 包文件")
        case .opf(.structureInvalid):
            self = .metadataParseFailed
        }
    }
}

// MARK: - 稳定内容哈希

/// 流式计算大文件的 SHA-256。整书可能上百 MB，不能一次性读进内存。
private enum EPUBHasher {
    static func sha256(ofFileAt url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        let chunkSize = 1024 * 1024
        while true {
            let chunk = handle.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - 安全命名

/// 目录/文件名净化与唯一化。文件名直接来自用户磁盘，可能含 `/`、`:`、
/// 换行等——与原「设置配置文件导出」的净化同一套字符表。
private enum EPUBImportNaming {

    /// 非法字符替换为 `-`；空名回退 `book`；截到 48 字符
    /// （目录名还要追加哈希与计数，无限制全长会在长文件名书目上爆 PATH_MAX）。
    static func sanitizedBaseName(_ raw: String) -> String {
        let cleaned = raw.replacingOccurrences(
            of: "[/\\\\:*?\"<>|\\r\\n]",
            with: "-",
            options: .regularExpression
        )
        let trimmed = String(cleaned.prefix(48))
        return trimmed.isEmpty ? "book" : trimmed
    }

    /// 在目录里找一个不冲突的文件 URL（含后缀）。
    static func uniqueURL(for base: String, extension ext: String, in directory: URL) -> URL {
        let candidate = directory.appendingPathComponent("\(base).\(ext)")
        return disambiguate(candidate) { idx in
            directory.appendingPathComponent("\(base)-\(idx).\(ext)")
        }
    }

    /// 在目录里找一个不冲突的子目录 URL（无后缀）。
    static func uniqueDirectoryURL(for base: String, in directory: URL) -> URL {
        let candidate = directory.appendingPathComponent(base, isDirectory: true)
        return disambiguate(candidate) { idx in
            directory.appendingPathComponent("\(base)-\(idx)", isDirectory: true)
        }
    }

    /// 首个不存在的 URL；冲突时按 -2、-3… 递增。父目录保证已创建，
    /// fileExists 不会因父目录缺失而误判。
    private static func disambiguate(_ first: URL, make: (Int) -> URL) -> URL {
        guard FileManager.default.fileExists(atPath: first.path) else { return first }
        var index = 2
        while true {
            let candidate = make(index)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }
}
