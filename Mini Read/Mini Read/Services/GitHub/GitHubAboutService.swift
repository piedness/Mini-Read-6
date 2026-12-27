//
//  GitHubAboutService.swift
//  Mini Read
//
//  「关于」页的全部线上数据来源（GitHub Atom / 网页 302 / REST API 兜底）。
//
//  ## 为什么要有这一层
//  「关于」页会漂移的事实只有两件：版本号与更新日志。它们来自 GitHub 仓库
//  （`releases.atom` 为主，失败时回退 REST API），App 只负责展示。
//  许可证与第三方组件清单是静态的，见 `开源许可.swift`。
//
//  ## 四条硬约束
//  1. **不阻塞 UI**：全部 async；页面先用磁盘缓存铺满首屏，再后台对齐。
//  2. **不浪费配额**：未登录时 GitHub REST API 只给 60 次/小时（同一出口 IP 共享，
//     很容易被邻居用光）。因此：
//     - 「检查更新」走非 API 通道：`releases.atom` → `/releases/latest` 的 302
//       → REST API 兜底，三条路互为备份；前两条不占 API 配额，也不拉整份快照；
//     - 页面快照的发布列表同样以 `releases.atom` 为主，API 只在 Atom 失败时兜底；
//     - 检查结果落盘并设冷却（`updateCheckCooldown`），冷却期内重复点击直接复用；
//     - 页面快照结果落盘，15 分钟内不再请求（`cacheLifetime`）；
//     - API 回退请求带 `If-None-Match`，304 响应**不计入**配额；
//     - 同一时刻的多次刷新在 ViewModel 侧合并成一次。
//  3. **不崩**：所有响应字段按「可能缺失」解码，缺字段只让对应行消失，
//     不让整页解析失败。仓库改名、字段调整都不会白屏。
//  4. **不静默失败**：错误映射成可读中文，由 UI 展示并提供重试。
//
//  ## 可选：提高配额
//  在 Info.plist 里加一个 `GitHubAPIToken`（个人访问令牌，只读 public_repo 即可），
//  配额会从 60 次/小时提到 5000 次/小时。**不要把这个令牌提交到仓库**：
//  Info.plist 会随包分发，任何拿到 ipa 的人都能读出来。仅供本地调试使用。
//

import Foundation
import SWXMLHash

// MARK: - 端点

/// GitHub 上的固定地址。仓库换了位置只需要改这里的两个常量。
enum GitHubAboutEndpoint {
    static let owner = "piedness"
    static let repository = "Mini-Read-6"

    private static let webRoot = "https://github.com/\(owner)/\(repository)"
    private static let apiRoot = "https://api.github.com/repos/\(owner)/\(repository)"

    // 网页地址：交给系统浏览器打开
    static let webRepository = URL(string: webRoot)!
    static let webReleases = URL(string: "\(webRoot)/releases")!
    static let webNewIssue = URL(string: "\(webRoot)/issues/new/choose")!

    /// 发布页的 Atom 订阅源。走网页通道，不占 REST API 的 60 次/小时配额。
    static let webReleasesAtom = URL(string: "\(webRoot)/releases.atom")!
    /// 302 跳转到最新正式版的 tag 页（`/releases/tag/<tag>`），同样不占 API 配额。
    static let webLatestRelease = URL(string: "\(webRoot)/releases/latest")!

    // 接口地址（仅在 Atom 失败时兜底用）
    static let apiReleases = URL(string: "\(apiRoot)/releases?per_page=30")!
}

// MARK: - 模型

/// 一条发布记录。
struct GitHubRelease: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var tagName: String
    var name: String?
    var body: String?
    var publishedAt: Date?
    var createdAt: Date?
    var htmlURL: URL
    var prerelease: Bool
    var draft: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, body, prerelease, draft
        case tagName = "tag_name"
        case publishedAt = "published_at"
        case createdAt = "created_at"
        case htmlURL = "html_url"
    }

    init(
        id: Int,
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        publishedAt: Date? = nil,
        createdAt: Date? = nil,
        htmlURL: URL = GitHubAboutEndpoint.webReleases,
        prerelease: Bool = false,
        draft: Bool = false
    ) {
        self.id = id
        self.tagName = tagName
        self.name = name
        self.body = body
        self.publishedAt = publishedAt
        self.createdAt = createdAt
        self.htmlURL = htmlURL
        self.prerelease = prerelease
        self.draft = draft
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id) ?? 0
        tagName = try container.decodeIfPresent(String.self, forKey: .tagName) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name)
        body = try container.decodeIfPresent(String.self, forKey: .body)
        publishedAt = try container.decodeIfPresent(Date.self, forKey: .publishedAt)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        htmlURL = try container.decodeIfPresent(URL.self, forKey: .htmlURL)
            ?? GitHubAboutEndpoint.webReleases
        prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
    }

    /// `v1.0.6` → `1.0.6`。GitHub 的 tag 带前缀，界面上不该出现那个 `v`。
    var displayVersion: String {
        var text = tagName
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        return text.isEmpty ? "—" : text
    }

    /// 发布标题。仓库里的标题常常就是「Mini-Read 1.0.6」，与版本号重复，
    /// 这种时候返回 nil，让界面只显示版本号，不要一行里出现两遍 1.0.6。
    var conciseTitle: String? {
        guard let name else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard !trimmed.lowercased().contains(displayVersion.lowercased()) else { return nil }
        return trimmed
    }

    var notes: String? {
        guard let body else { return nil }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var dateText: String? {
        guard let date = publishedAt ?? createdAt else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

/// 「检查更新」的结果。只带判断版本与弹窗所需的最小字段。
///
/// 与 `GitHubRelease` 分开：更新检查走 Atom / 302 通道时拿不到完整的发布说明，
/// 不需要为了一个版本号去拉整份 release 列表（也就不会消耗 API 配额）。
nonisolated struct LatestReleaseInfo: Codable, Sendable, Hashable {
    /// 这次结果来自哪条通道，便于排查与日志。
    enum Source: String, Codable, Sendable {
        case atom       // releases.atom，不占 API 配额
        case redirect   // /releases/latest 的 302，不占 API 配额
        case api        // REST API 兜底，占配额
    }

    var tagName: String
    var publishedAt: Date?
    var htmlURL: URL
    var source: Source

    /// `v1.0.6` → `1.0.6`。GitHub 的 tag 带前缀，界面上不该出现那个 `v`。
    var displayVersion: String {
        var text = tagName
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        return text.isEmpty ? "—" : text
    }

    var dateText: String? {
        publishedAt?.formatted(date: .abbreviated, time: .omitted)
    }
}

/// 落盘的检查更新结果 + 检查时间（冷却判断用）。
nonisolated struct LatestReleaseCheck: Codable, Sendable {
    var info: LatestReleaseInfo
    var checkedAt: Date
}

/// 一次成功同步的完整快照。落盘的就是它。
struct AboutSnapshot: Codable, Sendable {
    var releases: [GitHubRelease]
    var fetchedAt: Date

    /// 最新正式版；没有正式版时退回最新一条（可能是预发布）。
    var latestRelease: GitHubRelease? {
        releases.first { !$0.draft && !$0.prerelease } ?? releases.first { !$0.draft }
    }
}

/// 磁盘缓存文件：快照 + releases 端点的 ETag（Atom 回退到 API 时用）。
struct AboutCacheFile: Codable, Sendable {
    var snapshot: AboutSnapshot
    var releasesETag: String?
}

/// 本机 App 版本，以及和 GitHub tag 的比较。
struct AppVersionInfo: Sendable, Hashable {
    var shortVersion: String
    var build: String

    static let current: AppVersionInfo = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? ""
        return AppVersionInfo(shortVersion: short, build: build)
    }()

    var display: String {
        guard !build.isEmpty, build != "0" else { return shortVersion }
        return "\(shortVersion) (\(build))"
    }

    /// 本机版本是否低于某个 tag。按数字段逐位比较，`1.0` 与 `1.0.0` 视为相同。
    func isOlder(than tag: String) -> Bool {
        Self.isVersion(shortVersion, olderThan: tag)
    }

    /// 两个版本串谁更旧。`rhs` 解析不出数字时视为不可比较，返回 `false`。
    /// 用来在「检查更新的结果」与「快照里的最新发布」之间取较新者。
    static func isVersion(_ lhs: String, olderThan rhs: String) -> Bool {
        let left = numericComponents(lhs)
        let right = numericComponents(rhs)
        guard !right.isEmpty else { return false }

        for index in 0..<max(left.count, right.count) {
            let leftPart = index < left.count ? left[index] : 0
            let rightPart = index < right.count ? right[index] : 0
            if leftPart != rightPart { return leftPart < rightPart }
        }
        return false
    }

    private static func numericComponents(_ raw: String) -> [Int] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        return text.split(separator: ".").map { part in
            Int(part.prefix { $0.isNumber }) ?? 0
        }
    }
}

// MARK: - 错误

enum GitHubAboutError: LocalizedError, Equatable {
    case offline
    case timeout
    case network
    case rateLimited(resetAt: Date?)
    case notFound
    case server(status: Int)
    case malformed
    case cancelled
    case unknown

    var errorDescription: String? {
        switch self {
        case .offline:
            return "网络不可用"
        case .timeout:
            return "请求超时"
        case .network:
            return "网络请求失败"
        case .rateLimited(let resetAt):
            guard let resetAt else { return "GitHub 访问额度已用尽" }
            let time = resetAt.formatted(date: .omitted, time: .shortened)
            return "GitHub 访问额度已用尽，约 \(time) 后恢复"
        case .notFound:
            return "找不到该内容"
        case .server(let status):
            return "GitHub 返回异常（HTTP \(status)）"
        case .malformed:
            return "数据解析失败"
        case .cancelled:
            return "已取消"
        case .unknown:
            return "未知错误"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .offline:
            return "请检查网络连接后重试。"
        case .timeout, .network:
            return "请稍后重试。"
        case .rateLimited:
            return "当前展示的是上次同步的内容，稍后会自动恢复。"
        case .notFound:
            return "项目可能已迁移或设为私有，也可能该文件已不在仓库中。"
        case .malformed:
            return "GitHub 返回了无法识别的数据，稍后再试。"
        case .cancelled:
            return nil
        case .server, .unknown:
            return "请稍后重试。"
        }
    }

    /// 把底层错误收敛成有限的几种，界面只需要处理这些。
    static func map(_ error: Error) -> GitHubAboutError {
        if let error = error as? GitHubAboutError { return error }
        if error is CancellationError { return .cancelled }
        if error is DecodingError { return .malformed }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return .offline
            case .timedOut:
                return .timeout
            case .cancelled:
                return .cancelled
            default:
                return .network
            }
        }
        return .unknown
    }
}

// MARK: - 缓存

/// 落盘缓存。
///
/// 放在 `Caches` 而不是 `Documents`：这是**可再生**的数据，系统清理磁盘时
/// 可以随手删掉，下一次打开「关于」会自动重新拉一遍，不该占用用户的备份空间。
actor AboutCacheStore {
    static let shared = AboutCacheStore()

    private let fileURL: URL
    private let latestCheckURL: URL
    private var memory: AboutCacheFile?
    private var didLoadFromDisk = false
    private var latestMemory: LatestReleaseCheck?
    private var didLoadLatestFromDisk = false

    init(
        fileName: String = "github-about.json",
        latestCheckFileName: String = "latest-release-check.json"
    ) {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appending(path: "About", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appending(path: fileName)
        latestCheckURL = directory.appending(path: latestCheckFileName)
    }

    func load() -> AboutCacheFile? {
        if didLoadFromDisk { return memory }
        didLoadFromDisk = true

        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        memory = try? decoder.decode(AboutCacheFile.self, from: data)
        return memory
    }

    func save(_ file: AboutCacheFile) {
        memory = file
        didLoadFromDisk = true

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(file) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: 检查更新的落盘缓存

    /// 与整页快照分文件存放：检查更新不依赖快照是否拉取成功，反之亦然。
    func loadLatestCheck() -> LatestReleaseCheck? {
        if didLoadLatestFromDisk { return latestMemory }
        didLoadLatestFromDisk = true

        guard let data = try? Data(contentsOf: latestCheckURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        latestMemory = try? decoder.decode(LatestReleaseCheck.self, from: data)
        return latestMemory
    }

    func saveLatestCheck(_ check: LatestReleaseCheck) {
        latestMemory = check
        didLoadLatestFromDisk = true

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(check) else { return }
        try? data.write(to: latestCheckURL, options: .atomic)
    }

    func clear() {
        memory = nil
        didLoadFromDisk = true
        latestMemory = nil
        didLoadLatestFromDisk = true
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: latestCheckURL)
    }
}

// MARK: - 服务

struct GitHubAboutService: Sendable {

    /// 缓存有效期。15 分钟是「够新」和「不浪费配额」之间的折中：
    /// 用户连点几次「关于」不会每次都打接口，隔一天再来又能看到新版本。
    static let cacheLifetime: TimeInterval = 15 * 60

    private let session: URLSession
    private let cache: AboutCacheStore
    private let token: String?

    init(cache: AboutCacheStore = .shared) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
        self.cache = cache

        let raw = Bundle.main.object(forInfoDictionaryKey: "GitHubAPIToken") as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        token = trimmed.isEmpty ? nil : trimmed
    }

    // MARK: 快照

    /// 只读磁盘缓存，不发请求。用于首屏先把内容铺上。
    func cachedSnapshot() async -> AboutSnapshot? {
        await cache.load()?.snapshot
    }

    /// 取一份快照。
    ///
    /// 数据来源：发布列表以 Atom 订阅源为主（不占 API 配额），失败时才回退 REST API。
    /// 仓库概要与许可证徽标已改为静态清单（见 `AppLicenseCatalog`），这里不再请求 repo 端点。
    ///
    /// - Parameter forceRefresh: 用户主动刷新时传 `true`，跳过有效期直接对齐。
    func loadSnapshot(forceRefresh: Bool) async throws -> AboutSnapshot {
        let cachedFile = await cache.load()

        if !forceRefresh,
           let cachedFile,
           Date.now.timeIntervalSince(cachedFile.snapshot.fetchedAt) < Self.cacheLifetime {
            return cachedFile.snapshot
        }

        let cachedReleases = cachedFile?.snapshot.releases ?? []
        var releases: [GitHubRelease]
        var releasesETag = cachedFile?.releasesETag

        do {
            // 主通道：Atom，不占 API 配额。
            releases = try await fetchReleasesFromAtom()
        } catch {
            let atomError = GitHubAboutError.map(error)
            if case .cancelled = atomError { throw atomError }

            // 回退通道：REST API（唯一消耗配额的分支，带 ETag 条件请求）。
            do {
                switch try await fetchReleases(etag: cachedFile?.releasesETag) {
                case .fresh(let fresh, let etag):
                    releases = fresh
                    releasesETag = etag
                case .notModified:
                    releases = cachedReleases
                }
            } catch {
                let apiError = GitHubAboutError.map(error)
                if case .cancelled = apiError { throw apiError }
                // API 的限流错误带恢复时间，信息最明确，优先展示；否则展示 Atom 的错误。
                if case .rateLimited = apiError { throw apiError }
                throw atomError
            }
        }

        let snapshot = AboutSnapshot(releases: releases, fetchedAt: .now)
        await cache.save(AboutCacheFile(snapshot: snapshot, releasesETag: releasesETag))
        return snapshot
    }

    // MARK: 检查更新

    /// 「检查更新」结果的缓存有效期（冷却时间）：这段时间内重复点击直接复用上次结果，
    /// 不再发请求。连点、误触都不会打网络；过了冷却再点才会重新对齐。
    nonisolated static let updateCheckCooldown: TimeInterval = 5 * 60

    /// 只读磁盘缓存里的上次检查结果，不发请求。用于页面打开时先把「可更新至 x」铺上。
    func cachedLatestRelease() async -> LatestReleaseInfo? {
        await cache.loadLatestCheck()?.info
    }

    /// 取最新发布版本。走非 API 通道，按 Atom → 302 → REST API 的顺序互为备份。
    ///
    /// - Parameter maxAge: 结果的最大可用时长，默认冷却时间。冷却期内直接返回缓存。
    func latestRelease(maxAge: TimeInterval = GitHubAboutService.updateCheckCooldown) async throws -> LatestReleaseInfo {
        if maxAge > 0,
           let cached = await cache.loadLatestCheck(),
           Date.now.timeIntervalSince(cached.checkedAt) < maxAge {
            return cached.info
        }

        let info = try await fetchLatestReleaseFromSources()
        await cache.saveLatestCheck(LatestReleaseCheck(info: info, checkedAt: .now))
        return info
    }

    /// 三条通道依次尝试：
    /// 1. `releases.atom` —— 网页订阅源，带 tag 与发布时间，不占 API 配额；
    /// 2. `/releases/latest` 的 302 —— 只取 Location 里的 tag，不占 API 配额；
    /// 3. REST API 的 releases 列表 —— 占 1 次配额，前两条都走不通时才用。
    /// 三条都失败时，优先抛出 API 的限流错误（带恢复时间，信息最明确）。
    private func fetchLatestReleaseFromSources() async throws -> LatestReleaseInfo {
        var lastError: GitHubAboutError = .unknown

        do {
            return try await fetchLatestReleaseFromAtom()
        } catch {
            let mapped = GitHubAboutError.map(error)
            if case .cancelled = mapped { throw mapped }
            lastError = mapped
        }

        do {
            return try await fetchLatestReleaseFromRedirect()
        } catch {
            let mapped = GitHubAboutError.map(error)
            if case .cancelled = mapped { throw mapped }
            lastError = mapped
        }

        do {
            return try await fetchLatestReleaseFromAPI()
        } catch {
            let mapped = GitHubAboutError.map(error)
            if case .cancelled = mapped { throw mapped }
            if case .rateLimited = mapped { throw mapped }
            lastError = mapped
        }

        throw lastError
    }

    /// 通道 1：Atom 订阅源。条目按时间倒序，优先取第一条非预发布（tag 带 `-` 视为预发布）。
    private func fetchLatestReleaseFromAtom() async throws -> LatestReleaseInfo {
        let (data, http) = try await webData(
            for: GitHubAboutEndpoint.webReleasesAtom,
            accept: "application/atom+xml"
        )
        try Self.validateWebStatus(http)

        let entries = try Self.parseAtomFeed(data)
        guard let entry = entries.first(where: { !$0.looksLikePrerelease }) ?? entries.first else {
            throw GitHubAboutError.notFound
        }
        return LatestReleaseInfo(
            tagName: entry.tagName,
            publishedAt: entry.updated,
            htmlURL: entry.htmlURL ?? GitHubAboutEndpoint.webReleases,
            source: .atom
        )
    }

    /// 通道 2：`/releases/latest` 的 302。不跟随跳转，只读 Location 里的 tag。
    private func fetchLatestReleaseFromRedirect() async throws -> LatestReleaseInfo {
        var request = URLRequest(
            url: GitHubAboutEndpoint.webLatestRelease,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.httpMethod = "GET"
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("MiniRead-About/1.0", forHTTPHeaderField: "User-Agent")

        let recorder = RedirectRecorder()
        let (_, response) = try await session.data(for: request, delegate: recorder)
        guard let http = response as? HTTPURLResponse else { throw GitHubAboutError.network }

        if (200..<400).contains(http.statusCode) {
            guard let target = recorder.redirectURL ?? http.url,
                  let tag = Self.releaseTag(fromReleasePageURL: target) else {
                throw GitHubAboutError.malformed
            }
            return LatestReleaseInfo(
                tagName: tag,
                publishedAt: nil,
                htmlURL: target,
                source: .redirect
            )
        }
        switch http.statusCode {
        case 404:
            throw GitHubAboutError.notFound
        case 403, 429:
            if let limit = Self.rateLimitError(from: http) { throw limit }
            throw GitHubAboutError.server(status: http.statusCode)
        default:
            throw GitHubAboutError.server(status: http.statusCode)
        }
    }

    /// 通道 3：REST API 兜底。只打 releases 一个端点，不碰 repo 信息。
    private func fetchLatestReleaseFromAPI() async throws -> LatestReleaseInfo {
        switch try await fetchReleases(etag: nil) {
        case .fresh(let releases, _):
            let latest = releases.first { !$0.draft && !$0.prerelease }
                ?? releases.first { !$0.draft }
            guard let latest else { throw GitHubAboutError.notFound }
            return LatestReleaseInfo(
                tagName: latest.tagName,
                publishedAt: latest.publishedAt ?? latest.createdAt,
                htmlURL: latest.htmlURL,
                source: .api
            )
        case .notModified:
            throw GitHubAboutError.malformed
        }
    }

    // MARK: - 私有：单端点

    private enum HTTPOutcome {
        case ok(Data, etag: String?)
        case notModified
    }

    private enum FetchOutcome<Value> {
        case fresh(Value, etag: String?)
        case notModified
    }

    private func fetchReleases(etag: String?) async throws -> FetchOutcome<[GitHubRelease]> {
        switch try await data(for: GitHubAboutEndpoint.apiReleases, etag: etag) {
        case .ok(let data, let newETag):
            let releases = try Self.decode([GitHubRelease].self, from: data)
            return .fresh(releases.filter { !$0.tagName.isEmpty }, etag: newETag)
        case .notModified:
            return .notModified
        }
    }

    // MARK: - 私有：HTTP

    private func data(
        for url: URL,
        etag: String?,
        accept: String = "application/vnd.github+json"
    ) async throws -> HTTPOutcome {
        do {
            return try await performRequest(url: url, etag: etag, accept: accept)
        } catch let error as URLError where error.isRetryable {
            // 只对「可能自己好」的错误重试一次。断网不重试——重试也连不上，
            // 白白让用户多等一个超时。
            try? await Task.sleep(for: .milliseconds(600))
            return try await performRequest(url: url, etag: etag, accept: accept)
        }
    }

    private func performRequest(url: URL, etag: String?, accept: String) async throws -> HTTPOutcome {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("MiniRead-About/1.0", forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitHubAboutError.network }

        switch http.statusCode {
        case 200..<300:
            return .ok(data, etag: http.value(forHTTPHeaderField: "ETag"))
        case 304:
            return .notModified
        case 403, 429:
            // 403 有两种：配额用尽、被风控拦截。只有前者能给出明确恢复时间。
            if let limitError = Self.rateLimitError(from: http) { throw limitError }
            throw GitHubAboutError.server(status: http.statusCode)
        case 404:
            throw GitHubAboutError.notFound
        default:
            throw GitHubAboutError.server(status: http.statusCode)
        }
    }

    private static func rateLimitError(from response: HTTPURLResponse) -> GitHubAboutError? {
        guard response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" else { return nil }
        var resetAt: Date?
        if let raw = response.value(forHTTPHeaderField: "X-RateLimit-Reset"),
           let seconds = TimeInterval(raw) {
            resetAt = Date(timeIntervalSince1970: seconds)
        }
        return .rateLimited(resetAt: resetAt)
    }

    /// 网页端点（github.com，不走 API 配额）的 GET。不带 API 版本头，也不带令牌。
    private func webData(for url: URL, accept: String) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await performWebRequest(url: url, accept: accept)
        } catch let error as URLError where error.isRetryable {
            try? await Task.sleep(for: .milliseconds(600))
            return try await performWebRequest(url: url, accept: accept)
        }
    }

    private func performWebRequest(url: URL, accept: String) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("MiniRead-About/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitHubAboutError.network }
        return (data, http)
    }

    private static func validateWebStatus(_ http: HTTPURLResponse) throws {
        switch http.statusCode {
        case 200..<300:
            return
        case 403, 429:
            if let limit = rateLimitError(from: http) { throw limit }
            throw GitHubAboutError.server(status: http.statusCode)
        case 404:
            throw GitHubAboutError.notFound
        default:
            throw GitHubAboutError.server(status: http.statusCode)
        }
    }

    // MARK: - 私有：Atom 解析

    /// 从 Atom 订阅源构造完整的发布列表（不占 API 配额）。
    /// Atom 只给最近 10 条发布，足够「更新日志」展示；更早的记录去 GitHub 发布页看。
    private func fetchReleasesFromAtom() async throws -> [GitHubRelease] {
        let (data, http) = try await webData(
            for: GitHubAboutEndpoint.webReleasesAtom,
            accept: "application/atom+xml"
        )
        try Self.validateWebStatus(http)

        let entries = try Self.parseAtomFeed(data)
        guard !entries.isEmpty else { throw GitHubAboutError.notFound }

        return entries.map { entry in
            GitHubRelease(
                id: Self.stableID(for: entry.tagName),
                tagName: entry.tagName,
                name: entry.title,
                body: entry.content.flatMap { HTMLMarkdown.convert($0) },
                publishedAt: entry.updated,
                createdAt: entry.updated,
                htmlURL: entry.htmlURL ?? GitHubAboutEndpoint.webReleases,
                prerelease: entry.looksLikePrerelease,
                draft: false
            )
        }
    }

    /// Atom 条目没有数字 id。用 tag 算一个稳定的 FNV-1a 值当 `Identifiable` 的 id，
    /// 同一 tag 每次启动都得到同一个值，列表刷新时身份不漂移。
    private static func stableID(for tag: String) -> Int {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in tag.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return Int(truncatingIfNeeded: hash)
    }

    private struct AtomEntry {
        var tagName: String
        var title: String?
        var updated: Date?
        var htmlURL: URL?
        /// `<content type="html">` 的正文（已解码成 HTML 字符串），转成 Markdown 后给发布详情用。
        var content: String?

        /// tag 带 `-`（如 `v1.1.0-beta.1`）视为预发布，更新检查与列表优先跳过它。
        var looksLikePrerelease: Bool { tagName.contains("-") }
    }

    /// 解析 `releases.atom`：tag、标题、更新时间、链接与 HTML 正文。
    private static func parseAtomFeed(_ data: Data) throws -> [AtomEntry] {
        let root = XMLHash.parse(data)
        guard root["feed"].element != nil else { throw GitHubAboutError.malformed }

        return root["feed"]["entry"].all.compactMap { entry in
            let links = entry["link"].all
            let alternate = links.first { $0.element?.attribute(by: "rel")?.text == "alternate" }
                ?? links.first
            guard let href = alternate?.element?.attribute(by: "href")?.text,
                  let tag = releaseTag(fromReleasePageURLString: href) else { return nil }
            let updatedText = entry["updated"].element?.text ?? entry["published"].element?.text
            let title = entry["title"].element?.text
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let content = entry["content"].element?.text
            return AtomEntry(
                tagName: tag,
                title: (title?.isEmpty ?? true) ? nil : title,
                updated: updatedText.flatMap { parseISO8601($0) },
                htmlURL: URL(string: href),
                content: content
            )
        }
    }

    private static func releaseTag(fromReleasePageURL url: URL) -> String? {
        releaseTag(fromReleasePageURLString: url.absoluteString)
    }

    /// 从 `…/releases/tag/<tag>` 取出 tag（保留 tag 内的斜杠，做百分号解码）。
    private static func releaseTag(fromReleasePageURLString href: String) -> String? {
        guard let range = href.range(of: "/releases/tag/") else { return nil }
        var raw = String(href[range.upperBound...])
        if let cut = raw.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            raw = String(raw[..<cut])
        }
        let decoded = raw.removingPercentEncoding ?? raw
        return decoded.isEmpty ? nil : decoded
    }

    private static func parseISO8601(_ raw: String) -> Date? {
        iso8601WithFractional.date(from: raw) ?? iso8601.date(from: raw)
    }

    // MARK: - 私有：解码

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        // GitHub 的时间戳是 ISO8601，但个别字段带小数秒；两种都要能解。
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = parseISO8601(raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "无法解析时间：\(raw)"
            )
        }
        do {
            return try decoder.decode(type, from: data)
        } catch let error as DecodingError {
            #if DEBUG
            print("[About] 解码失败：\(error)")
            #endif
            throw GitHubAboutError.malformed
        }
    }

    private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let iso8601WithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

// MARK: - 302 截获

/// 截获 `/releases/latest` 的跳转目标：不让 URLSession 自动跟过去，
/// 只读 `Location` 里的 tag。回调在后台线程，用锁保护捕获到的地址。
private nonisolated final class RedirectRecorder: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var target: URL?

    var redirectURL: URL? {
        lock.lock()
        defer { lock.unlock() }
        return target
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        lock.lock()
        target = request.url
        lock.unlock()
        completionHandler(nil)
    }
}

private extension URLError {
    /// 值得重试一次的错误：连接层抖了一下，重试往往就好了。
    var isRetryable: Bool {
        switch code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost:
            return true
        default:
            return false
        }
    }
}
