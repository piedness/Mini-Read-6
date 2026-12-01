//
//  OPFDocument.swift
//  Bookbinder
//
//  Created by Stone Zhang on 4/21/19.
//  Copyright © 2019 Stone Zhang. All rights reserved.
//
//  2026-11-30（P0-5）：同 container.xml，编码交给 `TextFileDecoder` 嗅探；
//  失败原因显式化，导入层可区分「XML 编码错误」与「元数据不完整」。
//

import Kanna
import Foundation

// https://www.w3.org/Submission/2017/SUBM-epub-packages-20170125/
// https://www.w3.org/Submission/2017/SUBM-epub-packages-20170125/#sec-package-def
// http://www.idpf.org/epub/301/spec/epub-publications.html#sec-guide-elem



public struct OPFDocument {

    public let uniqueIdentifierID: String
    public let metadata: OPFMetadata
    public let manifest: OPFManifest
    public let spine: OPFSpine



    public let document: Kanna.XMLDocument

    /// 解析失败的精确原因。
    public enum LoadFailure: Error, Sendable, Equatable {
        case unreadable
        case encodingUndetermined
        case structureInvalid
    }

    public init(strict url: URL) throws {
        guard let decoded = TextFileDecoder.read(at: url, mode: .strict) else {
            if FileManager.default.fileExists(atPath: url.path) {
                throw LoadFailure.encodingUndetermined
            }
            throw LoadFailure.unreadable
        }

        guard let doc = try? Kanna.XML(xml: decoded.text, encoding: .utf8) else {
            throw LoadFailure.structureInvalid
        }

        guard let package = doc.at_xpath("/opf:package", namespaces: XPath.opf.namespace) else {
            throw LoadFailure.structureInvalid
        }
        // `unique-identifier` 规范要求必填，但它只服务于 `uniqueID` / `releaseID`
        // 这两个当前无人消费的属性。为它整本拒绝解析，代价太大。
        let uid = package["unique-identifier"] ?? ""

        guard let metadata = OPFMetadata(package: package) else { throw LoadFailure.structureInvalid }
        guard let manifest = OPFManifest(package: package) else { throw LoadFailure.structureInvalid }
        guard let spine = OPFSpine(package: package) else { throw LoadFailure.structureInvalid }

        uniqueIdentifierID = uid
        self.metadata = metadata
        self.manifest = manifest
        self.spine = spine
        self.document = doc
    }

    init?(url: URL) {
        guard let parsed = try? OPFDocument(strict: url) else { return nil }
        self = parsed
    }
}
