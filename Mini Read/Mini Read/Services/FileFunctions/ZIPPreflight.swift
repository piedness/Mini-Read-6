//
//  ZIPPreflight.swift
//  Mini Read
//
//  EPUB 压缩包的中央目录预检（2026-11-30，P0-5）。
//
//  为什么要在解压前读中央目录：解压是不可逆的资源承诺。一个 1MB 的 zip 炸弹
//  可以展开成几十 GB，等 `SSZipArchive.unzipFile` 跑完再检查，磁盘已经满了；
//  路径穿越条目（`../../Documents/x`）更是在解压过程中就写到了 staging 之外
//  （ZipArchive 自带净化，但净化的语义是「改写」，我们要的是「拒绝」）。
//
//  所以顺序是：先读 EOCD + 中央目录（只读几百字节到几 MB，不解压任何条目），
//  逐条校验条目数 / 单文件体积 / 总体积 / 压缩比 / 路径 / 符号链接 / 加密标志，
//  全部通过才允许解压。解压过程中再用 `EPUBUnzipGuard` 按同一套规则复查一遍
//  （纵深防御：中央目录与实际条目不一致的畸形包会被就地中止）。
//
//  这里只解析 ZIP 的元数据，不实现解压——解压仍然只走 ZipArchive。
//

import Foundation

// MARK: - 条目

/// 中央目录里的一条记录。只保留安全判断需要的字段。
nonisolated struct ZIPArchiveEntry: Sendable, Equatable {
    let name: String
    let compressedBytes: UInt64
    let uncompressedBytes: UInt64
    let flags: UInt16
    let compressionMethod: UInt16
    let externalAttributes: UInt32
    let versionMadeBy: UInt16

    var isDirectory: Bool { name.hasSuffix("/") }

    /// Unix 模式位里的 S_IFLNK（0xA000）。只有 versionMadeBy 高字节为 3（Unix）
    /// 时外部属性才是 POSIX mode；Windows 造包时那 4 字节是 DOS 属性。
    var isSymbolicLink: Bool {
        guard versionMadeBy >> 8 == 3 else { return false }
        return (externalAttributes >> 16) & 0xF000 == 0xA000
    }

    /// 传统加密（flag bit 0）或 AES（method 99）。EPUB 不允许加密条目，
    /// 出现即说明这本书需要密码 / 被 DRM 包过。
    var isEncrypted: Bool {
        flags & 0x0001 != 0 || compressionMethod == 99
    }
}

// MARK: - 限额

/// 导入包的硬边界。取值依据：正常 EPUB 的条目数在几百量级（图多的画册也就
/// 一两千），单章/单图很少超过 20MB；一本 500MB 的书已经属于异常大的图册。
/// 阈值留了足够余量，只拦「明显不是书」的包。
nonisolated struct ZIPPreflightLimits: Sendable {
    /// 条目总数上限
    var maxEntries = 8_000
    /// 单个条目解压后上限（256MB）
    var maxEntryUncompressedBytes: UInt64 = 256 << 20
    /// 整包解压后总上限（1GB）
    var maxTotalUncompressedBytes: UInt64 = 1 << 30
    /// 单条目压缩比上限（解压后 / 压缩后）。文本正常 3~10 倍，图片接近 1 倍。
    var maxEntryCompressionRatio = 200.0
    /// 整包压缩比上限
    var maxTotalCompressionRatio = 120.0
    /// 压缩比只对超过这个体积的条目生效：几百字节的小文件压缩比天然夸张。
    var ratioSampleFloor: UInt64 = 1 << 20
    /// 中央目录本身的上限。8000 条目 × 约 100 字节 ≈ 800KB，16MB 已经很宽松。
    var maxCentralDirectoryBytes: UInt64 = 16 << 20

    static let epub = ZIPPreflightLimits()
}

// MARK: - 预检结果

/// 通过预检后的统计。只用于日志与诊断。
nonisolated struct ZIPInventory: Sendable, Equatable {
    let entryCount: Int
    let fileCount: Int
    let directoryCount: Int
    let totalUncompressedBytes: UInt64
    let totalCompressedBytes: UInt64
}

/// 预检拒绝原因。每一种都对应一条用户可理解的导入错误。
nonisolated enum ZIPPreflightFailure: Error, Sendable, Equatable {
    /// 不是 zip（没有 EOCD 签名）
    case notAZIP
    /// 读盘失败
    case unreadable(String)
    /// 条目数超限
    case tooManyEntries(limit: Int, actual: Int)
    /// 单条目解压后体积超限
    case entryTooLarge(name: String, bytes: UInt64)
    /// 整包解压后体积超限
    case archiveTooLarge(bytes: UInt64)
    /// 压缩比异常（zip 炸弹特征）
    case suspiciousCompression(name: String, ratio: Double)
    /// 路径穿越 / 绝对路径 / 盘符
    case unsafePath(name: String)
    /// 符号链接条目
    case symbolicLink(name: String)
    /// 条目被加密
    case encryptedEntry(name: String)
    /// 中央目录结构损坏或超出可校验范围
    case malformed(String)
}

// MARK: - 预检

nonisolated enum ZIPPreflight {

    /// 读取中央目录并逐条校验。不解压、不创建任何文件。
    static func inspect(
        url: URL,
        limits: ZIPPreflightLimits = .epub
    ) -> Result<ZIPInventory, ZIPPreflightFailure> {
        do {
            return .success(try inspectOrThrow(url: url, limits: limits))
        } catch let failure as ZIPPreflightFailure {
            return .failure(failure)
        } catch {
            return .failure(.unreadable(error.localizedDescription))
        }
    }

    static func inspectOrThrow(
        url: URL,
        limits: ZIPPreflightLimits = .epub
    ) throws -> ZIPInventory {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw ZIPPreflightFailure.unreadable(error.localizedDescription)
        }
        defer { try? handle.close() }

        let fileSize = try fileSize(of: handle)

        // 极端情况：空文件 / 比 EOCD 还短
        guard fileSize >= 22 else { throw ZIPPreflightFailure.notAZIP }

        let directory = try locateCentralDirectory(handle: handle, fileSize: fileSize, limits: limits)
        let entries = try readEntries(
            handle: handle,
            directory: directory,
            limits: limits
        )

        var totalCompressed: UInt64 = 0
        var totalUncompressed: UInt64 = 0
        var fileCount = 0
        var directoryCount = 0

        for entry in entries {
            try validate(entry: entry, limits: limits)

            if entry.isDirectory {
                directoryCount += 1
            } else {
                fileCount += 1
            }

            totalCompressed = saturatingAdd(totalCompressed, entry.compressedBytes)
            totalUncompressed = saturatingAdd(totalUncompressed, entry.uncompressedBytes)

            if totalUncompressed > limits.maxTotalUncompressedBytes {
                throw ZIPPreflightFailure.archiveTooLarge(bytes: totalUncompressed)
            }
        }

        if totalUncompressed >= limits.ratioSampleFloor, totalCompressed > 0 {
            let ratio = Double(totalUncompressed) / Double(totalCompressed)
            if ratio > limits.maxTotalCompressionRatio {
                throw ZIPPreflightFailure.suspiciousCompression(
                    name: "（整包）", ratio: ratio
                )
            }
        }

        return ZIPInventory(
            entryCount: entries.count,
            fileCount: fileCount,
            directoryCount: directoryCount,
            totalUncompressedBytes: totalUncompressed,
            totalCompressedBytes: totalCompressed
        )
    }

    // MARK: 单条校验

    static func validate(entry: ZIPArchiveEntry, limits: ZIPPreflightLimits) throws {
        if entry.isEncrypted {
            throw ZIPPreflightFailure.encryptedEntry(name: entry.name)
        }
        if entry.isSymbolicLink {
            throw ZIPPreflightFailure.symbolicLink(name: entry.name)
        }
        guard isSafeArchivePath(entry.name) else {
            throw ZIPPreflightFailure.unsafePath(name: entry.name)
        }
        if entry.uncompressedBytes > limits.maxEntryUncompressedBytes {
            throw ZIPPreflightFailure.entryTooLarge(name: entry.name, bytes: entry.uncompressedBytes)
        }
        // 存储方式（method 0）没有压缩，比值为 1，不参与比值判断。
        if entry.compressionMethod != 0,
           entry.uncompressedBytes >= limits.ratioSampleFloor,
           entry.compressedBytes > 0 {
            let ratio = Double(entry.uncompressedBytes) / Double(entry.compressedBytes)
            if ratio > limits.maxEntryCompressionRatio {
                throw ZIPPreflightFailure.suspiciousCompression(name: entry.name, ratio: ratio)
            }
        }
    }

    /// 归档内路径的安全判定。
    ///
    /// 与 `EPUBPath.isSafeRelativePath` 同一套规则（container.xml 的
    /// `full-path` 走那里，zip 条目走这里）——两处外部输入同样危险，
    /// 判定不能有两种口径。
    static func isSafeArchivePath(_ rawName: String) -> Bool {
        EPUBPath.isSafeRelativePath(rawName)
    }

    // MARK: EOCD / 中央目录定位

    private struct CentralDirectoryLocation {
        let offset: UInt64
        let size: UInt64
        let entryCount: Int
        /// EOCD 记录的绝对偏移，ZIP64 需要用它向前找 locator。
        let eocdOffset: UInt64
    }

    private static func fileSize(of handle: FileHandle) throws -> UInt64 {
        do {
            return try handle.seekToEnd()
        } catch {
            throw ZIPPreflightFailure.unreadable(error.localizedDescription)
        }
    }

    private static func locateCentralDirectory(
        handle: FileHandle,
        fileSize: UInt64,
        limits: ZIPPreflightLimits
    ) throws -> CentralDirectoryLocation {
        // EOCD 最多 22 字节 + 65535 字节注释
        let tailLength = Int(min(fileSize, 66_000))
        let tailStart = fileSize - UInt64(tailLength)

        let tail: Data
        do {
            try handle.seek(toOffset: tailStart)
            tail = try handle.read(upToCount: tailLength) ?? Data()
        } catch {
            throw ZIPPreflightFailure.unreadable(error.localizedDescription)
        }
        guard tail.count == tailLength else { throw ZIPPreflightFailure.malformed("归档尾部读取不完整") }

        let signature: [UInt8] = [0x50, 0x4B, 0x05, 0x06]   // PK\x05\x06
        var eocdIndex: Int?
        var index = tail.count - 22
        while index >= 0 {
            if tail[index] == signature[0],
               tail[index + 1] == signature[1],
               tail[index + 2] == signature[2],
               tail[index + 3] == signature[3] {
                let commentLength = Int(readUInt16(tail, index + 20))
                if index + 22 + commentLength <= tail.count {
                    eocdIndex = index
                    break
                }
            }
            index -= 1
        }
        guard let eocd = eocdIndex else { throw ZIPPreflightFailure.notAZIP }

        let eocdOffset = tailStart + UInt64(eocd)
        var entryCount = Int(readUInt16(tail, eocd + 10))
        var cdSize = UInt64(readUInt32(tail, eocd + 12))
        var cdOffset = UInt64(readUInt32(tail, eocd + 16))

        let needsZIP64 = entryCount == 0xFFFF
            || cdSize == 0xFFFF_FFFF
            || cdOffset == 0xFFFF_FFFF

        if needsZIP64 {
            do {
                let zip64 = try readZIP64EndRecord(handle: handle, eocdOffset: eocdOffset)
                entryCount = zip64.entryCount
                cdSize = zip64.size
                cdOffset = zip64.offset
            } catch {
                // 65535 条又找不到 ZIP64 记录：无论结构是否损坏，条目数都已经
                // 远超上限。报「体积/条目超限」比报「文件损坏」更贴近事实，
                // 用户该做的动作也一样（换一个正常版本）。
                if entryCount == 0xFFFF {
                    throw ZIPPreflightFailure.tooManyEntries(
                        limit: limits.maxEntries, actual: 0xFFFF
                    )
                }
                throw error
            }
        }

        guard entryCount <= limits.maxEntries else {
            throw ZIPPreflightFailure.tooManyEntries(limit: limits.maxEntries, actual: entryCount)
        }
        guard cdSize <= limits.maxCentralDirectoryBytes else {
            throw ZIPPreflightFailure.malformed("中央目录异常膨胀（\(cdSize) 字节）")
        }
        guard cdOffset <= fileSize, cdSize <= fileSize - cdOffset else {
            throw ZIPPreflightFailure.malformed("中央目录偏移越界")
        }

        return CentralDirectoryLocation(
            offset: cdOffset,
            size: cdSize,
            entryCount: entryCount,
            eocdOffset: eocdOffset
        )
    }

    /// ZIP64：EOCD 前面 20 字节是 locator，里面指向 ZIP64 EOCD 记录。
    private static func readZIP64EndRecord(
        handle: FileHandle,
        eocdOffset: UInt64
    ) throws -> (entryCount: Int, size: UInt64, offset: UInt64) {
        guard eocdOffset >= 20 else { throw ZIPPreflightFailure.malformed("缺少 ZIP64 定位记录") }

        let locator: Data
        do {
            try handle.seek(toOffset: eocdOffset - 20)
            locator = try handle.read(upToCount: 20) ?? Data()
        } catch {
            throw ZIPPreflightFailure.unreadable(error.localizedDescription)
        }
        guard locator.count == 20, readUInt32(locator, 0) == 0x0706_4B50 else {
            throw ZIPPreflightFailure.malformed("ZIP64 定位签名缺失")
        }

        let recordOffset = readUInt64(locator, 8)
        let record: Data
        do {
            try handle.seek(toOffset: recordOffset)
            record = try handle.read(upToCount: 56) ?? Data()
        } catch {
            throw ZIPPreflightFailure.unreadable(error.localizedDescription)
        }
        guard record.count >= 56, readUInt32(record, 0) == 0x0606_4B50 else {
            throw ZIPPreflightFailure.malformed("ZIP64 结束记录缺失")
        }

        let count = readUInt64(record, 32)
        guard count <= UInt64(Int.max) else { throw ZIPPreflightFailure.malformed("ZIP64 条目数溢出") }
        return (Int(count), readUInt64(record, 40), readUInt64(record, 48))
    }

    // MARK: 中央目录遍历

    private static func readEntries(
        handle: FileHandle,
        directory: CentralDirectoryLocation,
        limits: ZIPPreflightLimits
    ) throws -> [ZIPArchiveEntry] {
        let data: Data
        do {
            try handle.seek(toOffset: directory.offset)
            data = try handle.read(upToCount: Int(directory.size)) ?? Data()
        } catch {
            throw ZIPPreflightFailure.unreadable(error.localizedDescription)
        }
        guard data.count == Int(directory.size) else {
            throw ZIPPreflightFailure.malformed("中央目录读取不完整")
        }

        var entries: [ZIPArchiveEntry] = []
        entries.reserveCapacity(min(directory.entryCount, limits.maxEntries))

        var cursor = 0
        while cursor + 46 <= data.count {
            guard readUInt32(data, cursor) == 0x0201_4B50 else {
                throw ZIPPreflightFailure.malformed("中央目录条目签名错误")
            }
            let versionMadeBy = readUInt16(data, cursor + 4)
            let flags = readUInt16(data, cursor + 8)
            let method = readUInt16(data, cursor + 10)
            var compressed = UInt64(readUInt32(data, cursor + 20))
            var uncompressed = UInt64(readUInt32(data, cursor + 24))
            let nameLength = Int(readUInt16(data, cursor + 28))
            let extraLength = Int(readUInt16(data, cursor + 30))
            let commentLength = Int(readUInt16(data, cursor + 32))
            let externalAttributes = readUInt32(data, cursor + 38)

            let headerEnd = cursor + 46
            guard headerEnd + nameLength + extraLength + commentLength <= data.count else {
                throw ZIPPreflightFailure.malformed("中央目录条目越界")
            }

            let nameData = data.subdata(in: headerEnd..<(headerEnd + nameLength))
            let name = String(data: nameData, encoding: .utf8)
                ?? String(decoding: nameData, as: UTF8.self)

            // ZIP64 扩展字段：只有被标成 0xFFFFFFFF 的字段才出现在里面，顺序固定。
            if uncompressed == 0xFFFF_FFFF || compressed == 0xFFFF_FFFF {
                let extraStart = headerEnd + nameLength
                let extra = data.subdata(in: extraStart..<(extraStart + extraLength))
                var extraCursor = 0
                while extraCursor + 4 <= extra.count {
                    let tag = readUInt16(extra, extraCursor)
                    let size = Int(readUInt16(extra, extraCursor + 2))
                    let bodyStart = extraCursor + 4
                    guard bodyStart + size <= extra.count else { break }
                    if tag == 0x0001 {
                        var fieldCursor = bodyStart
                        if uncompressed == 0xFFFF_FFFF, fieldCursor + 8 <= bodyStart + size {
                            uncompressed = readUInt64(extra, fieldCursor)
                            fieldCursor += 8
                        }
                        if compressed == 0xFFFF_FFFF, fieldCursor + 8 <= bodyStart + size {
                            compressed = readUInt64(extra, fieldCursor)
                            fieldCursor += 8
                        }
                        break
                    }
                    extraCursor = bodyStart + size
                }
            }

            entries.append(
                ZIPArchiveEntry(
                    name: name,
                    compressedBytes: compressed,
                    uncompressedBytes: uncompressed,
                    flags: flags,
                    compressionMethod: method,
                    externalAttributes: externalAttributes,
                    versionMadeBy: versionMadeBy
                )
            )

            cursor = headerEnd + nameLength + extraLength + commentLength
        }

        guard entries.count == directory.entryCount else {
            throw ZIPPreflightFailure.malformed(
                "中央目录条目数不一致（声明 \(directory.entryCount)，实读 \(entries.count)）"
            )
        }
        return entries
    }

    // MARK: 小端读取

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readUInt64(_ data: Data, _ offset: Int) -> UInt64 {
        UInt64(readUInt32(data, offset)) | (UInt64(readUInt32(data, offset + 4)) << 32)
    }

    private static func saturatingAdd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? UInt64.max : sum
    }
}
