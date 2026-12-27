//
//  关于.swift
//  vellium1218
//
//  Created by Max Piednes on 2026/2/16.
//
//  「关于与帮助」。
//
//  页面只回答三件事：这是什么 App（图标、名称、版本）、有什么版本变化（检查更新 / 更新日志）、
//  去哪反馈与查看开源许可（开源许可、反馈与建议、GitHub 仓库）。
//  版本号与更新日志来自 GitHub 仓库（https://github.com/piedness/Mini-Read-6）：
//  版本号看 tag、更新日志看 release（Atom 订阅源为主，API 仅兜底）；
//  许可证与第三方组件清单是静态的，见 `开源许可.swift` 的 `AppLicenseCatalog`。
//
//  数据的取用顺序是「缓存 → 网络」：打开页面先用上次同步的结果铺满，
//  再在后台对齐，所以弱网下也不会看到空白或长时间的转圈。
//  同步细节（上次同步时间、数据来源）不展示；只有失败时才在「关于」下方补一行
//  「重试」并说明原因，保证失败可恢复，又不把内部状态摊给用户。
//

import SwiftUI

struct AboutView: View {
    @StateObject private var model = AboutViewModel()
    @Environment(\.openURL) private var openURL

    @State private var updatePrompt: UpdatePrompt?
    @State private var isCheckingUpdate = false

    var body: some View {
        List {
            headerSection
            aboutSection
            if model.error != nil {
                retrySection
            }
            supportSection
        }
        .listStyle(.insetGrouped)
        .modifier(CustomListModifier(title: "关于与帮助"))
        .task { await model.loadIfNeeded() }
        .refreshable { await model.refresh() }
        .alert(item: $updatePrompt) { prompt in
            alert(for: prompt)
        }
    }

    // MARK: - 头部

    /// 图标、应用名、版本号只在这里出现一次，正文里不再重复。
    private var headerSection: some View {
        Section {
            VStack(spacing: 10) {
                AppIconBadge()

                VStack(spacing: 4) {
                    Text(appName)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text("版本 \(model.installedVersion.display)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(appName)，版本 \(model.installedVersion.display)")
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        Section {
            Button {
                Task { await checkForUpdate() }
            } label: {
                HStack(spacing: 8) {
                    Text("检查更新")
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if isCheckingUpdate {
                        ProgressView()
                            .controlSize(.small)
                    } else if let version = model.availableVersionText {
                        Text("可更新至 \(version)")
                            .font(.footnote)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .disabled(isCheckingUpdate)
            .accessibilityHint("与 GitHub 上的最新发布比较版本号")

            NavigationLink {
                ChangelogView(model: model)
            } label: {
                Text("更新日志")
            }

            NavigationLink {
                LicensesView()
            } label: {
                AboutValueRow(title: "开源许可", value: licenseBadge)
            }
        } header: {
            Text("关于")
        }
    }

    // MARK: - 同步失败（仅失败时出现）

    /// 正常状态下不展示任何同步细节；拉取失败时才补一行「重试」并说明原因。
    private var retrySection: some View {
        Section {
            Button {
                Task { await model.refresh() }
            } label: {
                HStack(spacing: 8) {
                    Text("重试")
                    Spacer(minLength: 8)
                    if model.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .disabled(model.isRefreshing)
            .accessibilityHint("重新从 GitHub 同步")
        } footer: {
            Text(syncErrorText)
        }
    }

    // MARK: - 帮助与支持

    private var supportSection: some View {
        Section {
            AboutExternalLinkRow(
                title: "反馈与建议",
                destination: GitHubAboutEndpoint.webNewIssue
            )

            AboutExternalLinkRow(
                title: "GitHub 仓库",
                destination: GitHubAboutEndpoint.webRepository
            )
        } header: {
            Text("帮助与支持")
        }
    }

    // MARK: - 派生文案

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Mini Read"
    }

    private var licenseBadge: String? {
        AppLicenseCatalog.app.license
    }

    private var syncErrorText: String {
        guard let error = model.error else { return "" }
        let description = error.errorDescription ?? "未知错误"
        if model.isShowingStaleContent {
            return "未能从 GitHub 更新：\(description)。当前显示的是上次同步的内容。"
        }
        return "未能从 GitHub 获取：\(description)。"
    }

    // MARK: - 检查更新

    private func checkForUpdate() async {
        guard !isCheckingUpdate else { return }
        isCheckingUpdate = true
        defer { isCheckingUpdate = false }

        triggerHaptic(.light)

        switch await model.checkForUpdate() {
        case .upToDate(let latest):
            triggerNotificationHaptic(.success)
            updatePrompt = .upToDate(latest)
        case .updateAvailable(let release):
            triggerNotificationHaptic(.warning)
            updatePrompt = .available(release)
        case .failed(let message):
            triggerNotificationHaptic(.error)
            updatePrompt = .failed(message)
        }
    }

    private func alert(for prompt: UpdatePrompt) -> Alert {
        switch prompt {
        case .upToDate(let latest):
            return Alert(
                title: Text("已是最新版本"),
                message: Text("当前 \(model.installedVersion.display)，GitHub 最新发布为 \(latest)。"),
                dismissButton: .default(Text("好"))
            )

        case .available(let release):
            return Alert(
                title: Text("发现新版本 \(release.displayVersion)"),
                message: Text(release.dateText.map { "发布于 \($0)。" } ?? "GitHub 上已有新的发布。"),
                primaryButton: .default(Text("查看")) {
                    openURL(release.htmlURL)
                },
                secondaryButton: .cancel(Text("稍后"))
            )

        case .failed(let message):
            return Alert(
                title: Text("检查更新失败"),
                message: Text(message),
                dismissButton: .default(Text("好"))
            )
        }
    }
}

// MARK: - 检查更新的弹窗状态

private enum UpdatePrompt: Identifiable {
    case upToDate(String)
    case available(LatestReleaseInfo)
    case failed(String)

    var id: String {
        switch self {
        case .upToDate(let latest): return "up-to-date-\(latest)"
        case .available(let release): return "available-\(release.tagName)"
        case .failed(let message): return "failed-\(message)"
        }
    }
}

// MARK: - 通用行

/// 「标题（副标题） —— 值」的只读行。用于「开源许可」及其子页。
struct AboutValueRow: View {
    let title: String
    var subtitle: String? = nil
    var value: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)

                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 打开外部网页的行。统一用「右上箭头」表示会离开 App，
/// 比把文字染成蓝色更安静，也和列表里的其它行同一套排版。
/// `detail` 是箭头前的辅助说明（如许可证与版本号「MIT · 6.1.0」）。
struct AboutExternalLinkRow: View {
    let title: String
    var detail: String? = nil
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 8) {
                Text(title)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("在浏览器中打开")
    }
}

// MARK: - 应用图标

/// 应用图标。
///
/// 工程用的是 Icon Composer 的 `.icon` 资源，运行时拿不到 `UIImage`，
/// 所以这里先尝试常见命名，取不到就画一个同色系的占位——
/// 占位也要体面，不要放一个灰方块。
struct AppIconBadge: View {
    @ScaledMetric(relativeTo: .title) private var side: CGFloat = 76

    var body: some View {
        Group {
            if let icon = Self.bundledIcon {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFit()
            } else {
                placeholder
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
        .accessibilityHidden(true)
    }

    private static var bundledIcon: UIImage? {
        for name in ["icon"] {
            if let image = UIImage(named: name) { return image }
        }
        return nil
    }

    private var placeholder: some View {
        // 按 `Resources/miniread.icon/icon.json` 里记录的配方复刻：
        // 鼠尾草绿 → 暖粉的竖向渐变，上面叠一层 50% 的羊皮纸纹理。
        // 数字直接取自该文件（display-p3 分量），图标改版时同步改这里。
        ZStack {
            LinearGradient(
                colors: [
                    Color(.displayP3, red: 0.80831, green: 0.88902, blue: 0.71426),
                    Color(.displayP3, red: 0.96783, green: 0.81227, blue: 0.78878)
                ],
                startPoint: UnitPoint(x: 0.5, y: 1),
                endPoint: UnitPoint(x: 0.5, y: 0.3)
            )

            Image("PaperParchment")
                .resizable()
                .scaledToFill()
                .opacity(0.5)
        }
        .clipped()
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
}
