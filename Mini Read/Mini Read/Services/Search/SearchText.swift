//
//  SearchText.swift
//  Mini Read
//
//  正文搜索的文本归一化与「折叠坐标 → 原文坐标」映射。
//
//  为什么需要一层归一化：中文电子书里最常见的两类"明明有却搜不到"——
//  1. 全角/半角标点不一致（`你好，世界` vs `你好,世界`）；
//  2. 关键词中间被标点或空白隔开（`你好世界` 对不上 `你好，世界`）。
//  这里把查询词与正文**同规则**折叠成「只保留文字与符号」的串：空白与标点
//  丢弃、大小写折叠，命中后再把折叠坐标映射回原文 UTF-16 偏移。
//
//  设计约束：
//  - 只丢"分隔性"标点与空白。**不能一刀切丢全部 Po 字符**：
//    `#`、`%`、`&` 在 Unicode 里也是标点，但它们是词的一部分——
//    `C++`、`#1`、`50%` 这类关键词必须原样可搜（见 `isIgnored`）。
//  - 折叠必须逐「组合字符」进行，映射回原文时不能把 emoji / 组合音标劈开。
//  - 纯函数、只依赖 Foundation：可脱离 UIKit 单独验证。
//

import Foundation

// MARK: - 折叠结果

/// 一段文本折叠后的形态，以及每个折叠字符在原文里的落点。
///
/// `origins` / `lengths` 与 `text` 的 UTF-16 单元一一对应：第 i 个折叠单元
/// 来自原文 `[origins[i], origins[i] + lengths[i])`。命中区间只要两端都落在
/// 折叠单元边界上，就能反解出一段合法的原文区间。
struct FoldedSearchText {

    let text: String
    let origins: [Int]
    let lengths: [Int]

    var isEmpty: Bool { text.isEmpty }

    /// 折叠坐标 → 原文坐标。
    ///
    /// 越界返回 nil：调用方据此丢弃这次命中，而不是拿一个错位去指正文。
    func originalRange(for foldedRange: NSRange) -> NSRange? {
        guard foldedRange.length > 0,
              foldedRange.location >= 0,
              NSMaxRange(foldedRange) <= origins.count
        else { return nil }

        let start = origins[foldedRange.location]
        let last = NSMaxRange(foldedRange) - 1
        let end = origins[last] + lengths[last]
        guard end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }
}

// MARK: - 归一化

enum SearchText {

    /// 查询词的长度上限（按字符数）。
    ///
    /// 正文搜索是逐块的子串匹配，超长查询既没有实际意义，还会让
    /// `range(of:)` 在每个块上白跑一遍。截断比拒绝更友好。
    static let maxQueryLength = 120

    /// 折叠时丢弃的字符：空白、换行，以及"分隔性"标点。
    ///
    /// **不能一刀切丢全部标点**：`#`、`%`、`&` 在 Unicode 里属于 Po（标点），
    /// 但它们是词的一部分——把 `#1`、`50%` 折成 `1`、`50` 会让这些查询
    /// 命中一大片无关内容。ASCII 侧只保留"可以出现在词里"的符号，
    /// 逗号/句号/引号/括号/连字符仍然丢弃。
    ///
    /// 非 ASCII 侧（中日韩标点、弯引号、破折号、省略号……）一律丢弃：
    /// 中文书里"你好，世界"与"你好世界"应该互相搜得到。
    private static let keptASCIISymbols: Set<Unicode.Scalar> = [
        "#", "%", "&", "@", "$", "_", "+", "=", "/", "\\", "*", "~", "^", "|", "<", ">"
    ]

    /// 排版噪声：零宽字符与软连字。
    private static let zeroWidthScalars: Set<Unicode.Scalar> = [
        "\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}", "\u{00AD}"
    ]

    /// 全角 ASCII（U+FF01…U+FF5E）折成半角，U+3000 视为空格。
    ///
    /// 不折的话，`＃1` 与 `#1` 是两条不同的字符串，而读者眼里它们是同一件事。
    private static func asciiFolded(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        let value = scalar.value
        if value == 0x3000 { return " " }
        if value >= 0xFF01, value <= 0xFF5E {
            return Unicode.Scalar(value - 0xFEE0) ?? scalar
        }
        return scalar
    }

    private static func isIgnored(_ scalar: Unicode.Scalar) -> Bool {
        if zeroWidthScalars.contains(scalar) { return true }
        if CharacterSet.whitespacesAndNewlines.contains(scalar) { return true }

        if scalar.value < 0x80 {
            // ASCII 文字与数字一律保留
            if scalar.properties.isAlphabetic { return false }
            if scalar.value >= 0x30, scalar.value <= 0x39 { return false }
            // 其余 ASCII：只有"词内符号"保留，分隔性标点丢弃
            return !keptASCIISymbols.contains(scalar)
        }

        // 非 ASCII：只丢标点，保留文字与货币/数学等符号
        return CharacterSet.punctuationCharacters.contains(scalar)
    }

    /// 查询词归一化：折叠 + 截断。返回空串表示"没有可搜的内容"
    /// （只输入了标点/空白），调用方按无结果处理，不要拿空串去匹配。
    static func needle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let clamped = trimmed.count > maxQueryLength
            ? String(trimmed.prefix(maxQueryLength))
            : trimmed
        return fold(clamped).text
    }

    /// 文本折叠：丢弃空白与标点、小写化，并记录每个保留字符的原文落点。
    static func fold(_ source: String) -> FoldedSearchText {
        guard !source.isEmpty else {
            return FoldedSearchText(text: "", origins: [], lengths: [])
        }

        var units: [UInt16] = []
        var origins: [Int] = []
        var lengths: [Int] = []
        units.reserveCapacity(source.utf16.count)
        origins.reserveCapacity(source.utf16.count)
        lengths.reserveCapacity(source.utf16.count)

        let text = source as NSString
        var cursor = 0
        while cursor < text.length {
            let pieceRange = text.rangeOfComposedCharacterSequence(at: cursor)
            cursor = NSMaxRange(pieceRange)
            guard pieceRange.length > 0 else { break }

            let piece = text.substring(with: pieceRange)
            for rawScalar in piece.unicodeScalars {
                let scalar = asciiFolded(rawScalar)
                guard !isIgnored(scalar) else { continue }
                let lowered = String(scalar).lowercased()
                for unit in lowered.utf16 {
                    units.append(unit)
                    origins.append(pieceRange.location)
                    lengths.append(pieceRange.length)
                }
            }
        }

        return FoldedSearchText(
            text: String(decoding: units, as: UTF16.self),
            origins: origins,
            lengths: lengths
        )
    }

    /// 在一段已折叠的文本里找出全部命中（折叠坐标）。
    ///
    /// - Parameter limit: 单块最多返回多少处。一个高频字（"的"）在一段里
    ///   可能出现十几次，逐块限流后整章结果才有可读性。
    static func foldedMatches(
        of needle: String,
        in folded: FoldedSearchText,
        limit: Int
    ) -> [NSRange] {
        guard !needle.isEmpty, limit > 0, !folded.isEmpty else { return [] }

        let haystack = folded.text as NSString
        let needleLength = (needle as NSString).length
        guard needleLength > 0, needleLength <= haystack.length else { return [] }

        var matches: [NSRange] = []
        var cursor = 0
        while cursor + needleLength <= haystack.length, matches.count < limit {
            let found = haystack.range(
                of: needle,
                options: [.literal],
                range: NSRange(location: cursor, length: haystack.length - cursor)
            )
            guard found.location != NSNotFound else { break }
            matches.append(found)
            // 前进一个字符而不是一个词长：`aa` 在 `aaa` 里应命中两处。
            cursor = found.location + 1
        }
        return matches
    }

    // MARK: - 上下文摘要

    /// 把命中位置前后的一小段原文折成单行，并给出命中在新串里的范围。
    ///
    /// 折叠规则与搜索结果展示一致：空白（含换行）折成单个空格。
    /// 命中区间原样保留，不因为折叠而错位——列表里的高亮就是靠它。
    static func context(
        in text: NSString,
        match: NSRange,
        leading: Int = 36,
        trailing: Int = 48
    ) -> (text: String, highlight: NSRange)? {
        guard text.length > 0, match.length > 0,
              match.location >= 0, NSMaxRange(match) <= text.length
        else { return nil }

        let lower = max(0, match.location - leading)
        let upper = min(text.length, NSMaxRange(match) + trailing)
        let window = NSRange(location: lower, length: upper - lower)

        var out = ""
        var highlightStart: Int?
        var highlight: NSRange?

        var cursor = window.location
        while cursor < NSMaxRange(window) {
            let pieceRange = text.rangeOfComposedCharacterSequence(at: cursor)
            cursor = NSMaxRange(pieceRange)
            guard pieceRange.length > 0 else { break }

            let piece = text.substring(with: pieceRange)
            let isWhitespace = piece.unicodeScalars.allSatisfy {
                CharacterSet.whitespacesAndNewlines.contains($0)
            }
            if isWhitespace {
                // 连续空白（含段内换行）折成一个空格；开头不留空白。
                if !out.isEmpty, !out.hasSuffix(" ") { out += " " }
                continue
            }

            if pieceRange.location == match.location {
                highlightStart = out.utf16.count
            }
            out += piece
            if highlight == nil,
               let start = highlightStart,
               NSMaxRange(pieceRange) >= NSMaxRange(match) {
                highlight = NSRange(location: start, length: out.utf16.count - start)
            }
        }

        guard let highlight, highlight.length > 0 else { return nil }

        var result = out
        var adjusted = highlight
        if lower > 0 {
            result = "…" + result
            adjusted.location += 1
        }
        if upper < text.length {
            result += "…"
        }
        return (result, adjusted)
    }
}
