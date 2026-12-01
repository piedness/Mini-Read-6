//
//  EPUBUnzipGuard.swift
//  Mini Read
//
//  解压期的边界复查（2026-11-30，P0-5）。
//
//  `ZIPPreflight` 在解压前读中央目录做了一遍校验，但那只是「声明的元数据」。
//  畸形包可以在这两处之间做手脚：中央目录写小、本地头写大，或者干脆用
//  ZIP64 之外的扩展字段把真实体积藏在别处。ZipArchive 的 delegate 在**每个
//  条目真正落盘之前**回调一次 `unz_file_info`（见 SSZipArchive.m 的解压循环），
//  这里按同一套限额复查，一旦越界就返回 false 中止整包，
//  由调用方删掉 staging——不会出现「先写满磁盘再报错」。
//
//  注：delegate 回调线程是解压队列（后台），因此整个类必须是 nonisolated；
//  它不持有任何 UI 状态，只累计计数与失败原因。
//

import Foundation
import ZipArchive

/// 解压期的限额复查器。非线程安全，仅供单次解压独占使用。
nonisolated final class EPUBUnzipGuard: NSObject, SSZipArchiveDelegate {

    private let limits: ZIPPreflightLimits
    private var totalUncompressed: UInt64 = 0
    private var totalCompressed: UInt64 = 0
    private var fileCount = 0
    private(set) var rejection: ZIPPreflightFailure?

    init(limits: ZIPPreflightLimits = .epub) {
        self.limits = limits
        super.init()
    }

    /// 返回 false 会让 SSZipArchive 立即结束解压（unzipFile 返回 NO）。
    func zipArchiveShouldUnzipFile(
        at fileIndex: Int,
        totalFiles: Int,
        archivePath: String,
        fileInfo: unz_file_info
    ) -> Bool {
        if rejection != nil { return false }

        if totalFiles > limits.maxEntries {
            rejection = .tooManyEntries(limit: limits.maxEntries, actual: totalFiles)
            return false
        }

        let entry = ZIPArchiveEntry(
            // delegate 不给条目名，只能按序号标识。真正的路径校验在预检里做。
            name: "第 \(fileIndex + 1) 个条目",
            compressedBytes: UInt64(fileInfo.compressed_size),
            uncompressedBytes: UInt64(fileInfo.uncompressed_size),
            flags: fileInfo.flag,
            compressionMethod: fileInfo.compression_method,
            externalAttributes: fileInfo.external_fa,
            versionMadeBy: fileInfo.version
        )

        do {
            try ZIPPreflight.validate(entry: entry, limits: limits)
        } catch let failure as ZIPPreflightFailure {
            rejection = failure
            return false
        } catch {
            rejection = .malformed(error.localizedDescription)
            return false
        }

        totalUncompressed += entry.uncompressedBytes
        totalCompressed += entry.compressedBytes
        fileCount += 1

        if totalUncompressed > limits.maxTotalUncompressedBytes {
            rejection = .archiveTooLarge(bytes: totalUncompressed)
            return false
        }
        if totalUncompressed >= limits.ratioSampleFloor,
           totalCompressed > 0,
           Double(totalUncompressed) / Double(totalCompressed) > limits.maxTotalCompressionRatio {
            rejection = .suspiciousCompression(
                name: "（整包）",
                ratio: Double(totalUncompressed) / Double(totalCompressed)
            )
            return false
        }
        return true
    }
}
