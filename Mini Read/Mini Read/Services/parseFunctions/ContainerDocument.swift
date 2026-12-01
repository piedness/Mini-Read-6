//
//  ContainerDocument.swift
//  Bookbinder
//
//  Created by Stone Zhang on 5/1/19.
//  Copyright © 2019 Stone Zhang. All rights reserved.
//
//  2026-11-30（P0-5）：编码不再硬编码 UTF-8 —— 走 `TextFileDecoder` 嗅探
//  BOM / XML 声明，UTF-16 的合规 EPUB 才能打开。解析失败分三类返回，
//  导入层据此区分「编码错误」与「不是 EPUB」。
//

import Kanna
import Foundation

public struct ContainerDocument {
    public let opfPath: String

    public let document: Kanna.XMLDocument

    /// 解析失败的精确原因。导入层用它给出不同的用户提示。
    public enum LoadFailure: Error, Sendable, Equatable {
        /// 文件不存在 / 读不了
        case unreadable
        /// 编码判定不了（声明了未知编码，或字节既非 UTF-8 也非 UTF-16）
        case encodingUndetermined
        /// 能读，但不是 container.xml 该有的结构
        case structureInvalid
        /// rootfile 的 full-path 是绝对路径 / 含 `..`：拒绝
        case opfPathUnsafe(String)
    }

    public init(strict xmlurl: URL) throws {
        guard let decoded = TextFileDecoder.read(at: xmlurl, mode: .strict) else {
            // 区分「读不到」与「读到了但编码判定不了」：前者连 Data 都拿不到。
            if FileManager.default.fileExists(atPath: xmlurl.path) {
                throw LoadFailure.encodingUndetermined
            }
            throw LoadFailure.unreadable
        }

        guard let doc = try? Kanna.XML(xml: decoded.text, encoding: .utf8) else {
            throw LoadFailure.structureInvalid
        }

        let xpath = "//container:rootfile[@full-path]/@full-path"
        guard let rawPath = doc.at_xpath(xpath, namespaces: XPath.container.namespace)?.text else {
            throw LoadFailure.structureInvalid
        }
        let path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { throw LoadFailure.structureInvalid }
        // container.xml 指向归档根之外的路径 = 恶意包；不能拿去拼磁盘路径。
        guard EPUBPath.isSafeRelativePath(path) else { throw LoadFailure.opfPathUnsafe(path) }

        self.document = doc
        self.opfPath = path
    }

    init?(xmlurl: URL) {
        guard let parsed = try? ContainerDocument(strict: xmlurl) else { return nil }
        self = parsed
    }
}
