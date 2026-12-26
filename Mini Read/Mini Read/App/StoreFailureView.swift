//
//  StoreFailureView.swift
//  Mini Read
//
//  书库容器打不开时的根视图。它是 App 的最后一张界面，必须回答三个问题：
//  1. 发生了什么、我的数据还在不在（标题 + 一句人话，明确「没有删除或修改」）；
//  2. 我现在能做什么（重试 / 以只读模式打开 / 导出错误日志）；
//  3. 还不行怎么办（重启设备、带着日志找开发者）。
//
//  刻意**不**提供「重置书库」：那等于让读者在最慌的时候做一个不可逆的决定。
//  真要清库，应当由开发者在看过日志之后、在明确知情下指导操作。
//
//  视觉沿用 `ReaderOpenFailureView`：衬线标题、图标 + 人话、46pt 高的动作，
//  常规字号下垂直居中，大字号下自然变成可滚动而不是被裁掉。没有任何动画——
//  这一页不需要 Reduce Motion 分支。
//

import SwiftUI
internal import UIKit

struct StoreFailureView: View {

    /// 最近一次失败。
    let failure: StoreOpenFailure
    /// 本次进程内全部失败（按时间顺序），用来判断只读方式是否已经试过。
    let history: [StoreOpenFailure]
    let onRetry: () -> Void
    let onOpenReadOnly: () -> Void

    @State private var exportFile: DiagnosticFile?
    @State private var exportError: String?
    @State private var showsDiagnostics = false

    private var readOnlyAlreadyFailed: Bool {
        history.contains { $0.path == .readOnly }
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)

                    icon

                    Text("Mini Read")
                        .font(.system(.footnote, design: .serif).weight(.medium))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 22)

                    Text("书库暂时打不开")
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    Text(failure.message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)

                    actions
                        .padding(.top, 28)

                    diagnostics
                        .padding(.top, 20)

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
                // 大字号下内容会超过一屏：给一个最小高度让它在常规字号下垂直居中，
                // 超出时自然变成可滚动。
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(uiColor: .systemBackground))
        .sheet(item: $exportFile) { file in
            ActivityShareSheet(items: [file.url])
        }
    }

    // MARK: - 视觉

    private var icon: some View {
        ZStack {
            Circle()
                .fill(Color.secondary.opacity(0.10))
                .frame(width: 76, height: 76)

            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    // MARK: - 动作

    private var actions: some View {
        VStack(spacing: 12) {
            Button(action: onRetry) {
                Label("重试", systemImage: "arrow.clockwise")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 46)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .accessibilityLabel("重试")
            .accessibilityHint("重新尝试打开书库；多次失败时请重启设备后再试")

            Button(action: onOpenReadOnly) {
                Label(readOnlyAlreadyFailed ? "再次尝试只读打开" : "以只读模式打开", systemImage: "lock")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .accessibilityLabel(readOnlyAlreadyFailed ? "再次尝试只读打开" : "以只读模式打开")
            .accessibilityHint("不迁移、不保存任何更改，只能阅读；重启 App 后会回到这一页")

            Button(action: exportLog) {
                Label("导出错误日志", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .accessibilityLabel("导出错误日志")
            .accessibilityHint("生成一份诊断文本，不含书籍内容，可保存到文件或分享")

            if let exportError {
                Text(exportError)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("如果多次重试仍失败，请重启设备后再打开 Mini Read，并随身带上导出的日志。Mini Read 不会删除你的书库数据。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    /// 错误链。面向开发者，默认折叠；VoiceOver 下作为可展开的区域读取。
    private var diagnostics: some View {
        DisclosureGroup(isExpanded: $showsDiagnostics) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(history.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("第 \(item.attempt) 次尝试 · \(item.path == .current ? "当前版本 + 迁移计划" : "只读（当前版本，不保存）")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(item.diagnostics)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 8)
        } label: {
            Text("技术详情")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .accessibilityLabel("技术详情")
        .accessibilityHint("展开查看错误信息")
    }

    private func exportLog() {
        exportError = nil
        do {
            exportFile = DiagnosticFile(url: try StoreBootstrap.writeDiagnosticReport())
        } catch {
            exportError = "日志导出失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 导出

private struct DiagnosticFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// 系统分享面板：保存到「文件」、AirDrop、邮件都从这里走。
private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
