//
//  EPUBBook.swift
//  Bookbinder
//
//  Created by Stone Zhang on 5/1/19.
//  Copyright © 2019 Stone Zhang. All rights reserved.
//

import Foundation

open class EPUBBook {
    public let identifier: String
    public let baseURL: URL
    public let resourceBaseURL: URL
    public let container: ContainerDocument
    public let opf: OPFDocument

    // accessor

    // https://www.w3.org/Submission/2017/SUBM-epub-packages-20170125/#sec-metadata-elem-identifiers-uid
    public lazy var uniqueID: String? = {
        let uniqueIdentifierID = opf.uniqueIdentifierID
        let identifiers = opf.metadata.identifiers
        for identifier in identifiers where identifier.id == uniqueIdentifierID {
            return identifier.text
        }
        return nil
    }()

    // https://www.w3.org/Submission/2017/SUBM-epub-packages-20170125/#sec-metadata-elem-identifiers-pid
    public lazy var releaseID: String? = {
        guard let id = uniqueID else { return nil }
        guard let date = opf.metadata.modifiedDate else {
            return id
        }
        return id + "@" + date
    }()

    public lazy var publicationDate: Date? = {
        guard let date = opf.metadata.date else { return nil }
        return ISO8601DateFormatter().date(from: date)
    }()

    // http://idpf.org/forum/topic-715
    public lazy var coverImageURLs: [URL] = {
        var urls = [URL]()
        // properties 是**空格分隔的列表**（如 "cover-image svg"），
        // 用 == 比较会漏掉所有带第二个 token 的书。
        for item in opf.manifest.items.values where item.hasProperty("cover-image") {
            urls.append(resourceURL(forHref: item.href))
        }
        guard let imageID = opf.metadata.coverImageID, let path = opf.manifest.items[imageID]?.href else {
            return urls
        }
        urls.append(resourceURL(forHref: path))
        return urls
    }()

    /// EPUB3 的导航文档（`properties="nav"`）。
    ///
    /// 找不到时按文件名兜底：properties 漏写是坏书里最常见的一类，
    /// 而 `nav.xhtml` / `toc.xhtml` 的命名约定足够稳定，值得多试一次。
    public lazy var navDocumentURL: URL? = {
        for item in opf.manifest.items.values where item.hasProperty("nav") {
            return resourceURL(forHref: item.href)
        }

        let conventionalNames = ["nav.xhtml", "nav.html", "toc.xhtml", "toc.html", "contents.xhtml"]
        for name in conventionalNames {
            let url = resourceBaseURL.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        for item in opf.manifest.items.values where item.isXHTML {
            let name = (item.href as NSString).lastPathComponent.lowercased()
            if conventionalNames.contains(name) { return resourceURL(forHref: item.href) }
        }
        return nil
    }()

    /// 兼容旧调用名：目录入口现在统一走 `navDocumentURL`。
    public lazy var tocURL: URL? = navDocumentURL

    /// NCX（EPUB2）。
    ///
    /// `spine@toc` 缺失时按 media-type / 扩展名再找一次：EPUB3 书里
    /// 同时附带 NCX 作为向后兼容是常态，而 spine@toc 常常被省略。
    public lazy var ncx: NCXDocument? = {
        var item: ManifestItem?
        if let ncxID = opf.spine.toc {
            item = opf.manifest.items[ncxID]
        }
        if item == nil {
            item = opf.manifest.items.values.first {
                $0.mediaType.lowercased().hasPrefix("application/x-dtbncx+xml")
                    || ($0.href as NSString).pathExtension.lowercased() == "ncx"
            }
        }
        guard let item else { return nil }
        return NCXDocument(url: resourceURL(forHref: item.href))
    }()

    /// manifest href → 磁盘 URL。href 可能是百分号编码（`Text/ch%201.xhtml`），
    /// 直接拼会得到一个字面量 `%20` 的路径。
    func resourceURL(forHref href: String) -> URL {
        resourceBaseURL
            .appendingPathComponent(href.removingPercentEncoding ?? href)
            .standardizedFileURL
    }

    // MARK: - 带诊断的加载（P0-5）

    /// 加载失败的原因。导入层据此区分「编码错误 / 不是 EPUB / 元数据不全」，
    /// 而不是笼统的「导入失败」。
    public enum LoadFailure: Error, Sendable, Equatable {
        case container(ContainerDocument.LoadFailure)
        case opf(OPFDocument.LoadFailure)
        /// container.xml 里的 opfPath 指向归档之外
        case opfPathUnsafe(String)
    }

    /// 严格加载：只读 container.xml 与 OPF，不碰 manifest 里的其它文件。
    public static func load(contentsOf baseURL: URL) -> Result<EPUBBook, LoadFailure> {
        let containerURL = baseURL.appendingPathComponent("META-INF/container.xml")
        let container: ContainerDocument
        do {
            container = try ContainerDocument(strict: containerURL)
        } catch let failure as ContainerDocument.LoadFailure {
            return .failure(.container(failure))
        } catch {
            return .failure(.container(.structureInvalid))
        }

        // full-path 在 `ContainerDocument` 里已校验过相对性；这里再挡一次
        // 解析后的规范化越界（`a/../../x` 这类已被前面拒掉，防御性保留）。
        guard EPUBPath.isSafeRelativePath(container.opfPath) else {
            return .failure(.opfPathUnsafe(container.opfPath))
        }

        let opfPath = container.opfPath.removingPercentEncoding ?? container.opfPath
        let opfURL = baseURL.appendingPathComponent(opfPath).standardizedFileURL
        guard opfURL.standardizedFileURL.path.hasPrefix(baseURL.standardizedFileURL.path) else {
            return .failure(.opfPathUnsafe(container.opfPath))
        }

        let opf: OPFDocument
        do {
            opf = try OPFDocument(strict: opfURL)
        } catch let failure as OPFDocument.LoadFailure {
            return .failure(.opf(failure))
        } catch {
            return .failure(.opf(.structureInvalid))
        }

        return .success(
            EPUBBook(
                identifier: UUID().uuidString,
                baseURL: baseURL,
                container: container,
                opf: opf
            )
        )
    }

    /// 只负责把已解析好的部分装起来，不做 IO。
    /// 与 `init?(contentsOf:)` 是两个并列的指定初始化器：一个返回结果、
    /// 一个返回可选值，共用同一批存储属性。
    private init(identifier: String, baseURL: URL, container: ContainerDocument, opf: OPFDocument) {
        self.identifier = identifier
        self.baseURL = baseURL
        self.container = container
        self.opf = opf
        // OPF 所在目录：与 `resourceURL(forHref:)` 的基准保持一致。
        let path = container.opfPath.removingPercentEncoding ?? container.opfPath
        self.resourceBaseURL = baseURL
            .appendingPathComponent(path)
            .standardizedFileURL
            .deletingLastPathComponent()
    }

    public required init?(identifier: String? = nil, contentsOf baseURL: URL) {
        self.identifier = identifier ?? UUID().uuidString
        self.baseURL = baseURL
        // parse container file
        let containerURL = baseURL.appendingPathComponent("META-INF/container.xml")
        guard let container = ContainerDocument(xmlurl: containerURL) else { return nil }
        self.container = container
        // parse opf fitle
        let opfPath = container.opfPath.removingPercentEncoding ?? container.opfPath
        let opfURL = baseURL.appendingPathComponent(opfPath).standardizedFileURL
        resourceBaseURL = opfURL.deletingLastPathComponent()
        guard let opf = OPFDocument(url: opfURL) else { return nil }
        self.opf = opf
    }
}

/// 应用 EPUBBook类 的案例
///
//{
//    // 文件路径
//    let baseURL = getEpubExtrpath().appendingPathComponent("xin")
//
//    // 实例化EPUBBook
//    if let epubBook = EPUBBook(contentsOf: baseURL) {
//        // 访问唯一ID
//        if let uniqueID = epubBook.uniqueID {
//            print("Unique ID: \(uniqueID)")
//        } else {
//            print("Unique ID not found")
//        }
//
//        // 访问发布ID
//        if let releaseID = epubBook.releaseID {
//            print("Release ID: \(releaseID)")
//        } else {
//            print("Release ID not found")
//        }
//
//        // 访问出版日期
//        if let publicationDate = epubBook.publicationDate {
//            print("Publication Date: \(publicationDate)")
//        } else {
//            print("Publication Date not found")
//        }
//
//        // 访问封面图片URLs
//        let coverImages = epubBook.coverImageURLs
//        for url in coverImages {
//            print("Cover Image URL: \(url)")
//        }
//
//        // 访问目录URL
//        if let tocURL = epubBook.tocURL {
//            print("TOC URL: \(tocURL)")
//        } else {
//            print("TOC URL not found")
//        }
//
//        // 访问NCX文档
//        if let ncxDoc = epubBook.ncx {
//            // 处理NCX文档
//            print("NCX Document found")
//        } else {
//            print("NCX Document not found")
//        }
//
//        // 访问页面URL
//        if let pages = epubBook.pages {
//            for page in pages {
//                print("Page URL: \(page)")
//            }
//        } else {
//            print("Pages not found")
//        }
//        
//        
//        //let noname = epubBook.
//        
//    } else {
//        print("Failed to initialize EPUBBook")
//    }
//}
