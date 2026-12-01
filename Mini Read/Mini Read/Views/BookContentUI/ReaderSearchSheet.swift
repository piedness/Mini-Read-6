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
        VStack(spacing: 0) {
            searchFieldRow
                .padding(.horizontal, 16)
                .padding(.top, 28)
                .padding(.bottom, 10)

            Divider()

            contentBody

            if viewModel.searchState == .results {
                Divider()
                resultActionBar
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

    // MARK: - 输入行

    private var searchFieldRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("在本书中搜索", text: queryBinding)
                .textFieldStyle(.plain)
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
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("清空搜索")
            }

            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(.body)
            }
            .accessibilityLabel("关闭搜索")
            .accessibilityHint("返回阅读")
        }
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
                LazyVStack(spacing: 8) {
                    ForEach(viewModel.searchResults) { hit in
                        resultRow(hit)
                            .id(hit.id)
                    }
                }
                .padding(16)
            }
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
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(hit.displayChapterTitle)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    Text("第 \(hit.displayPageNumber) 页")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(contextAttributed(hit))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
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
                    .font(.footnote)
                    .fontWeight(.medium)
                if viewModel.searchResults.count >= ChapterSearch.maxHitsPerBook {
                    Text("已显示前 \(ChapterSearch.maxHitsPerBook) 处")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if viewModel.searchProgress.isIndexing {
                    Text(indexingText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer()

            Button {
                viewModel.selectAdjacentSearchHit(offset: -1)
            } label: {
                Label("上一处", systemImage: "chevron.up")
                    .font(.footnote)
            }
            .disabled(!viewModel.canSelectPreviousSearchHit)
            .accessibilityLabel("上一处")
            .accessibilityHint("跳到上一处命中")

            Button {
                viewModel.selectAdjacentSearchHit(offset: 1)
            } label: {
                Label("下一处", systemImage: "chevron.down")
                    .font(.footnote)
            }
            .disabled(!viewModel.canSelectNextSearchHit)
            .accessibilityLabel("下一处")
            .accessibilityHint("跳到下一处命中")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var indexingText: String {
        "已索引 \(viewModel.searchProgress.indexed) / \(viewModel.searchProgress.total) 章，结果可能继续增加"
    }
}
