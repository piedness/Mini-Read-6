//
//  HTMLMarkdown.swift
//  Mini Read
//
//  把 GitHub 发布说明的 HTML（`releases.atom` 的 `<content type="html">`）
//  转成 Markdown，交给现有的 `RemoteMarkdownView` 渲染。
//
//  为什么要有这一层：更新日志改走 Atom 订阅源（不占 REST API 的 60 次/小时配额），
//  但 Atom 只给渲染后的 HTML。这里用 Kanna 解析 HTML，再按块级结构输出
//  `MarkdownBlock` 支持的那套语法：标题、段落、无序 / 有序列表、引用、代码块、分隔线，
//  行内保留链接、粗体、斜体、行内代码。
//
//  只追求「够读」：不认识的标签按行内透传，图片忽略，表格退化成按行文本。
//

import Foundation
import Kanna

nonisolated enum HTMLMarkdown {

    /// 转换失败或结果为空时返回 `nil`（调用方按「没有更新说明」处理）。
    static func convert(_ html: String) -> String? {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let document = try? HTML(html: trimmed, encoding: .utf8) else { return nil }
        guard let body = document.body else { return nil }

        let markdown = normalize(renderChildren(of: body))
        return markdown.isEmpty ? nil : markdown
    }

    // MARK: - 节点渲染

    private static func renderChildren(of element: Kanna.XMLElement) -> String {
        renderNodes(element)
    }

    /// 遍历 `child::node()` 才能拿到文本节点——Kanna 的 `children` 只返回元素节点。
    private static func renderNodes(_ element: Kanna.XMLElement) -> String {
        var output = ""
        for node in childNodes(of: element) {
            output += render(node)
        }
        return output
    }

    /// XPath `child::node()` 的结果：元素节点与文本节点按文档顺序排列。
    private static func childNodes(of element: Kanna.XMLElement) -> [Kanna.XMLElement] {
        guard case .NodeSet(let nodes) = element.xpath("child::node()") else { return [] }
        return Array(nodes)
    }

    private static func render(_ node: Kanna.XMLElement) -> String {
        // libxml2 给文本 / 注释节点也起了名字（"text" / "comment" / "cdata-section"），
        // 不能只靠 tagName 是否为 nil 判断。
        let rawTag = node.tagName?.lowercased()
        if rawTag == nil || rawTag == "text" || rawTag == "#text" || rawTag == "cdata-section" {
            return inlineText(node.text ?? "")
        }
        if rawTag == "comment" { return "" }
        guard let tag = rawTag else { return "" }

        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(tag.dropFirst()) ?? 2
            let text = normalizeInline(renderNodes(node))
            guard !text.isEmpty else { return "" }
            return "\n\n" + String(repeating: "#", count: max(1, min(level, 6))) + " " + text + "\n\n"

        case "p":
            let text = normalizeInline(renderNodes(node))
            guard !text.isEmpty else { return "" }
            return "\n\n" + text + "\n\n"

        case "ul":
            return renderList(node, ordered: false, depth: 0)
        case "ol":
            return renderList(node, ordered: true, depth: 0)

        case "blockquote":
            let text = normalizeInline(renderNodes(node))
            guard !text.isEmpty else { return "" }
            return "\n\n> " + text + "\n\n"

        case "pre":
            let code = (node.text ?? "").trimmingCharacters(in: .newlines)
            guard !code.isEmpty else { return "" }
            return "\n\n```\n" + code + "\n```\n\n"

        case "hr":
            return "\n\n---\n\n"

        case "br":
            return "\n"

        case "strong", "b":
            let text = normalizeInline(renderNodes(node))
            return text.isEmpty ? "" : "**\(text)**"

        case "em", "i":
            let text = normalizeInline(renderNodes(node))
            return text.isEmpty ? "" : "*\(text)*"

        case "code", "tt":
            let text = node.text ?? ""
            return text.isEmpty ? "" : "`\(text)`"

        case "a":
            let text = normalizeInline(renderNodes(node))
            let href = (node["href"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return "" }
            guard !href.isEmpty, href.hasPrefix("http") else { return text }
            return "[\(text)](\(href))"

        case "img":
            return ""

        case "tr":
            return "\n" + normalizeInline(renderNodes(node)) + "\n"

        case "td", "th":
            let text = normalizeInline(renderNodes(node))
            return text.isEmpty ? "" : text + " "

        default:
            // div / details / summary / span / table 等：透传子节点
            return renderNodes(node)
        }
    }

    private static func renderList(_ element: Kanna.XMLElement, ordered: Bool, depth: Int) -> String {
        var output = "\n"
        var index = 1
        let indent = String(repeating: "  ", count: depth)

        for item in element.children where item.tagName?.lowercased() == "li" {
            var inline = ""
            var nested = ""
            for node in childNodes(of: item) {
                if let tag = node.tagName?.lowercased(), tag == "ul" || tag == "ol" {
                    nested += renderList(node, ordered: tag == "ol", depth: depth + 1)
                } else {
                    inline += render(node)
                }
            }

            let text = normalizeInline(inline)
            let marker = ordered ? "\(index). " : "- "
            index += 1
            if !text.isEmpty {
                output += indent + marker + text + "\n"
            }
            output += nested
        }
        return output + "\n"
    }

    // MARK: - 文本规整

    /// 文本节点：把 HTML 里的换行、制表符与连续空白压成单个空格。
    private static func inlineText(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// 行内内容：压掉块级拼接带来的换行与多余空格。
    private static func normalizeInline(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// 整篇收尾：去掉行尾空白，连续空行压成一行，首尾去空。
    private static func normalize(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
