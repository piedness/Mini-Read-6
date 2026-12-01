//
//  ReaderAccessibilityText.swift
//  TheNewVellium
//
//  自绘正文 → VoiceOver 可聚焦段落。纯逻辑，不依赖视图层级。
//  （2026-11-30 随 P0-2 正文 VoiceOver 新增。）
//
//  为什么要单独一层：
//  - `TextRenderView` 用 `NSLayoutManager.drawGlyphs` 自绘，正文对 UIKit 的
//    无障碍树是"一块空白"。要让读屏用户按段落听书，必须自己产出
//    `UIAccessibilityElement` 与焦点框；
//  - 切段落、裁到本页、折叠空白、过滤饰纹、把焦点框从标注区域里让开——
//    这些规则可以脱离视图验证（`record-evidence/p02` 的 harness 就是这么做的），
//    放进 `draw(_:)` 或视图回调里就只能靠肉眼；
//  - 规则一旦散落在视图里，翻页/旋转/换字号这些"重建视图"的路径迟早会各走一套。
//
//  几何口径：所有 rect 都是**版心坐标系**（原点 = 正文区域左上角，与
//  `ChapterLayout.lineRects` / `TextRenderView` 的 bounds 完全一致），
//  可直接写进 `accessibilityFrameInContainerSpace`。
//
//  阅读顺序：调用方按 `paragraphs` 的顺序建元素，段落再按 range 升序，
//  因而与纸面从上到下、从左到右的视觉顺序一致。
//

internal import UIKit

// MARK: - 可聚焦段落

/// 一个页面上可见的段落（或一张图片）。
struct ReaderAccessibleParagraph: Equatable {

    /// 本页可见的字符范围（已裁到页面范围内，去掉段尾换行）。
    let range: NSRange

    /// VoiceOver 朗读文本。已折叠空白、已过滤纯饰纹。
    let label: String

    /// 段落语义（标题 / 引用 / 列表 / 图片 / 正文）。
    let role: ReaderTextRole

    /// 焦点框碎片：逐行给出，并已扣除标注覆盖的区域。
    let frames: [CGRect]

    /// 合并后的焦点框（比整段外接矩形小，不会框住半页白）。
    var frame: CGRect? {
        guard let first = frames.first else { return nil }
        return frames.dropFirst().reduce(first) { $0.union($1) }
    }
}

// MARK: - 构建

nonisolated enum ReaderAccessibilityText {

    /// 焦点碎片的最小可用边长。小于这个尺寸的残片对 VoiceOver 触摸探索没有意义。
    static let minimumFrameEdge: CGFloat = 8

    /// 把一页正文切成若干可聚焦段落。
    ///
    /// - Parameters:
    ///   - storage: 整章富文本（`ChapterLayout.textStorage`）。段落语义属性挂在这里。
    ///   - pageRange: 本页在整章里的字符范围（`ChapterLayout.characterRange(forPage:)`）。
    ///   - excludeRects: 需要让开的区域（标注高亮的逐行矩形）。段落焦点框会从这些
    ///     区域里退开，让标注元素仍然可点、可聚焦；整段都被盖住时回退为原框，
    ///     宁可重叠也不让正文消失。
    ///   - rectsForRange: 段落 → 逐行矩形。由调用方提供，保证与绘制同一份几何。
    static func paragraphs(
        storage: NSAttributedString,
        pageRange: NSRange,
        excludeRects: [CGRect] = [],
        rectsForRange: (NSRange) -> [CGRect]
    ) -> [ReaderAccessibleParagraph] {
        let length = storage.length
        guard pageRange.location >= 0,
              pageRange.length > 0,
              NSMaxRange(pageRange) <= length
        else { return [] }

        let text = storage.string as NSString
        let pageEnd = NSMaxRange(pageRange)
        var result: [ReaderAccessibleParagraph] = []
        var cursor = pageRange.location

        while cursor < pageEnd {
            // `paragraphRange` 会给到整段（可能跨页）。跨页段落在两页各出现一次，
            // 各自只朗读本页看得见的那部分——读屏顺序才与翻页顺序一致。
            let paragraph = text.paragraphRange(for: NSRange(location: cursor, length: 0))
            let nextCursor = max(NSMaxRange(paragraph), cursor + 1)

            guard let visible = visibleContentRange(
                in: text,
                paragraph: paragraph,
                pageRange: pageRange
            ) else {
                cursor = nextCursor
                continue
            }

            let role = ReaderTextSemantics.role(in: storage, at: visible.location)
            let isAttachment = ReaderTextSemantics.isAttachment(in: storage, at: visible.location)
            let rects = rectsForRange(visible)

            if !rects.isEmpty {
                if isAttachment {
                    // 图片：报"图片 + alt"，不朗读附件占位符 U+FFFC。
                    let description = ReaderTextSemantics.imageDescription(
                        in: storage,
                        at: visible.location
                    )
                    result.append(
                        ReaderAccessibleParagraph(
                            range: visible,
                            label: description.map { "图片：\($0)" } ?? "插图",
                            role: .image,
                            frames: rects
                        )
                    )
                } else {
                    let label = normalizedLabel(text.substring(with: visible))
                    if !label.isEmpty, !isDecorative(label) {
                        var frames = rects.compactMap {
                            largestRemainder(of: $0, excluding: excludeRects)
                        }
                        // 整段都被标注盖住：重叠也要让正文可读，不能让段落"消失"。
                        if frames.isEmpty { frames = rects }
                        // 多行段落再收紧一次：逐行残片的**并集**会把中间那行被挖走的
                        // 区域重新框回来（外接矩形没法是凹的）。对并集再扣一次，
                        // 焦点就会落在真正的空白旁，而不是压在标注上。
                        if frames.count > 1,
                           let union = unionRect(frames),
                           let tightened = largestRemainder(of: union, excluding: excludeRects) {
                            frames = [tightened]
                        }
                        result.append(
                            ReaderAccessibleParagraph(
                                range: visible,
                                label: label,
                                role: role,
                                frames: frames
                            )
                        )
                    }
                }
            }

            cursor = nextCursor
        }

        return result
    }

    // MARK: - 段落裁剪

    /// 段落 ∩ 本页 的可见内容范围；只有空白/换行时返回 nil。
    private static func visibleContentRange(
        in text: NSString,
        paragraph: NSRange,
        pageRange: NSRange
    ) -> NSRange? {
        let intersection = NSIntersectionRange(paragraph, pageRange)
        guard intersection.length > 0 else { return nil }

        var range = intersection
        // 段尾换行不是可朗读内容：留着会让焦点框多出一行空白，
        // 也会让 label 末尾多一个空格。
        while range.length > 0 {
            let last = text.character(at: NSMaxRange(range) - 1)
            if last == 0x0A || last == 0x0D || last == 0x2028 || last == 0x2029 {
                range.length -= 1
            } else {
                break
            }
        }
        guard range.length > 0 else { return nil }
        return range
    }

    // MARK: - 朗读文本

    /// 折叠空白并去掉全角空格。
    ///
    /// 不截断：段落多长就朗读多长（读屏用户可以随时暂停）。
    /// 这与书签预览的 90 字截断是两种用途，不要复用。
    static func normalizedLabel(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\u{2028}", with: " ")
            .replacingOccurrences(of: "\u{2029}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// 纯饰纹段落（分隔线 `·  ·  ·`、纯破折号）不值得朗读。
    ///
    /// 只在这些字符**全部**出现时才判定：任何文字/数字在场都保留。
    private static let decorativeCharacters: Set<Character> = [
        "·", "•", "∙", "⋅", "＊", "*", "—", "–", " ",
    ]

    static func isDecorative(_ label: String) -> Bool {
        guard !label.isEmpty else { return true }
        return label.allSatisfy { decorativeCharacters.contains($0) }
    }

    // MARK: - 焦点框避让

    /// 从一行矩形里扣掉标注区域，返回**剩余部分中最大的一块**。
    ///
    /// 为什么取最大块而不是保留全部碎片：一个 `UIAccessibilityElement` 只有一个
    /// `accessibilityFrame`，多块碎片也只能用一个框；取最大的那块能让触摸探索
    /// 落在这一行"读得到、没被标注盖住"的位置，标注元素自己保留自己的框。
    ///
    /// - Returns: nil 表示这一行完全被标注覆盖。调用方对"整段全被覆盖"
    ///   有回退策略（见 `paragraphs`）。
    static func largestRemainder(of rect: CGRect, excluding holes: [CGRect]) -> CGRect? {
        guard !rect.isEmpty else { return nil }

        var pieces: [CGRect] = [rect]
        for hole in holes where !hole.isEmpty && hole.intersects(rect) {
            var next: [CGRect] = []
            for piece in pieces {
                next.append(contentsOf: subtracting(piece, hole))
            }
            pieces = next
            if pieces.isEmpty { return nil }
        }

        return pieces
            .filter { $0.width >= minimumFrameEdge && $0.height >= minimumFrameEdge }
            .max { $0.width * $0.height < $1.width * $1.height }
    }

    /// 多行残片的外接矩形。
    static func unionRect(_ rects: [CGRect]) -> CGRect? {
        guard let first = rects.first else { return nil }
        return rects.dropFirst().reduce(first) { $0.union($1) }
    }

    /// `rect - hole` 的矩形分解（最多四块：上、下、左、右）。
    static func subtracting(_ rect: CGRect, _ hole: CGRect) -> [CGRect] {
        let overlap = rect.intersection(hole)
        guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { return [rect] }

        var pieces: [CGRect] = []

        if overlap.minY > rect.minY {
            pieces.append(CGRect(
                x: rect.minX,
                y: rect.minY,
                width: rect.width,
                height: overlap.minY - rect.minY
            ))
        }
        if overlap.maxY < rect.maxY {
            pieces.append(CGRect(
                x: rect.minX,
                y: overlap.maxY,
                width: rect.width,
                height: rect.maxY - overlap.maxY
            ))
        }

        // 横向只在被挖掉的那条横带内切，纵向整高已经被上/下两块占过。
        if overlap.minX > rect.minX {
            pieces.append(CGRect(
                x: rect.minX,
                y: overlap.minY,
                width: overlap.minX - rect.minX,
                height: overlap.height
            ))
        }
        if overlap.maxX < rect.maxX {
            pieces.append(CGRect(
                x: overlap.maxX,
                y: overlap.minY,
                width: rect.maxX - overlap.maxX,
                height: overlap.height
            ))
        }

        return pieces
    }
}
