//
//  ReaderTextAlignment.swift
//  Mini Read
//
//  正文对齐方式的单一真相源：持久化字符串 → NSTextAlignment。
//
//  为什么现在才接通：`AppSettings.textAlignment` 从加入 schema 起就没有
//  任何读取方——设置页没有控件、排版固定两端对齐。P1-1 把它接到
//  `PaginationConfig` 与「文字排版」页，同时进入分页摘要：换对齐方式
//  会让整章重排，缓存 key 随之改变。
//
//  作用范围刻意只覆盖**正文段与引用**：标题保持左对齐（多级标题居中会
//  破坏层级感），版权页 / 前置页继续按自身惯例（CJK 居中、西文左对齐）。
//

internal import UIKit

/// 正文对齐方式。`rawValue` 与 `AppSettings.textAlignment` 一一对应。
nonisolated enum ReaderTextAlignment: String, CaseIterable, Identifiable, Sendable {

    /// 两端对齐（默认；中文正文的常规排法）。
    case justified

    /// 左对齐。
    case left

    /// 居中。
    case center

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .justified: return "两端对齐"
        case .left:      return "左对齐"
        case .center:    return "居中"
        }
    }

    var nsTextAlignment: NSTextAlignment {
        switch self {
        case .justified: return .justified
        case .left:      return .left
        case .center:    return .center
        }
    }

    /// 把持久化值解析成枚举。
    ///
    /// 无法识别的值（旧版本遗留、外部导入的配置文件）一律回退到两端对齐：
    /// 那是本字段接通之前全 App 的实际表现，回退不会让老用户观感跳变。
    static func resolve(_ raw: String) -> ReaderTextAlignment {
        ReaderTextAlignment(rawValue: raw) ?? .justified
    }
}
