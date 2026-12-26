//
//  ReaderSearchSheet.swift
//  Mini Read
//
//  正文搜索的全部 UI——输入框、清空、四态（初始 / 搜索中 / 无结果 / 有结果）、
//  结果列表、上下文命中高亮、上一处 / 下一处、索引进度、关闭——收在**一张 sheet** 里。
//
//  职责边界（P1-5）：
//  - 本文件只做呈现与输入收集；搜索状态机在 `ContentsPanelViewModel`
//    （防抖、四态、选中项、跳转意图），索引与临时高亮在阅读器侧
//    （`ReaderSearchHost` / `ChapterLayout.searchHighlight`）。
//  - 不在这里重搜、不缓存索引、不持久化任何命中——命中是会话态。
//
//  呈现方式：`BookContent` 用 `.sheet` 挂载（iPad / iPhone 同一口径），
//  关闭时由 `BookContent` 调 `endSearch()` 清理高亮与关键词。
//

import SwiftUI

struct ReaderSearchSheet: View {

    @ObservedObject var viewModel: ContentsPanelViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 输入框自动聚焦。延迟到 sheet 转场静默后再弹键盘：
    /// 转场与键盘动画抢同一段主线程时，sheet 会掉帧。
    @FocusState private var isFieldFocused: Bool

    private var queryBinding: Binding<String> {
        Binding(
            get: { viewModel.searchQuery },
            set: { viewModel.updateSearchQuery($0) }
        )
    }

    private var trimmedQuery: String {
        viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        // 与 `AnnotationEditorView` 同一骨架：NavigationStack + 分组背景 +
        // inline 标题 + 导航栏承载取消/完成。搜索框留在导航栏下方，
        // 因为它需要跟着键盘走，不适合放进 toolbar。
        NavigationStack {
            VStack(spacing: 0) {
                searchFieldRow
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 12)

                contentBody

                if viewModel.searchState == .results {
                    Divider()
                    resultActionBar
                }
            }
            // 背景挂在 NavigationStack 内部：导航栏保留自己的材质，
            // 下面整片内容（含四态与结果列表）统一落到分组底色上。
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .accessibilityLabel("关闭搜索")
                        .accessibilityHint("返回阅读")
                }
            }
            .onAppear {
                viewModel.beginSearch()
                // 等 sheet 转场静默（约 0.25s）再弹键盘，避免转场掉帧。
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    isFieldFocused = true
                }
            }
        }
    }

    // MARK: - 输入行

    /// 只剩输入与清空：「关闭」已上移到导航栏的取消位，
    /// 同一个 sheet 里不留两个关闭入口。
    private var searchFieldRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("在本书中搜索", text: queryBinding)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($isFieldFocused)
                .submitLabel(.search)
                .onSubmit { viewModel.searchImmediately() }
                .autocorrectionDisabled()
                .accessibilityLabel("在本书中搜索")
                .accessibilityHint("输入关键词，搜索这本书的正文")

            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.updateSearchQuery("")
                    isFieldFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        // 分组底色上给输入框一个「单元格」底：搜索框是单行控件，
        // 需要一个边界告诉读者"这里能打字"；笔记编辑器不套这层卡片，
        // 因为它整片都是输入区。
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - 内容四态

    @ViewBuilder
    private var contentBody: some View {
        switch viewModel.searchState {
        case .idle:
            emptyState
        case .searching where viewModel.searchResults.isEmpty:
            searchingState
        case .searching:
            // 关键词微调 / 索引补全期间保留上一批结果，列表不闪空。
            resultsList
        case .noResults:
            noResultsState
        case .results:
            resultsList
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
        }
    }

    private var searchingState: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView()
            Text("正在搜索…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if viewModel.searchProgress.isIndexing {
                Text(indexingText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var noResultsState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "text.magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("没有找到「\(trimmedQuery)」")
                .font(.headline)
            Text("换个更短的片段试试，或检查是否有错别字。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 结果列表

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.searchResults) { hit in
                        resultRow(hit)
                            .id(hit.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            // 键盘占着半屏时，下滑结果列表即可收起键盘，多看到几条命中。
            .scrollDismissesKeyboard(.interactively)
            // 上一处 / 下一处切换后，把选中项滚进可视区。
            .onChange(of: viewModel.selectedSearchHitID) { _, selected in
                guard let selected else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(selected, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func resultRow(_ hit: ChapterSearchHit) -> some View {
        let isSelected = viewModel.selectedSearchHitID == hit.id

        Button {
            viewModel.jump(to: hit)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(hit.displayChapterTitle)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("第 \(hit.displayPageNumber) 页")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                Text(contextAttributed(hit))
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(3)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.16)
                            : Color(uiColor: .secondarySystemGroupedBackground)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : .clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        // VoiceOver：一行读完整条命中（章 / 页 / 上下文），而不是拆成三个元素。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(hit.displayChapterTitle)，第 \(hit.displayPageNumber) 页，\(hit.context)")
        .accessibilityHint("跳转到命中位置")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// 上下文摘要 + 命中词视觉区分（暖黄底）。
    ///
    /// 用 `Range(NSRange, in: String)` 先换算到 `String.Index`，
    /// 再映射进 `AttributedString`——直接拿 `String.Index` 给
    /// `AttributedString` 赋值是编不过的。
    private func contextAttributed(_ hit: ChapterSearchHit) -> AttributedString {
        var text = AttributedString(hit.context)
        guard let stringRange = Range(hit.contextHighlight, in: hit.context),
              let lower = AttributedString.Index(stringRange.lowerBound, within: text),
              let upper = AttributedString.Index(stringRange.upperBound, within: text),
              lower < upper
        else { return text }
        text[lower..<upper].backgroundColor = Color.yellow.opacity(0.4)
        text[lower..<upper].foregroundColor = .primary
        return text
    }

    // MARK: - 底部操作条

    private var resultActionBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("找到 \(viewModel.searchResults.count) 处")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if viewModel.searchResults.count >= ChapterSearch.maxHitsPerBook {
                    Text("已显示前 \(ChapterSearch.maxHitsPerBook) 处")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else if viewModel.searchProgress.isIndexing {
                    Text(indexingText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                stepButton(
                    title: "上一处",
                    systemImage: "chevron.up",
                    enabled: viewModel.canSelectPreviousSearchHit,
                    hint: "跳到上一处命中"
                ) {
                    viewModel.selectAdjacentSearchHit(offset: -1)
                }
                stepButton(
                    title: "下一处",
                    systemImage: "chevron.down",
                    enabled: viewModel.canSelectNextSearchHit,
                    hint: "跳到下一处命中"
                ) {
                    viewModel.selectAdjacentSearchHit(offset: 1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// 上一处 / 下一处：胶囊按钮，高度补到 44pt 命中区，比裸文字按钮好点得多。
    private func stepButton(
        title: String,
        systemImage: String,
        enabled: Bool,
        hint: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .fontWeight(.medium)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                )
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    private var indexingText: String {
        "已索引 \(viewModel.searchProgress.indexed) / \(viewModel.searchProgress.total) 章，结果可能继续增加"
    }
}
