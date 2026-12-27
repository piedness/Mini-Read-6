//
//  开源许可.swift
//  Mini Read
//
//  许可证清单（静态）。
//
//  为什么写死：工程实际用到的第三方组件只有 Kanna / SWXMLHash / ZipArchive 三个，
//  版本由 `Package.resolved` 固定，许可证也随版本固定。在线拉取只会多消耗
//  GitHub API 配额、还要维护加载 / 错误 / 重试一整套状态，对这三个条目没有收益。
//  许可证正文统一跳到 GitHub 查看。
//
//  升级依赖时同步改 `AppLicenseCatalog.thirdParty` 里的版本号（与 `Package.resolved` 对齐）。
//

import SwiftUI

// MARK: - 数据

/// 一条许可证条目。`url` 指向 GitHub 上的许可证正文。
struct LicenseEntry: Identifiable, Hashable {
    var name: String
    var version: String?
    var license: String
    var url: URL

    var id: String { name }

    /// 行尾的辅助说明，例如「MIT · 6.1.0」。
    var detail: String? {
        [license, version].compactMap { $0 }.joined(separator: " · ")
    }
}

enum AppLicenseCatalog {
    /// 本应用以 Apache License 2.0 发布。
    static let app = LicenseEntry(
        name: "Mini Read",
        version: nil,
        license: "Apache-2.0",
        url: URL(string: "https://github.com/piedness/Mini-Read-6/blob/main/LICENSE")!
    )

    /// 工程用到的全部第三方组件。版本与 `Package.resolved` 对齐。
    static let thirdParty: [LicenseEntry] = [
        LicenseEntry(
            name: "Kanna",
            version: "6.1.0",
            license: "MIT",
            url: URL(string: "https://github.com/tid-kijyun/Kanna/blob/master/LICENSE")!
        ),
        LicenseEntry(
            name: "SWXMLHash",
            version: "8.1.1",
            license: "MIT",
            url: URL(string: "https://github.com/drmohundro/SWXMLHash/blob/main/LICENSE")!
        ),
        LicenseEntry(
            name: "ZipArchive",
            version: "2.6.0",
            license: "MIT",
            url: URL(string: "https://github.com/ZipArchive/ZipArchive/blob/master/LICENSE.txt")!
        )
    ]
}

// MARK: - 页面

struct LicensesView: View {
    var body: some View {
        List {
            Section {
                AboutExternalLinkRow(
                    title: "在 GitHub 查看许可证",
                    detail: AppLicenseCatalog.app.license,
                    destination: AppLicenseCatalog.app.url
                )
            } header: {
                Text("本应用")
            } footer: {
                Text("Mini Read 以 Apache License 2.0 发布。")
            }

            Section {
                ForEach(AppLicenseCatalog.thirdParty) { entry in
                    AboutExternalLinkRow(
                        title: entry.name,
                        detail: entry.detail,
                        destination: entry.url
                    )
                }
            } header: {
                Text("第三方组件")
            } footer: {
                Text("点击条目在 GitHub 查看对应许可证正文。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("开源许可")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        LicensesView()
    }
}
