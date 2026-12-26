//
//  AnnotationEditorView.swift
//  TheNewVellium
//
//  笔记编辑器：新建与编辑共用一份表单。
//
//  设计取向：
//  - 原文在上、输入在下——读者先确认"标的是哪一段"，再写想法；
//  - 只负责笔记文本：颜色与样式在选区菜单 / 默认设置里已经定好，这里不再重复给入口；
//  - 全屏只有一处"块"：原文用标注色铺底（与纸面上的高亮是同一件事），笔记直接落在
//    底色上，不再套第二张卡片——两张等重的卡片会把"写"这件事挤成配角；
//  - 半屏只用来"看一眼已有笔记"，一落笔就升到全屏：半屏 + 键盘会把输入区压到两三行；
//  - 取消不写库，完成才提交；有未保存改动时取消要先问一句（下滑关闭已被禁用，
//    取消是唯一的退出口，"确认"这件事只能由它承担）；新建时自动聚焦键盘。
//

import SwiftUI

struct AnnotationEditorView: View {

    let draft: AnnotationDraft
    var onSave: (AnnotationDraft) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var note: String
    @FocusState private var noteFocused: Bool

    /// sheet 当前档位。新建直接给全屏（键盘马上就来），编辑已有笔记先停在半屏。
    @State private var detent: PresentationDetent
    @State private var isConfirmingDiscard = false

    init(
        draft: AnnotationDraft,
        onSave: @escaping (AnnotationDraft) -> Void
    ) {
        self.draft = draft
        self.onSave = onSave
        _note = State(initialValue: draft.note)
        _detent = State(initialValue: draft.autoFocus ? .large : .medium)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                quoteCard
                noteEditor
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(draft.isNew ? "添加笔记" : "编辑笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { requestCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { save() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        // 有未保存的改动时不允许下滑关闭：笔记是读者手写的，误触丢内容
        // 比"必须点一下取消"更糟。取消 / 完成仍在导航栏里。
        .interactiveDismissDisabled(hasUnsavedChanges)
        .alert("放弃这条笔记的修改？", isPresented: $isConfirmingDiscard) {
            Button("放弃修改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        } message: {
            Text("取消后，刚才写下的内容不会保留。")
        }
        // 从半屏点进输入框时升到全屏：半屏扣掉键盘，输入区只剩两三行，
        // 读者会以为"没地方写了"。升上去之后不再回落，避免来回跳。
        .onChange(of: noteFocused) { _, isFocused in
            guard isFocused, detent != .large else { return }
            detent = .large
        }
        .task {
            guard draft.autoFocus else { return }
            // 等 sheet 的上滑转场落定再聚焦，否则键盘会和转场抢同一段动画。
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            noteFocused = true
        }
    }

    // MARK: - 原文

    /// 原文块：用标注色铺底，和纸面上的高亮是同一件事。
    ///
    /// 不再画左侧色条：整块底色已经把"这条标注是什么颜色"说完了，
    /// 再加一条竖线只是把同一句话说两遍，还把文字挤窄 15pt。
    private var quoteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(quoteText)
                .font(.system(.callout, design: .serif))
                .foregroundStyle(.primary)
                .lineSpacing(4)
                .lineLimit(5)
                .fixedSize(horizontal: false, vertical: true)

            if !chapterTitleText.isEmpty {
                Text(chapterTitleText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(draft.color.color.opacity(Self.quoteTintOpacity))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(quoteAccessibilityLabel)
    }

    /// 原文块的底色浓度。
    ///
    /// 标注色本身是给"字下面一条底色"用的，直接铺满一整块会盖过正文；
    /// 压到 0.22 之后它退成一块淡色的纸，原文仍然是这一屏最黑的东西。
    /// 浓度不跟 `AppSettings.highlightOpacity` 走：那是**书页**的绘制参数，
    /// 这一屏是系统界面，两边各调各的才互不牵连。
    private static let quoteTintOpacity: Double = 0.22

    private var chapterTitleText: String {
        draft.chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 原文快照为空时（书被重新导入、重锚定失败的历史标注）与 `AnnotationRow`
    /// 用同一句占位：读者该知道"这里原本标过一段，只是原文变了"，
    /// 而不是看到一块空色块怀疑自己点错了。
    private var quoteText: String {
        let trimmed = draft.quote.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "（原文已变化）" : trimmed
    }

    private var quoteAccessibilityLabel: String {
        chapterTitleText.isEmpty
            ? "原文：\(quoteText)"
            : "原文：\(quoteText)。出自\(chapterTitleText)"
    }

    // MARK: - 笔记输入

    /// 笔记输入：直接落在分组底色上，撑满原文块下方的剩余高度，内容变长时在自身内滚动。
    ///
    /// 占位文字与输入文字共用同一套字体与行距，光标落点才和占位对齐。
    private var noteEditor: some View {
        ZStack(alignment: .topLeading) {
            if note.isEmpty {
                Text("写下你的想法…")
                    .font(.body)
                    .lineSpacing(4)
                    .foregroundStyle(.secondary.opacity(0.55))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            TextEditor(text: $note)
                .font(.body)
                .lineSpacing(4)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .focused($noteFocused)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("笔记内容")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - 提交与放弃

    /// 两侧都去掉首尾空白再比：只在末尾多敲了一个空格时，
    /// 不该弹出一句"要放弃修改吗"——保存时那些空白本来就会被丢掉。
    private var hasUnsavedChanges: Bool {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
            != draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func requestCancel() {
        guard hasUnsavedChanges else {
            dismiss()
            return
        }
        isConfirmingDiscard = true
    }

    private func save() {
        var updated = draft
        updated.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // 颜色 / 样式保持草稿原值（来自选区菜单或默认设置），这里只提交笔记文本。
        onSave(updated)
        dismiss()
    }
}
