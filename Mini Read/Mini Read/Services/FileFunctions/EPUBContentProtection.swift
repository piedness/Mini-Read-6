//
//  EPUBContentProtection.swift
//  Mini Read
//
//  DRM / 加密内容探测（2026-11-30，P0-5）。
//
//  加密的 EPUB 解压完全成功、OPF 也读得出来，只是正文是密文——如果不管，
//  读者会得到一本「能打开、整章空白或乱码」的书，比直接拒绝更糟。
//
//  这里只做**识别**，不做任何解密：
//  - `META-INF/rights.xml` → Adobe ADEPT（最老的 ACS4 加密）
//  - `META-INF/sinf.xml`   → Apple FairPlay
//  - `META-INF/encryption.xml` 里每条 `EncryptedData` 的算法：
//      · `http://www.idpf.org/2008/embedding`（IDPF 字体混淆）
//      · `http://ns.adobe.com/pdf/enc#RC`（Adobe 字体混淆）
//    这两个只混淆字体文件，正文可读，属于**合规且常见**的做法（大量商业书
//    都带混淆字体）；其余算法（AES-128/256、`&nbsp;` 自定义 URI）一律按 DRM 处理。
//
//  注意：字体混淆虽然不算 DRM，我们也没有实现去混淆——被混淆的字体注册后
//  字形是错的，排版会退回系统字体。因此这类书正常导入，只是不使用内嵌字体。
//

import Foundation
import Kanna

// MARK: - 探测结果

nonisolated enum EPUBProtection: Sendable, Equatable {
    /// 没有加密标记，可以正常阅读
    case clear
    /// 只有字体被混淆：正文可读，内嵌字体不可用
    case obfuscatedFonts(count: Int)
    /// 内容加密，无法阅读
    case drm(reason: String)

    var isDRM: Bool {
        if case .drm = self { return true }
        return false
    }
}

// MARK: - 探测

nonisolated enum EPUBContentProtection {

    /// 字体混淆算法白名单
    private static let fontObfuscationAlgorithms: Set<String> = [
        "http://www.idpf.org/2008/embedding",
        "http://ns.adobe.com/pdf/enc#rc",     // 统一小写后比较
    ]

    private static let fontExtensions: Set<String> = [
        "ttf", "otf", "woff", "woff2", "ttc", "eot",
    ]

    /// 检查已解压的目录。只读 `META-INF/` 下几个固定文件。
    static func inspect(extractedRoot: URL) -> EPUBProtection {
        let metaInf = extractedRoot.appendingPathComponent("META-INF", isDirectory: true)
        let fileManager = FileManager.default

        // 1. Adobe ADEPT：rights.xml 存在即代表内容被 ACS4 加密。
        if fileManager.fileExists(atPath: metaInf.appendingPathComponent("rights.xml").path) {
            return .drm(reason: "Adobe ADEPT（META-INF/rights.xml）")
        }

        // 2. Apple FairPlay：sinf.xml 是 FairPlay 的签名信息。
        if fileManager.fileExists(atPath: metaInf.appendingPathComponent("sinf.xml").path) {
            return .drm(reason: "Apple FairPlay（META-INF/sinf.xml）")
        }

        // 3. 标准 encryption.xml
        let encryptionURL = metaInf.appendingPathComponent("encryption.xml")
        guard fileManager.fileExists(atPath: encryptionURL.path) else { return .clear }
        guard let decoded = TextFileDecoder.read(at: encryptionURL, mode: .lenient),
              let document = try? Kanna.XML(xml: decoded.text, encoding: .utf8) else {
            // 有这个文件却读不出来：无法确认是「空壳」还是加密，按 DRM 处理。
            // 宁可拒绝一本可疑的书，也不要给读者一本空书。
            return .drm(reason: "META-INF/encryption.xml 无法解析")
        }

        let encryptedData = Array(document.xpath("//*[local-name()='EncryptedData']"))
        guard !encryptedData.isEmpty else {
            // 少数工具会生成一个没有 EncryptedData 的空 encryption.xml。
            return .clear
        }

        var obfuscatedFontCount = 0
        for data in encryptedData {
            let algorithm = data
                .at_xpath(".//*[local-name()='EncryptionMethod']")?["Algorithm"]?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let uri = data
                .at_xpath(".//*[local-name()='CipherReference']")?["URI"]?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let lowered = algorithm.lowercased()
            let isFontAlgorithm = fontObfuscationAlgorithms.contains(lowered)
            let ext = (uri as NSString).pathExtension.lowercased()
            let isFontResource = fontExtensions.contains(ext)

            if isFontAlgorithm && isFontResource {
                obfuscatedFontCount += 1
                continue
            }

            let display = algorithm.isEmpty ? "未知算法" : algorithm
            let target = uri.isEmpty ? "未知资源" : uri
            return .drm(reason: "\(display) → \(target)")
        }

        return obfuscatedFontCount > 0
            ? .obfuscatedFonts(count: obfuscatedFontCount)
            : .clear
    }
}
