//
//  ReaderTextSemantics.swift
//  TheNewVellium
//
//  排版产物的**段落语义**：这个块是标题、引用、列表项还是图片。
//  （2026-11-30 随 P0-2 正文 VoiceOver 新增。）
//
//  为什么语义要跟着富文本走：
//  - 无障碍层要给标题打 `.header`、给图片报替代描述，但它只拿得到
//    `ChapterLayout.textStorage`——块结构（`ChapterBlock`）早就留在解析侧了；
//  - 磁盘分页缓存只存整章富文本，不存块数组。把语义写成富文本属性，
//    缓存命中时语义天然还在，不需要第二份并行数据、也不会与正文漂移；
//  - 反过来若在无障碍层按"字号比正文大"去猜标题，字体/字重一变就可能误判，
//    而且图片附件根本猜不出 alt。
//
//  属性值是 String（`ReaderTextRole.rawValue`），与富文本一起被 NSKeyedArchiver
//  归档，跨进程稳定。旧缓存没有这些属性 → 角色为 `.body`、图片退化为「插图」，
//  不会崩；`ChapterTypography.contentSchemaVersion` 升到 v5 后旧缓存本就不再命中，
//  这里只是解档层的防御。
//

import Foundation
internal import UIKit

// MARK: - 角色

/// 一个段落块在正文里的语义角色。
nonisolated enum ReaderTextRole: String, Sendable {

    /// 普通正文段（默认）。**不写进富文本属性**——绝大多数块都是它，
    /// 每个段落都存一遍只会让归档体变大。
    case body
    case heading1
    case heading2
    case heading3
    case heading4
    case quote
    case listItem
    case image

    /// `ChapterTypography` 的标题级别 → 角色。
    static func heading(level: Int) -> ReaderTextRole {
        switch level {
        case 1:  return .heading1
        case 2:  return .heading2
        case 3:  return .heading3
        default: return .heading4
        }
    }

    /// 是否为标题（VoiceOver 的 `.header` 语义）。
    var isHeading: Bool {
        switch self {
        case .heading1, .heading2, .heading3, .heading4: return true
        default: return false
        }
    }

    /// 标题层级（1...4）；非标题为 nil。
    var headingLevel: Int? {
        switch self {
        case .heading1: return 1
        case .heading2: return 2
        case .heading3: return 3
        case .heading4: return 4
        default:        return nil
        }
    }
}

// MARK: - 富文本属性

extension NSAttributedString.Key {

    /// 段落角色（`ReaderTextRole.rawValue`）。只写在非正文块的首字符起的整段上。
    ///
    /// `nonisolated`：这两个键要被非隔离的段落切分/无障碍构建器读取，
    /// 键本身是不可变 Sendable 常量，没有隔离的必要。
    nonisolated static let readerTextRole = NSAttributedString.Key("MiniRead.reader.textRole")

    /// 图片替代描述（`<img alt>`）。只写在图片附件字符上。
    nonisolated static let readerImageDescription = NSAttributedString.Key("MiniRead.reader.imageDescription")
}

// MARK: - 读取

nonisolated enum ReaderTextSemantics {

    /// 某个字符位置所属段落的角色。没有标记 = 正文。
    static func role(in storage: NSAttributedString, at index: Int) -> ReaderTextRole {
        guard index >= 0, index < storage.length else { return .body }
        guard let raw = storage.attribute(
            .readerTextRole,
            at: index,
            effectiveRange: nil
        ) as? String else { return .body }
        return ReaderTextRole(rawValue: raw) ?? .body
    }

    /// 图片替代描述（`<img alt>`）。空串按"没有描述"处理。
    static func imageDescription(in storage: NSAttributedString, at index: Int) -> String? {
        guard index >= 0, index < storage.length else { return nil }
        guard let raw = storage.attribute(
            .readerImageDescription,
            at: index,
            effectiveRange: nil
        ) as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 这个字符是不是图片附件（`NSTextAttachment`）。
    static func isAttachment(in storage: NSAttributedString, at index: Int) -> Bool {
        guard index >= 0, index < storage.length else { return false }
        return storage.attribute(.attachment, at: index, effectiveRange: nil) != nil
    }
}
