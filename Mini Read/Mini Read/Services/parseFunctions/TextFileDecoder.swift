//
//  TextFileDecoder.swift
//  Mini Read
//
//  EPUB 文本文件的编码嗅探与解码（2026-11-30，P0-5）。
//
//  为什么需要它：EPUB 是 XML 家族，规范要求 XML 声明里写清编码，UTF-16 是
//  完全合规的。但工程里所有解析入口此前都硬编码 `encoding: .utf8`——
//  一本 UTF-16 的书 container.xml 直接读成 nil，导入报「不是有效的 EPUB」，
//  用户看到的是一本完好的书被拒。反过来，读不出来时旧代码还会退回
//  `String(contentsOf:usedEncoding:)` 把 XML 猜成 MacRoman，产出乱码正文。
//
//  现在的口径：
//  1. BOM 优先（UTF-8 / UTF-16LE / UTF-16BE / UTF-32LE / UTF-32BE）；
//  2. 无 BOM 时看 XML 声明 `encoding="..."`，其次 HTML `<meta charset>`；
//  3. 都没有才用启发式（UTF-8 合法性 → UTF-16 交错零字节）；
//  4. `.strict`（元数据文件）判定不了就返回 nil，由调用方转成
//     「XML 编码错误」；`.lenient`（正文）最后退化为 UTF-8 容错解码，
//     宁可有个别替换字符，也不要整章打不开。
//
//  一个容易踩的坑：解码成 Swift String 之后再交给 libxml2，数据已经是 UTF-8，
//  但文件里的声明还写着 `encoding="utf-16"`。libxml2 会按声明再解一次，
//  结果是解析失败或乱码。所以解码后要把声明/meta 的编码改写成 utf-8
//  （`normalizedForParser`）——只改编码名，不动其它字节。
//

import Foundation
import CoreFoundation

// MARK: - 解码结果

/// 一次文本解码的产物。
nonisolated struct DecodedText: Sendable {
    /// 判断依据。只用于诊断日志，不参与业务逻辑。
    enum Basis: String, Sendable {
        case bom
        case xmlDeclaration
        case htmlMeta
        case heuristics
        case utf8Fallback
        case lossyFallback
    }

    let text: String
    let encoding: String.Encoding
    let basis: Basis

    /// 是否已经把声明里的编码改写成了 utf-8（非 UTF-8 源才需要）。
    var isNormalized: Bool { encoding != .utf8 && encoding != .ascii }
}

// MARK: - 解码器

/// 纯函数编码嗅探。无状态、不碰磁盘（`read` 除外），可安全在后台队列调用。
nonisolated enum TextFileDecoder {

    /// 判定严格程度。
    enum Mode: Sendable {
        /// 元数据（container.xml / OPF / NCX）：判定不了就返回 nil。
        case strict
        /// 正文：判定不了退化为 UTF-8 容错解码，不把整章判死。
        case lenient
    }

    /// 声明 / meta 只可能出现在文件开头；扫描窗口取 4KB 足够，
    /// 也避免为一本大书把整份正文字符串再复制一遍。
    private static let scanWindow = 4096

    // MARK: 入口

    /// 从磁盘读并解码。文件读不出来（不存在 / 无权限）返回 nil。
    static func read(at url: URL, mode: Mode = .strict) -> DecodedText? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return decode(data, mode: mode)
    }

    /// 解码一段字节。
    static func decode(_ data: Data, mode: Mode = .strict) -> DecodedText? {
        guard !data.isEmpty else {
            // 空文件在严格模式下算「判定不了」：XML 至少要有个根元素。
            return mode == .lenient ? DecodedText(text: "", encoding: .utf8, basis: .utf8Fallback) : nil
        }

        // 1. BOM
        if let bom = detectBOM(data) {
            guard let text = String(data: data.dropFirst(bom.length), encoding: bom.encoding) else {
                return mode == .lenient ? lossy(data, basis: .lossyFallback) : nil
            }
            return finish(text: text, encoding: bom.encoding, basis: .bom, mode: mode)
        }

        // 2. 无 BOM 的 UTF-16：先按「零字节交错」判字节序，再用它读声明。
        //
        //    顺序不能反。UTF-16LE 的 `<?xml` 是 3C 00 3F 00，这在 UTF-8 里
        //    也是合法字节（NUL 是合法码位），所以「UTF-8 能解」不能作为
        //    「就是 UTF-8」的证据——那样一本 UTF-16 书会被解成一串带 NUL 的乱码。
        //    XML 规范 Appendix F 的字节序嗅探也是同一个思路。
        let byteOrderProbe = detectUTF16ByNullPattern(data)
        let header = byteOrderProbe.flatMap { decodeHeader(data, as: $0) }
            ?? String(decoding: data.prefix(scanWindow), as: UTF8.self)

        // 3. XML 声明（声明优先于字节序探测：声明是作者写下的契约）
        if let name = declaredXMLEncoding(in: header) {
            guard let encoding = resolve(name) else {
                // 声明了一个我们（和 libxml2）都不认识的编码：不要猜。
                return mode == .lenient ? lossy(data, basis: .lossyFallback) : nil
            }
            guard let text = decode(data, as: encoding) else {
                return mode == .lenient ? lossy(data, basis: .lossyFallback) : nil
            }
            return finish(text: text, encoding: encoding, basis: .xmlDeclaration, mode: mode)
        }

        // 4. HTML meta charset
        if let name = declaredHTMLCharset(in: header) {
            if let encoding = resolve(name), let text = decode(data, as: encoding) {
                return finish(text: text, encoding: encoding, basis: .htmlMeta, mode: mode)
            }
            // meta 声明不可信（改过编码的老书很常见）：继续走启发式。
        }

        // 5. 无声明：字节序探测优先，其次 UTF-8
        if let probe = byteOrderProbe, let text = String(data: data, encoding: probe) {
            return finish(text: text, encoding: probe, basis: .heuristics, mode: mode)
        }
        if let text = String(data: data, encoding: .utf8) {
            return finish(text: text, encoding: .utf8, basis: .utf8Fallback, mode: mode)
        }

        return mode == .lenient ? lossy(data, basis: .lossyFallback) : nil
    }

    /// 只解开头一段用于找声明。截断在多字节边界上时退一步再试。
    private static func decodeHeader(_ data: Data, as encoding: String.Encoding) -> String? {
        let prefix = data.prefix(scanWindow * 2)      // UTF-16 每字符 2 字节
        if let text = String(data: prefix, encoding: encoding) { return text }
        let aligned = prefix.dropLast(prefix.count % 2)
        return String(data: aligned, encoding: encoding)
    }

    // MARK: BOM

    private struct BOM {
        let length: Int
        let encoding: String.Encoding
    }

    private static func detectBOM(_ data: Data) -> BOM? {
        let bytes = [UInt8](data.prefix(4))
        if bytes.count >= 4 {
            if bytes[0] == 0xFF, bytes[1] == 0xFE, bytes[2] == 0x00, bytes[3] == 0x00 {
                return BOM(length: 4, encoding: .utf32LittleEndian)
            }
            if bytes[0] == 0x00, bytes[1] == 0x00, bytes[2] == 0xFE, bytes[3] == 0xFF {
                return BOM(length: 4, encoding: .utf32BigEndian)
            }
        }
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            return BOM(length: 3, encoding: .utf8)
        }
        if bytes.count >= 2 {
            if bytes[0] == 0xFF, bytes[1] == 0xFE {
                return BOM(length: 2, encoding: .utf16LittleEndian)
            }
            if bytes[0] == 0xFE, bytes[1] == 0xFF {
                return BOM(length: 2, encoding: .utf16BigEndian)
            }
        }
        return nil
    }

    // MARK: 声明解析

    /// `<?xml version="1.0" encoding="UTF-16"?>`
    private static func declaredXMLEncoding(in header: String) -> String? {
        guard let declRange = header.range(of: "<?xml", options: .caseInsensitive) else { return nil }
        // 声明之外（正文里的字符串）不参与，避免把注释里的 encoding= 当真。
        let tail = header[declRange.lowerBound...]
        guard let end = tail.range(of: "?>") else { return nil }
        let decl = tail[..<end.lowerBound]
        guard let name = firstAttributeValue(named: "encoding", in: String(decl)) else { return nil }
        return name
    }

    /// `<meta charset="utf-16">` 与 `<meta http-equiv=... content="text/html; charset=utf-16">`
    private static func declaredHTMLCharset(in header: String) -> String? {
        var searchRange = header.startIndex..<header.endIndex
        while let metaRange = header.range(of: "<meta", options: .caseInsensitive, range: searchRange) {
            guard let tagEnd = header.range(of: ">", range: metaRange.upperBound..<header.endIndex) else { break }
            let tag = String(header[metaRange.lowerBound..<tagEnd.lowerBound])
            if let name = firstAttributeValue(named: "charset", in: tag) {
                return name
            }
            if let content = firstAttributeValue(named: "content", in: tag),
               let name = charsetToken(in: content) {
                return name
            }
            searchRange = tagEnd.upperBound..<header.endIndex
        }
        return nil
    }

    /// 从 `text/html; charset=gbk` 这类 content 值里取编码名。
    private static func charsetToken(in content: String) -> String? {
        guard let range = content.range(of: "charset", options: .caseInsensitive) else { return nil }
        var rest = Substring(content[range.upperBound...])
        rest = rest.drop(while: { $0 == "=" || $0.isWhitespace })
        let name = rest.prefix(while: { $0.isLetter || $0.isNumber || "-_.".contains($0) })
        return name.isEmpty ? nil : String(name)
    }

    /// 取标签里某个属性的值，兼容 `x="v"` / `x='v'` / `x=v`。
    private static func firstAttributeValue(named name: String, in tag: String) -> String? {
        var searchRange = tag.startIndex..<tag.endIndex
        while let found = tag.range(of: name, options: .caseInsensitive, range: searchRange) {
            // 必须是一个独立属性名：前一个字符是空白或标签边界。
            let before = found.lowerBound == tag.startIndex ? nil : tag[tag.index(before: found.lowerBound)]
            let after = found.upperBound == tag.endIndex ? nil : tag[found.upperBound]
            let isBoundaryBefore = before == nil || before!.isWhitespace || before! == "<"
            let isBoundaryAfter = after == nil || after!.isWhitespace || after! == "="
            if !(isBoundaryBefore && isBoundaryAfter) {
                searchRange = found.upperBound..<tag.endIndex
                continue
            }
            var rest = Substring(tag[found.upperBound...])
            rest = rest.drop(while: { $0 == "=" || $0.isWhitespace })
            guard let quote = rest.first, quote == "\"" || quote == "'" else {
                let bare = rest.prefix(while: { !$0.isWhitespace && $0 != ">" && $0 != "/" })
                return bare.isEmpty ? nil : String(bare)
            }
            rest = rest.dropFirst()
            guard let close = rest.firstIndex(of: quote) else { return nil }
            let value = String(rest[..<close])
            return value.isEmpty ? nil : value
        }
        return nil
    }

    // MARK: 编码解析

    /// IANA 名 → `String.Encoding`。`utf-16` 没有 BOM 时按字节序特征决定，
    /// 拿不准就按规范默认的大端。
    private static func resolve(_ rawName: String) -> String.Encoding? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return nil }

        switch name {
        case "utf-8", "utf8", "unicode-1-1-utf-8":
            return .utf8
        case "us-ascii", "ascii":
            return .ascii
        case "utf-16", "utf16", "unicode":
            return .utf16
        case "utf-16le", "utf16le":
            return .utf16LittleEndian
        case "utf-16be", "utf16be":
            return .utf16BigEndian
        default:
            break
        }

        let cfName = name as CFString
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(cfName)
        guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }

    /// 按指定编码解码。`.utf16` 需要 BOM 才能定字节序，没有就用零字节特征补。
    private static func decode(_ data: Data, as encoding: String.Encoding) -> String? {
        if encoding == .utf16 {
            if let guess = detectUTF16ByNullPattern(data) {
                return String(data: data, encoding: guess)
            }
            // 规范：无 BOM 的 UTF-16 XML 必须是大端。
            return String(data: data, encoding: .utf16BigEndian)
        }
        return String(data: data, encoding: encoding)
    }

    /// 零字节交错：XML/HTML 一定以 `<`（0x3C）之类 ASCII 开头，
    /// UTF-16 下必然出现「一个字节是 0」的规律。
    private static func detectUTF16ByNullPattern(_ data: Data) -> String.Encoding? {
        let sample = data.prefix(64)
        guard sample.count >= 4 else { return nil }
        let bytes = [UInt8](sample)

        var zeroAtOdd = 0   // 偏移 1、3、5… 是 0 → 小端
        var zeroAtEven = 0  // 偏移 0、2、4… 是 0 → 大端
        for (index, byte) in bytes.enumerated() where byte == 0 {
            if index % 2 == 0 { zeroAtEven += 1 } else { zeroAtOdd += 1 }
        }
        let half = bytes.count / 2
        if zeroAtOdd > half / 2, zeroAtEven == 0 { return .utf16LittleEndian }
        if zeroAtEven > half / 2, zeroAtOdd == 0 { return .utf16BigEndian }
        return nil
    }

    /// 容错兜底：UTF-8 非法字节变成替换字符。
    private static func lossy(_ data: Data, basis: DecodedText.Basis) -> DecodedText {
        DecodedText(text: String(decoding: data, as: UTF8.self), encoding: .utf8, basis: basis)
    }

    // MARK: 收尾

    private static func finish(
        text: String,
        encoding: String.Encoding,
        basis: DecodedText.Basis,
        mode: Mode
    ) -> DecodedText? {
        // 严格模式：空文本意味着这份 XML 没有任何可用信息，交给调用方报错。
        if mode == .strict, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        // 已经解成 String 的文本再交给 libxml2 时是 UTF-8 字节，
        // 声明里的旧编码必须同步改写，否则会被二次解码。
        let normalized = (encoding == .utf8 || encoding == .ascii)
            ? text
            : normalizeDeclaredEncoding(in: text)
        return DecodedText(text: normalized, encoding: encoding, basis: basis)
    }

    /// 把开头 4KB 内的 `encoding="…"` / `<meta charset=…>` 改写成 utf-8。
    ///
    /// 只动声明的**值**，其它字节原样保留：`<?xml ... standalone="yes"?>` 里的
    /// 其它属性必须一个不少，否则 libxml2 会直接判文档非法。
    /// 改写只发生在 `<?xml …?>` 与 `<meta …>` 标签内部，正文里恰好出现的
    /// `charset=x` 字样不会被误改。
    static func normalizeDeclaredEncoding(in text: String) -> String {
        let headEnd = text.index(text.startIndex, offsetBy: scanWindow, limitedBy: text.endIndex)
            ?? text.endIndex
        var result = String(text[text.startIndex..<headEnd])
        let tail = String(text[headEnd...])

        // 1. XML 声明：只改一次，且只改引号内的值。
        if let declRange = result.range(of: "<?xml", options: .caseInsensitive),
           let declEnd = result.range(of: "?>", range: declRange.lowerBound..<result.endIndex) {
            let decl = String(result[declRange.lowerBound..<declEnd.lowerBound])
            if let replaced = replacingAttributeValue(named: "encoding", with: "utf-8", in: decl),
               replaced != decl {
                result.replaceSubrange(declRange.lowerBound..<declEnd.lowerBound, with: replaced)
            }
        }

        // 2. HTML meta：逐个标签处理，改完立刻重扫（标签内的索引会失效）。
        //    已改过的标签不会再匹配，因此不会无限循环。
        result = rewriteMetaCharsets(in: result)
        return result + tail
    }

    private static func rewriteMetaCharsets(in text: String) -> String {
        var result = text
        var searchStart = result.startIndex

        while let metaRange = result.range(of: "<meta", options: .caseInsensitive,
                                           range: searchStart..<result.endIndex) {
            guard let tagEnd = result.range(of: ">", range: metaRange.upperBound..<result.endIndex) else {
                break
            }
            let tag = String(result[metaRange.lowerBound..<tagEnd.lowerBound])
            if let replaced = replacingCharsetValue(in: tag), replaced != tag {
                result.replaceSubrange(metaRange.lowerBound..<tagEnd.lowerBound, with: replaced)
                searchStart = result.startIndex
            } else {
                searchStart = tagEnd.upperBound
            }
        }
        return result
    }

    /// 在单个 `<meta …>` 标签里把 `charset=…` 的值换成 utf-8。
    /// 没有 charset 属性 / 已经是 utf-8 时返回 nil。
    private static func replacingCharsetValue(in tag: String) -> String? {
        var searchStart = tag.startIndex
        while let found = tag.range(of: "charset", options: .caseInsensitive,
                                    range: searchStart..<tag.endIndex) {
            let before = found.lowerBound == tag.startIndex ? nil : tag[tag.index(before: found.lowerBound)]
            let isBoundary = before == nil || before!.isWhitespace || before! == ";"
                || before! == "\"" || before! == "'"
            guard isBoundary else {
                searchStart = found.upperBound
                continue
            }
            var cursor = found.upperBound
            while cursor < tag.endIndex, tag[cursor] == " " { cursor = tag.index(after: cursor) }
            guard cursor < tag.endIndex, tag[cursor] == "=" else {
                searchStart = found.upperBound
                continue
            }
            cursor = tag.index(after: cursor)
            while cursor < tag.endIndex, tag[cursor] == " " { cursor = tag.index(after: cursor) }
            guard cursor < tag.endIndex else { return nil }

            let valueStart: String.Index
            var valueEnd: String.Index
            if tag[cursor] == "\"" || tag[cursor] == "'" {
                let quote = tag[cursor]
                valueStart = tag.index(after: cursor)
                guard let close = tag[valueStart...].firstIndex(of: quote) else { return nil }
                valueEnd = close
            } else {
                valueStart = cursor
                valueEnd = cursor
                while valueEnd < tag.endIndex, !tag[valueEnd].isWhitespace, tag[valueEnd] != ">" {
                    valueEnd = tag.index(after: valueEnd)
                }
            }
            guard tag[valueStart..<valueEnd].lowercased() != "utf-8" else { return nil }
            var copy = tag
            copy.replaceSubrange(valueStart..<valueEnd, with: "utf-8")
            return copy
        }
        return nil
    }

    /// 在标签/声明文本里替换某个属性的值，保持引号风格。
    private static func replacingAttributeValue(named name: String, with value: String, in tag: String) -> String? {
        var searchRange = tag.startIndex..<tag.endIndex
        while let found = tag.range(of: name, options: .caseInsensitive, range: searchRange) {
            let before = found.lowerBound == tag.startIndex ? nil : tag[tag.index(before: found.lowerBound)]
            let isBoundaryBefore = before == nil || before!.isWhitespace || before! == "<"
            if !isBoundaryBefore {
                searchRange = found.upperBound..<tag.endIndex
                continue
            }
            var rest = Substring(tag[found.upperBound...])
            rest = rest.drop(while: { $0 == "=" || $0.isWhitespace })
            guard let quote = rest.first, quote == "\"" || quote == "'" else { return nil }
            rest = rest.dropFirst()                     // 跳过开引号
            guard let close = rest.firstIndex(of: quote),
                  let valueStart = rest.startIndex.samePosition(in: tag),
                  let valueEnd = close.samePosition(in: tag) else { return nil }
            var copy = tag
            copy.replaceSubrange(valueStart..<valueEnd, with: value)
            return copy
        }
        return nil
    }
}
