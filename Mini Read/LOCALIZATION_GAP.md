# 本地化缺口报告

> 生成方式：对全部 149 个 Swift 文件跑 `swiftc -c -wmo -emit-localized-strings`，解析产出的 `.stringsdata`。
> 这是**真实的编译器提取结果**，不是估算。重新生成：见文末命令。

## 1. 提取结果

| 项 | 值 |
|---|---|
| 自动提取调用点 | 523 |
| 去重 key | 422 |
| 表 | 全部在 `Localizable` |
| 含格式占位符的 key | 59（`%lld` / `%@` 等） |
| 源码中文字面量（已排除注释） | 995 |
| **未被自动提取** | **558** |

### 已验证会被自动提取的 API

`Text("…")`、`Text("… \(x) …")`（key 自动变 `… %lld …`）、`Button`、`Label`、`Toggle`、`Picker`（含选项）、`navigationTitle`、`alert` 标题与按钮、**`accessibilityLabel` / `accessibilityHint` / `accessibilityValue`**、`LocalizedStringKey("…")`、`String(localized:)`。

### 已验证**不会**被提取

`NSLocalizedString(_:comment:)`、计算属性 / 函数返回的 `String`、枚举 `rawValue`、`Text(verbatim:)`（本来就不本地化）、`Text(某个 String 变量)`。

## 2. 缺口分类

| 分类 | 数量 | 处理方式 |
|---|---|---|
| 返回值 | 179 | 改 `String(localized:)` |
| 参数/字典值 | 165 | 逐条判断 |
| 其他 | 149 | 逐条判断 |
| 调试日志 | 50 | **不翻译** |
| 枚举 rawValue | 9 | **多数不翻译**（见 §3） |
| 常量初值 | 6 | 逐条判断 |

## 2.5 最高杠杆：改组件签名

558 个缺口里有 **111 个**位于 `title:` / `label:` / `name:` / `subtitle:` / `caption:` / `detail:` / `message:` 这类**标签形参**上——它们之所以没被提取，是因为接收方声明的是 `String` 而不是 `LocalizedStringKey`。

| 形参标签 | 缺口数 | 例 |
|---|---|---|
| `title:` | 58 | `EPUBNavigation.swift:566`、`ContentsPanelModel.swift:265` |
| `label:` | 22 | `ReadingStatsActivityCard.swift:189` |
| `name:` | 12 | `ReadingBackground.swift:196`（`ReadingSolidPreset`） |
| `message:` | 6 | `ContentsPanelModel.swift:266` |
| `detail:` / `text:` / `subtitle:` / `caption:` / `hint:` / `value:` | 13 | `ReadingStatsSections.swift:601` 等 |

把这些组件的形参从 `String` 改成 `LocalizedStringKey`（`StatsCard`、`StatsSectionHeader`、`StatsMetric`、`SettingsItem.label` 等），**111 条会立刻变成自动提取**，不用逐条手写 `String(localized:)`。这是投入产出比最高的一步，建议先做。

注意：`LocalizedStringKey` 形参不能接收运行期 `String` 变量——若某处传的是动态字符串，要保留 `String` 重载或改用 `LocalizedStringResource`。

## 3. 高危：这些**不能**直接翻译

| 位置 | 内容 | 原因 |
|---|---|---|
| `SettingModel.swift:266-268` `FontFamily` | `case system = "系统默认"` / `songti = "宋体"` / `heiti = "黑体"` | **rawValue 就是持久化值**（`settings.fontFamily`）。只翻译已有的 `displayName`，绝不能动 rawValue |
| `SettingSplit.swift:35-39` `SettingsGroup` | `case system = "系统设置"` … | `rawValue` 同时是 `id` 与显示文案。要拆成稳定 id + `title`，不能直接翻译 rawValue |
| `StoreBootstrap.swift`（23 条） | 诊断报告 `lines.append("…")` | 给开发者排障用的文本，建议保持单一语言 |
| `ContentProvider.swift:9/33` | 测试用 HTML（`let test_1 = """…"""`） | 死代码测试夹具，不翻译（P2-2 待清理） |
| `通用设置.swift:37` | `exportFilename = "Vellium 配置"` | 导出文件名，翻译后跨设备/跨语言共享会混乱 |
| `VolumeKeyPager.swift:73` | `case slider = "滑块"` | 内部枚举 |
| `更新日志.swift` / `RemoteMarkdown.swift` | 多行 Markdown 兜底内容 | 远程内容策略要单独定（按语言分文件或接受不翻译） |

## 4. 缺口明细（按文件）

### Mini Read/Views/ReadingStats/ReadingStatsSections.swift（34）

| 行 | 分类 | 字面量 |
|---|---|---|
| 30 | 参数/字典值 | `阅读趋势` |
| 46 | 参数/字典值 | `合计` |
| 48 | 参数/字典值 | `\(trend.bucketNoun)均` |
| 51 | 参数/字典值 | `较上期` |
| 55 | 参数/字典值 | `合计` |
| 57 | 参数/字典值 | `\(trend.bucketNoun)均` |
| 60 | 参数/字典值 | `较上期` |
| 225 | 其他 | `\(Int(value.rounded())) 分钟` |
| 229 | 参数/字典值 | `阅读时长` |
| 236 | 常量初值 | `共 \(trend.points.count) 个\(trend.bucketNoun)，合计 \(StatsFormat.durat…` |
| 238 | 参数/字典值 | `，较上期\(ratio >= 0 ? ` |
| 241 | 其他 | `。最多的是\(best.accessibleLabel)，\(StatsFormat.duration(best.seconds))` |
| 269 | 参数/字典值 | `阅读时段` |
| 426 | 返回值 | `没有阅读` |
| 429 | 返回值 | `\(peakHour) 点读得最多，全天合计 \(StatsFormat.duration(total))` |
| 443 | 参数/字典值 | `单次阅读` |
| 465 | 返回值 | `本期没有记录` |
| 466 | 返回值 | `平均 \(StatsFormat.duration(profile.averageSeconds)) · 最长 \(StatsForm…` |
| 530 | 参数/字典值 | `常读作者` |
| 595 | 参数/字典值 | `本期` |
| 595 | 参数/字典值 | `阅读洞察` |
| 599 | 参数/字典值 | `章节节奏` |
| 600 | 参数/字典值 | `%.1f 章/时` |
| 601 | 参数/字典值 | `本期读完 \(insights.chaptersInRange) 章` |
| 606 | 参数/字典值 | `深夜阅读` |
| 608 | 参数/字典值 | `23:00–05:00 的占比` |
| 613 | 参数/字典值 | `书签` |
| 614 | 参数/字典值 | `\(insights.bookmarksInRange) 个` |
| 620 | 参数/字典值 | `有阅读的天数` |
| 622 | 参数/字典值 | `\(insights.activeDaysInRange) / \(insights.elapsedDays) 天` |
| 631 | 常量初值 | `, density)) 个` |
| 631 | 常量初值 | `每小时 \(String(format: ` |
| 635 | 参数/字典值 | `\(pace) · 共 \(insights.bookmarksTotal) 个` |
| 637 | 返回值 | `共 \(insights.bookmarksTotal) 个书签` |

### Mini Read/Services/FileFunctions/epubImpoter.swift（29）

| 行 | 分类 | 字面量 |
|---|---|---|
| 89 | 返回值 | `无法读取文件` |
| 91 | 返回值 | `无法写入书库` |
| 93 | 返回值 | `文件已损坏` |
| 95 | 返回值 | `格式不支持` |
| 97 | 返回值 | `体积超限` |
| 99 | 返回值 | `疑似恶意文件` |
| 101 | 返回值 | `已加密 / DRM 保护` |
| 103 | 返回值 | `XML 编码错误` |
| 110 | 返回值 | `无法读取所选文件，它可能已被移动、删除或无权访问。` |
| 112 | 返回值 | `无法把文件复制进书库（\(reason)）。请检查设备可用空间后重试。` |
| 114 | 返回值 | `这个文件解压失败，可能已损坏或根本不是 EPUB。` |
| 116 | 返回值 | `这个文件不是有效的 EPUB（缺少 META-INF/container.xml）。` |
| 118 | 返回值 | `EPUB 解压成功，但读不出书籍信息，文件可能不完整。` |
| 121 | 返回值 | `这个文件包含 \(actual) 个条目，超过单本书 \(limit) 个的上限。正常的 EPUB 不会有这么多文件。` |
| 123 | 返回值 | `包内文件「\(name)」解压后有 \(Self.megabytes(bytes))，超过单个文件的上限。` |
| 125 | 返回值 | `这个文件解压后超过 \(Self.megabytes(bytes))，超出可处理范围。请换一个体积正常的版本。` |
| 127 | 返回值 | `包内「\(name)」的压缩比异常（约 \(Int(ratio))∶1），与正常电子书差异过大，已中止导入。` |
| 129 | 返回值 | `包内路径「\(name)」指向书库目录之外，已中止导入以保护设备上的其它文件。` |
| 131 | 返回值 | `包内含符号链接「\(name)」，EPUB 不应包含这类条目，已中止导入。` |
| 133 | 返回值 | `包内「\(name)」被密码加密，Mini Read 无法解开，也就无法显示正文。` |
| 135 | 返回值 | `这本书带有 DRM 版权保护（\(reason)），需要专用阅读器才能打开。Mini Read 不解密受保护的内容。` |
| 137 | 返回值 | `无法确定「\(file)」的文字编码（既不是 UTF-8 也不是 UTF-16），可能是一个损坏或不规范的 EPUB。` |
| 207 | 参数/字典值 | `调用方回退` |
| 220 | 调试日志 | `⚠️ 导入清理失败（\(context)）：\(url.lastPathComponent) — \(error.localizedD…` |
| 291 | 参数/字典值 | `解压失败` |
| 303 | 参数/字典值 | `缺 container.xml` |
| 323 | 参数/字典值 | `元数据解析` |
| 339 | 参数/字典值 | `未预期异常` |
| 391 | 参数/字典值 | `OPF 包文件` |

### Mini Read/Views/ReadingStats/ReadingStatsStyle.swift（29）

| 行 | 分类 | 字面量 |
|---|---|---|
| 32 | 返回值 | `\(minutes) 分` |
| 35 | 参数/字典值 | `\(hours) 小时` |
| 35 | 参数/字典值 | `\(hours) 小时 \(rest) 分` |
| 41 | 返回值 | `还需 \(minutes) 分` |
| 42 | 返回值 | `还需 \(minutes / 60) 小时` |
| 59 | 返回值 | `持平` |
| 64 | 其他 | `周一` |
| 64 | 其他 | `周三` |
| 64 | 其他 | `周二` |
| 64 | 其他 | `周五` |
| 64 | 其他 | `周六` |
| 64 | 其他 | `周四` |
| 64 | 其他 | `周日` |
| 71 | 其他 | `一` |
| 71 | 其他 | `三` |
| 71 | 其他 | `二` |
| 71 | 其他 | `五` |
| 71 | 其他 | `六` |
| 71 | 其他 | `四` |
| 71 | 其他 | `日` |
| 82 | 返回值 | `\(components.month ?? 0) 月 \(components.day ?? 0) 日` |
| 91 | 返回值 | `\(components.year ?? 0) 年 \(components.month ?? 0) 月` |
| 100 | 返回值 | `刚刚` |
| 103 | 返回值 | `\(minutes) 分钟前` |
| 106 | 返回值 | `\(hours) 小时前` |
| 109 | 返回值 | `\(days) 天前` |
| 110 | 返回值 | `\(days / 7) 周前` |
| 111 | 返回值 | `\(days / 30) 个月前` |
| 112 | 返回值 | `\(days / 365) 年前` |

### Mini Read/Views/Settings/设置分项/2 Library/存储管理.swift（25）

| 行 | 分类 | 字面量 |
|---|---|---|
| 32 | 返回值 | `原书文件` |
| 33 | 返回值 | `书籍内容` |
| 34 | 返回值 | `分页缓存` |
| 36 | 返回值 | `背景与头像` |
| 67 | 返回值 | `导入时保留的 EPUB 原件，删除书籍时会一并移除。` |
| 69 | 返回值 | `解压后的正文与插图，阅读必需，无法单独清理。` |
| 71 | 返回值 | `排版结果缓存，用于秒开已读章节。删除后重新翻页会自动重建。` |
| 73 | 返回值 | `你导入的字体文件，可在「文字排版 → 字体」中管理。` |
| 75 | 返回值 | `App 背景图历史与个人头像。` |
| 77 | 返回值 | `书籍信息、阅读进度与设置所在的数据库文件。` |
| 125 | 参数/字典值 | `存储管理` |
| 330 | 参数/字典值 | `设置记录条数` |
| 349 | 参数/字典值 | `书籍与资源` |
| 350 | 参数/字典值 | `缓存` |
| 351 | 参数/字典值 | `字体与数据库` |
| 364 | 其他 | `目录浏览器` |
| 436 | 其他 | `已自动清理缓存，释放 \(freed.storageFormatted)。` |
| 475 | 其他 | `已清除缓存，释放 \(freed.storageFormatted)。` |
| 476 | 参数/字典值 | `缓存已经是空的。` |
| 494 | 其他 | `已清理残留文件，释放 \(freed.storageFormatted)。` |
| 495 | 参数/字典值 | `没有可清理的残留文件。` |
| 585 | 参数/字典值 | `系统与其他` |
| 586 | 参数/字典值 | `可用` |
| 605 | 返回值 | `本 App 占用 \(appBytes.storageFormatted)` |
| 607 | 返回值 | `本 App 占用 \(appBytes.storageFormatted)，系统与其他占用 \(others.storageForma…` |

### Mini Read/App/StoreBootstrap.swift（23）

| 行 | 分类 | 字面量 |
|---|---|---|
| 53 | 返回值 | `Mini Read 无法打开书库数据库。你的书籍、书签和笔记仍保存在本机，没有被删除或修改。` |
| 55 | 返回值 | `连只读方式也无法打开书库：数据文件可能已损坏，或它来自一个只读模式下无法迁移的旧版本。Mini Read 不会擅自删除它——请先导出错…` |
| 204 | 其他 | `    含义: \(hint(for: swiftDataError))` |
| 216 | 返回值 | `store 无法加载。常见原因：文件损坏或不是 SQLite、权限 / 磁盘问题、迁移失败。底层说明见 Console 中 CoreD…` |
| 218 | 返回值 | `store 的 schema 版本比当前代码新：设备上装过更新的构建，又回退到旧版本。` |
| 220 | 返回值 | `store 的 schema 版本不在迁移计划里：检查 StoreMigrationPlan.schemas 是否漏了历史版本。` |
| 222 | 返回值 | `模型定义校验失败：通常是 @Model 上出现了 SwiftData 不支持的属性类型。` |
| 224 | 返回值 | `ModelConfiguration 重名。` |
| 226 | 返回值 | `配置引用的 schema 不在容器 schema 里。` |
| 228 | 返回值 | `store 文件名非法。` |
| 230 | 返回值 | `未归类的 SwiftDataError。` |
| 242 | 其他 | `Mini Read · 书库诊断报告` |
| 243 | 其他 | `生成时间: \(ISO8601DateFormatter().string(from: .now))` |
| 244 | 其他 | `App 版本: \(appVersion)（build \(buildNumber)）` |
| 245 | 其他 | `系统: \(ProcessInfo.processInfo.operatingSystemVersionString)` |
| 246 | 其他 | `设备: \(UIDevice.current.model)` |
| 247 | 其他 | `当前 schema 版本: \(CurrentStoreSchema.versionIdentifier)` |
| 251 | 参数/字典值 | `迁移计划版本: \(planVersions.joined(separator: ` |
| 252 | 其他 | `打开尝试: \(attempts) 次，其中失败 \(failures.count) 次` |
| 255 | 参数/字典值 | `store 文件（Application Support）:` |
| 258 | 其他 | `  （没有找到 default.store* 文件）` |
| 267 | 参数/字典值 | `── 第 \(failure.attempt) 次尝试 · \(failure.path == .current ? ` |
| 349 | 其他 | `[DEBUG 人为模拟] \(path.rawValue) 路径打开失败` |

### Mini Read/Models/ReadingStats/ReadingStatsEngine.swift（23）

| 行 | 分类 | 字面量 |
|---|---|---|
| 42 | 返回值 | `7 天` |
| 43 | 返回值 | `30 天` |
| 44 | 返回值 | `12 周` |
| 45 | 返回值 | `12 月` |
| 49 | 其他 | `近 \(title)` |
| 63 | 返回值 | `日` |
| 64 | 返回值 | `周` |
| 65 | 返回值 | `月` |
| 148 | 返回值 | `\(month)月` |
| 158 | 返回值 | `\(month) 月 \(day) 日` |
| 160 | 返回值 | `\(year) 年 \(month) 月 \(day) 日当周` |
| 162 | 返回值 | `\(year) 年 \(month) 月` |
| 344 | 其他 | `< 5 分` |
| 345 | 其他 | `5–15 分` |
| 346 | 其他 | `15–30 分` |
| 347 | 其他 | `30–60 分` |
| 348 | 其他 | `1 小时以上` |
| 462 | 其他 | `未知作者` |
| 801 | 其他 | `夜读型` |
| 802 | 其他 | `晨读型` |
| 803 | 其他 | `午后型` |
| 804 | 其他 | `晚间型` |
| 809 | 参数/字典值 | `均衡型` |

### Mini Read/Services/GitHub/GitHubAboutService.swift（19）

| 行 | 分类 | 字面量 |
|---|---|---|
| 245 | 返回值 | `许可证` |
| 329 | 返回值 | `网络不可用` |
| 331 | 返回值 | `请求超时` |
| 333 | 返回值 | `网络请求失败` |
| 335 | 返回值 | `GitHub 访问额度已用尽` |
| 337 | 返回值 | `GitHub 访问额度已用尽，约 \(time) 后恢复` |
| 339 | 返回值 | `找不到该内容` |
| 341 | 返回值 | `GitHub 返回异常（HTTP \(status)）` |
| 343 | 返回值 | `数据解析失败` |
| 345 | 返回值 | `已取消` |
| 347 | 返回值 | `未知错误` |
| 354 | 返回值 | `请检查网络连接后重试。` |
| 356 | 返回值 | `请稍后重试。` |
| 358 | 返回值 | `当前展示的是上次同步的内容，稍后会自动恢复。` |
| 360 | 返回值 | `项目可能已迁移或设为私有，也可能该文件已不在仓库中。` |
| 362 | 返回值 | `GitHub 返回了无法识别的数据，稍后再试。` |
| 366 | 返回值 | `请稍后重试。` |
| 675 | 参数/字典值 | `无法解析时间：\(raw)` |
| 682 | 调试日志 | `[About] 解码失败：\(error)` |

### Mini Read/View Model/ContentsPanelModel.swift（18）

| 行 | 分类 | 字面量 |
|---|---|---|
| 265 | 参数/字典值 | `无法打开这本书` |
| 266 | 参数/字典值 | `书库里的书籍文件不完整或已损坏，读不出它的内容结构。你可以重试一次，或把这本书从书库移除后重新导入。` |
| 274 | 参数/字典值 | `这本书没有可显示的正文` |
| 275 | 参数/字典值 | `书籍的正文文件为空，或其中所有文件都已丢失。建议从书库移除后重新导入这本书。` |
| 298 | 调试日志 | `[ViewModel] ⚠️ 无法打开 EPUB: \(url.lastPathComponent)` |
| 309 | 参数/字典值 | `这本书的目录无法使用` |
| 310 | 参数/字典值 | `读到了正文文件，但没能生成任何可跳转的章节。建议从书库移除后重新导入这本书。` |
| 324 | 调试日志 | `[ViewModel] 目录 \(toc.source.displayName)：\(toc.warnings.joined(sepa…` |
| 468 | 调试日志 | `[ViewModel] 首次打开，默认显示: \(firstSubChapter.src)` |
| 497 | 调试日志 | `[ViewModel] 进度自愈：按 lastReadSrc 补记 \(srcs.count) 个子章节` |
| 589 | 调试日志 | `[ViewModel] ⚠️ selectSubChapter: 找不到 id \(id)` |
| 597 | 调试日志 | `[ViewModel] 目录选中: \(sub.src)\(sub.anchor.map { ` |
| 611 | 调试日志 | `[ViewModel] ⚠️ selectBySrc: 找不到 src \(src)` |
| 644 | 调试日志 | `[ViewModel] ⚠️ markSubChapterRead: 找不到 id \(id)` |
| 780 | 调试日志 | `[ViewModel] ⚠️ 书签保存失败: \(error)` |
| 1086 | 其他 | `> 共 \(annotations.count) 处标注` |
| 1118 | 调试日志 | `[ViewModel] ⚠️ 标注保存失败: \(error)` |
| 1205 | 调试日志 | `[ViewModel] ⚠️ 持久化失败: \(error)` |

### Mini Read/Views/Settings/SettingSplit.swift（17）

| 行 | 分类 | 字面量 |
|---|---|---|
| 35 | 枚举 rawValue | `系统设置` |
| 36 | 枚举 rawValue | `阅读体验` |
| 37 | 枚举 rawValue | `书库管理` |
| 38 | 枚举 rawValue | `笔记与标注` |
| 39 | 枚举 rawValue | `其他` |
| 47 | 参数/字典值 | `通用设置` |
| 48 | 参数/字典值 | `个性化` |
| 52 | 参数/字典值 | `主题与色彩` |
| 53 | 参数/字典值 | `文字排版` |
| 54 | 参数/字典值 | `翻页与交互` |
| 55 | 参数/字典值 | `辅助功能` |
| 59 | 参数/字典值 | `视图与组织` |
| 60 | 参数/字典值 | `导入与格式` |
| 61 | 参数/字典值 | `存储管理` |
| 65 | 参数/字典值 | `高亮与标注` |
| 69 | 参数/字典值 | `性能优化` |
| 70 | 参数/字典值 | `关于与帮助` |

### Mini Read/Models/SettingsModels/SettingModel.swift（16）

| 行 | 分类 | 字面量 |
|---|---|---|
| 193 | 返回值 | `白天` |
| 194 | 返回值 | `夜间` |
| 195 | 返回值 | `护眼` |
| 196 | 返回值 | `羊皮纸` |
| 197 | 返回值 | `护眼绿` |
| 229 | 返回值 | `纸张纹理` |
| 256 | 返回值 | `跳过` |
| 257 | 返回值 | `保留两者` |
| 266 | 枚举 rawValue | `系统默认` |
| 267 | 枚举 rawValue | `宋体` |
| 268 | 枚举 rawValue | `黑体` |
| 274 | 返回值 | `系统默认` |
| 275 | 返回值 | `宋体` |
| 276 | 返回值 | `黑体` |
| 277 | 返回值 | `霞鹜文楷` |
| 346 | 调试日志 | `⚠️ 发现 \(persisted.count) 条 AppSettings 记录，已收敛为 1 条` |

### Mini Read/Views/Settings/设置分项/2 Library/BookMetadataEditor.swift（16）

| 行 | 分类 | 字面量 |
|---|---|---|
| 123 | 返回值 | `全部书籍 · \(books.count) 本` |
| 124 | 返回值 | `搜索结果 · \(filteredBooks.count) 本` |
| 187 | 参数/字典值 | `未填写作者与出版社` |
| 446 | 返回值 | `新选择的封面` |
| 447 | 返回值 | `EPUB 原始封面` |
| 448 | 返回值 | `当前封面` |
| 456 | 其他 | `书名` |
| 459 | 参数/字典值 | `必填` |
| 461 | 其他 | `书名不能为空` |
| 463 | 参数/字典值 | `未知作者` |
| 464 | 参数/字典值 | `出版社` |
| 464 | 参数/字典值 | `未知出版社` |
| 559 | 其他 | `未命名书籍` |
| 568 | 参数/字典值 | `未填写作者与出版社` |
| 650 | 其他 | `无法保存这本书的信息：\(error.localizedDescription)` |
| 675 | 其他 | `读不出这本书的原始信息，EPUB 内容可能已不完整。` |

### Mini Read/Views/Settings/设置分项/6 System/关于.swift（15）

| 行 | 分类 | 字面量 |
|---|---|---|
| 34 | 参数/字典值 | `关于与帮助` |
| 81 | 参数/字典值 | `当前版本` |
| 88 | 参数/字典值 | `最新发布` |
| 91 | 其他 | `可更新` |
| 101 | 其他 | `\(model.releaseCount) 个版本` |
| 140 | 参数/字典值 | `反馈与建议` |
| 145 | 参数/字典值 | `GitHub 仓库` |
| 231 | 返回值 | `\(count) 星标` |
| 237 | 返回值 | `最近更新 \(date.formatted(date: .abbreviated, time: .omitted))` |
| 251 | 返回值 | `正在从 GitHub 同步…` |
| 254 | 参数/字典值 | `同步失败` |
| 254 | 参数/字典值 | `同步失败，显示的是缓存内容` |
| 256 | 参数/字典值 | `尚未同步` |
| 256 | 参数/字典值 | `数据来自 GitHub` |
| 266 | 返回值 | `上次同步 \(last)` |

### Mini Read/Models/SettingsModels/ReadingBackground.swift（14）

| 行 | 分类 | 字面量 |
|---|---|---|
| 142 | 返回值 | `经典纸纹` |
| 143 | 返回值 | `羊皮纸` |
| 144 | 返回值 | `纸纹 0214` |
| 145 | 返回值 | `纸纹 0152` |
| 146 | 返回值 | `纸纹 0008` |
| 147 | 返回值 | `纸纹 0218` |
| 148 | 返回值 | `纸纹 0457` |
| 149 | 返回值 | `纸纹 0363` |
| 196 | 参数/字典值 | `净白` |
| 197 | 参数/字典值 | `米白` |
| 198 | 参数/字典值 | `宣纸` |
| 199 | 参数/字典值 | `松绿` |
| 200 | 参数/字典值 | `雾蓝` |
| 201 | 参数/字典值 | `夜读` |

### Mini Read/Models/UserDataModel/AnnotationStyle.swift（14）

| 行 | 分类 | 字面量 |
|---|---|---|
| 33 | 返回值 | `高亮` |
| 34 | 返回值 | `下划线` |
| 35 | 返回值 | `波浪线` |
| 36 | 返回值 | `删除线` |
| 64 | 返回值 | `黄色` |
| 65 | 返回值 | `绿色` |
| 66 | 返回值 | `蓝色` |
| 67 | 返回值 | `粉色` |
| 68 | 返回值 | `橙色` |
| 146 | 返回值 | `细` |
| 147 | 返回值 | `标准` |
| 148 | 返回值 | `粗` |
| 170 | 返回值 | `竖条` |
| 171 | 返回值 | `圆点` |

### Mini Read/Views/BookContentUI/UIkit Composer/PVC/VolumeKeyPager.swift（14）

| 行 | 分类 | 字面量 |
|---|---|---|
| 73 | 枚举 rawValue | `滑块` |
| 153 | 调试日志 | `🔊[setup] 启动：会话=\(didActivateSession ? ` |
| 154 | 参数/字典值 | `，保活=\(silentPlayer != nil ? ` |
| 155 | 其他 | `，基准 \(fmt(current))，滑块=查找中` |
| 223 | 调试日志 | `⚠️[setup] 多次重试仍未找到滑块：翻页检测照常（KVO 通道），` |
| 224 | 其他 | `但音量不会自动拨回；按键时会继续尝试补齐` |
| 250 | 调试日志 | `🔊[setup] 滑块就绪（重试 \(sliderRetryCount) 次后）：基准 \(fmt(base))（原始 \(fmt(c…` |
| 294 | 调试日志 | `🔊[\(channel.rawValue)] 音量 \(fmt(target)) → \(fmt(volume))` |
| 305 | 调试日志 | `⚠️ 滑块缺失：本次音量未拨回（检测与翻页不受影响）` |
| 332 | 调试日志 | `⚠️[setup] 音频会话激活失败 \(error)（音量键可能仍作用于铃声音量）` |
| 354 | 调试日志 | `⚠️[setup] 静音保活启动失败 \(error)` |
| 378 | 调试日志 | `🔊[setup] 音频中断结束，会话与保活已恢复` |
| 407 | 调试日志 | `🔊[setup] App 进入非活跃（控制中心等）：翻页已临时解绑，音量可正常调节` |
| 427 | 调试日志 | `🔊[setup] 回到活跃：解绑结束，基准重建为 \(fmt(referenceVolume))` |

### Mini Read/Views/Settings/设置分项/6 System/DevOptionLinks/ExperimentalFeatures.swift（14）

| 行 | 分类 | 字面量 |
|---|---|---|
| 103 | 返回值 | `统计中…` |
| 104 | 返回值 | `\(books.count) 本 · \(bookDataBytes.storageFormatted)` |
| 110 | 参数/字典值 | `\(books.count) 本书及其相关数据` |
| 110 | 参数/字典值 | `残留书籍数据` |
| 111 | 参数/字典值 | `体积统计中` |
| 111 | 参数/字典值 | `释放约 \(bookDataBytes.storageFormatted)` |
| 112 | 返回值 | `将清除 \(target)，\(size)。阅读进度、阅读时长与排版缓存会一并清空；导入的字体、App 背景图与设置保留。此操作无法撤销。` |
| 169 | 其他 | `正在清除，请稍候。` |
| 173 | 其他 | `没有需要清除的书籍数据。` |
| 217 | 其他 | `清除失败，书库数据未更改。请重试。` |
| 218 | 调试日志 | `❌ [ExperimentalFeatures] 批量删除失败：\(error)` |
| 235 | 其他 | `已删除 \(deletedCount) 本书及相关数据，释放 \(outcome.freed.storageFormatted)。` |
| 236 | 参数/字典值 | `已清除残留书籍数据，释放 \(outcome.freed.storageFormatted)。` |
| 239 | 其他 | `书籍记录已清除，但仍有 \(outcome.remaining.storageFormatted) 的文件或缓存未能删除。请重试。` |

### Mini Read/Services/FileFunctions/ZIPPreflight.swift（12）

| 行 | 分类 | 字面量 |
|---|---|---|
| 177 | 参数/字典值 | `（整包）` |
| 260 | 其他 | `归档尾部读取不完整` |
| 312 | 其他 | `中央目录异常膨胀（\(cdSize) 字节）` |
| 315 | 其他 | `中央目录偏移越界` |
| 331 | 其他 | `缺少 ZIP64 定位记录` |
| 341 | 其他 | `ZIP64 定位签名缺失` |
| 353 | 其他 | `ZIP64 结束记录缺失` |
| 357 | 其他 | `ZIP64 条目数溢出` |
| 376 | 其他 | `中央目录读取不完整` |
| 385 | 其他 | `中央目录条目签名错误` |
| 399 | 其他 | `中央目录条目越界` |
| 449 | 其他 | `中央目录条目数不一致（声明 \(directory.entryCount)，实读 \(entries.count)）` |

### Mini Read/Views/ReadingStats/ReadingStatsActivityCard.swift（12）

| 行 | 分类 | 字面量 |
|---|---|---|
| 50 | 参数/字典值 | `最近 84 天` |
| 87 | 其他 | `一` |
| 87 | 其他 | `三` |
| 87 | 其他 | `二` |
| 87 | 其他 | `五` |
| 87 | 其他 | `六` |
| 87 | 其他 | `四` |
| 87 | 其他 | `日` |
| 183 | 返回值 | `还没有阅读记录` |
| 184 | 返回值 | `有阅读 \(activeDays) 天 · 合计 \(StatsFormat.duration(totalSeconds))` |
| 189 | 参数/字典值 | `有阅读的天数` |
| 190 | 参数/字典值 | `合计时长` |

### Mini Read/Views/ReadingStats/ReadingStatsView.swift（12）

| 行 | 分类 | 字面量 |
|---|---|---|
| 206 | 参数/字典值 | `按周几 × 小时` |
| 221 | 参数/字典值 | `按阅读时长` |
| 243 | 参数/字典值 | `详细统计` |
| 244 | 参数/字典值 | `以下数据按所选范围统计` |
| 255 | 参数/字典值 | `详细统计` |
| 256 | 参数/字典值 | `以下数据按所选范围统计` |
| 307 | 参数/字典值 | `阅读趋势` |
| 317 | 参数/字典值 | `详细统计` |
| 318 | 参数/字典值 | `阅读趋势` |
| 361 | 其他 | `自 \(StatsFormat.monthYear(first)) 开始记录` |
| 364 | 其他 | `\(overview.activeDays) 天有阅读` |
| 366 | 其他 | `只在本机计算` |

### Mini Read/Views/Settings/设置分项/6 System/关于分项/更新日志.swift（12）

| 行 | 分类 | 字面量 |
|---|---|---|
| 60 | 其他 | `仓库里还没有发布版本。` |
| 83 | 参数/字典值 | `最新` |
| 86 | 参数/字典值 | `预发布` |
| 112 | 其他 | `最新发布` |
| 113 | 其他 | `预发布` |
| 114 | 其他 | `发布于 \(date)` |
| 178 | 参数/字典值 | `预发布` |
| 229 | 参数/字典值 | `在 GitHub 查看此版本` |
| 229 | 参数/字典值 | `查看完整变更` |
| 238 | 其他 | `列表` |
| 254 | 其他 | `详情` |
| 261 | 参数/字典值 | `⏎                ## 新增⏎                - 长按按**整句**选中，不跨段落⏎         …` |

### Mini Read/Models/SettingsModels/SettingsProfile.swift（11）

| 行 | 分类 | 字面量 |
|---|---|---|
| 47 | 参数/字典值 | `不支持的配置值类型` |
| 288 | 调试日志 | `⚠️ SettingsProfile 漏掉的 AppSettings 属性：\(missing.joined(separator: ` |
| 291 | 调试日志 | `⚠️ SettingsProfile 里存在 AppSettings 没有的属性：\(stale.joined(separator: ` |
| 294 | 调试日志 | `⚠️ SettingsProfile.retiredNames 里存在 AppSettings 没有的属性：\(unknownReti…` |
| 301 | 调试日志 | `⚠️ SettingsProfile.fields 与 retiredNames 重叠：\(overlap.joined(separa…` |
| 391 | 调试日志 | `⚠️ 配置文件解码失败：\(url.lastPathComponent)` |
| 407 | 参数/字典值 | `未命名配置` |
| 450 | 参数/字典值 | `导入的配置` |
| 511 | 其他 | `Vellium 配置` |
| 558 | 返回值 | `无法读取所选文件，请检查文件是否完整。` |
| 559 | 返回值 | `该文件不是有效的 Vellium 配置文件。` |

### Mini Read/Views/BookContentUI/UIkit Composer/PVC/MainViewController.swift（11）

| 行 | 分类 | 字面量 |
|---|---|---|
| 660 | 调试日志 | `🔊 音量键翻页开关：\(volumeKeyPager.isEnabled ? ` |
| 1442 | 调试日志 | `⚠️ 缓存零页，改走源码重排：\(src)` |
| 1482 | 调试日志 | `📕 检测到前置页（扉页+版权页）：\(src)` |
| 1562 | 调试日志 | `⚠️ [\(src)] 正文解析结果为空（既非良构也不含可提取块）` |
| 2916 | 调试日志 | `⚠️ 手势落在了页张背面，已回到正面：\(back.src) #\(back.pageIndex)` |
| 3582 | 参数/字典值 | `标注颜色` |
| 3604 | 参数/字典值 | `添加标注` |
| 3617 | 参数/字典值 | `编辑笔记` |
| 3631 | 参数/字典值 | `复制` |
| 3638 | 参数/字典值 | `分享` |
| 3668 | 参数/字典值 | `移除标注` |

### Mini Read/Services/TextPagelization/FrontMatter.swift（10）

| 行 | 分类 | 字面量 |
|---|---|---|
| 42 | 其他 | `出版` |
| 42 | 其他 | `出版社` |
| 42 | 其他 | `印刷` |
| 42 | 其他 | `发行` |
| 64 | 其他 | `版权` |
| 66 | 其他 | `在版编目` |
| 68 | 其他 | `书名` |
| 97 | 其他 | `版权` |
| 105 | 其他 | `版权` |
| 108 | 其他 | `书名` |

### Mini Read/Services/parseFunctions/EPUBNavigation.swift（10）

| 行 | 分类 | 字面量 |
|---|---|---|
| 63 | 返回值 | `spine 兜底` |
| 256 | 其他 | `spine 中没有可读的 XHTML 文档` |
| 298 | 其他 | `nav 文档中没有可用目录项` |
| 322 | 其他 | `NCX 中没有可用目录项` |
| 373 | 其他 | `nav 文档读取失败：\(url.lastPathComponent)` |
| 377 | 其他 | `nav 文档无法解析：\(url.lastPathComponent)` |
| 518 | 其他 | `未命名章节` |
| 543 | 其他 | `目录中有 \(dropped) 项指向阅读顺序之外的文件，已跳过` |
| 558 | 其他 | `第 \(entries.count + 1) 章` |
| 566 | 参数/字典值 | `第 \(index + 1) 章` |

### Mini Read/Views/Settings/设置分项/6 System/通用设置.swift（10）

| 行 | 分类 | 字面量 |
|---|---|---|
| 37 | 常量初值 | `Vellium 配置` |
| 74 | 参数/字典值 | `通用设置` |
| 223 | 返回值 | `\(profile.values.count) 项设置 · \(date)` |
| 248 | 其他 | `配置 \(index)` |
| 249 | 返回值 | `配置 \(index)` |
| 262 | 其他 | `保存配置文件失败：\(error.localizedDescription)` |
| 295 | 其他 | `删除配置文件失败：\(error.localizedDescription)` |
| 326 | 其他 | `导入失败：\(error.localizedDescription)` |
| 343 | 其他 | `导出配置文件失败：\(error.localizedDescription)` |
| 358 | 其他 | `导出失败：\(error.localizedDescription)` |

### Mini Read/Views/TabViews/Tabs.swift（10）

| 行 | 分类 | 字面量 |
|---|---|---|
| 116 | 参数/字典值 | `无法选择文件` |
| 153 | 调试日志 | `[ReaderRestore] 跳过：无活跃会话键（上次退出时不在阅读器里，或已被主动关闭）。` |
| 163 | 调试日志 | `[ReaderRestore] 未恢复：`restoreReaderOnLaunch` 关闭，已丢弃陈旧会话键。` |
| 174 | 调试日志 | `[ReaderRestore] 未恢复：会话键找不到对应书籍（已删/目录被清理），已丢弃陈旧键。` |
| 180 | 调试日志 | `[ReaderRestore] 命中：恢复阅读器《\(book.bookTitle)》。` |
| 203 | 参数/字典值 | `无法读取文件` |
| 204 | 参数/字典值 | `系统拒绝访问这个位置的文件。请把它移到「我的 iPhone」或 iCloud Drive 后再试。` |
| 262 | 参数/字典值 | `已在书库中` |
| 263 | 参数/字典值 | `《\(duplicate.bookTitle)》已经在书库里了，已跳过这次导入。` |
| 289 | 参数/字典值 | `书籍已解压到本地，但保存书库记录时出错：\(error.localizedDescription)` |

### Mini Read/Models/StoreSchema.swift（9）

| 行 | 分类 | 字面量 |
|---|---|---|
| 304 | 返回值 | `StoreMigrationPlan.schemas 为空：至少要有一个版本。` |
| 307 | 返回值 | `CurrentStoreSchema 指向 \(CurrentStoreSchema.self)，但计划里的最新版本是 \(latest)。` |
| 314 | 返回值 | `版本号没有严格递增：\(older) → \(newer)。` |
| 328 | 返回值 | `缺少迁移 stage：\(from.versionIdentifier) → \(to.versionIdentifier)。` |
| 337 | 返回值 | `版本 \(schema.versionIdentifier) 没有任何实体。` |
| 340 | 返回值 | `版本 \(schema.versionIdentifier)：models 有 \(schema.models.count) 个，实体…` |
| 348 | 返回值 | `版本 \(older.versionIdentifier) 与 \(newer.versionIdentifier) 形状完全相同：` |
| 349 | 其他 | `Core Data 会因校验和重复抛出 Duplicate version checksums 并 abort。` |
| 350 | 其他 | `请让版本号只出现在形状真正不同的地方。` |

### Mini Read/Views/ReadingStats/ReadingStatsHero.swift（9）

| 行 | 分类 | 字面量 |
|---|---|---|
| 110 | 参数/字典值 | `小时` |
| 125 | 返回值 | `读上几分钟，今天就会出现在这里` |
| 128 | 其他 | `本周 \(StatsFormat.duration(overview.weekSeconds))` |
| 129 | 其他 | `累计 \(StatsFormat.duration(overview.totalSeconds))` |
| 134 | 其他 | `读完 \(overview.finishedBooks) 本` |
| 203 | 其他 | `日均 \(StatsFormat.duration(average(days)))` |
| 219 | 其他 | `日均 \(StatsFormat.duration(average(days)))` |
| 246 | 返回值 | `最近 14 天还没有阅读记录` |
| 248 | 返回值 | `日均 \(StatsFormat.duration(average(days)))，最多的一天是 \(StatsFormat.day(…` |

### Mini Read/Views/BookContentUI/Eleganttocpanel.swift（8）

| 行 | 分类 | 字面量 |
|---|---|---|
| 302 | 参数/字典值 | `书签` |
| 303 | 参数/字典值 | `笔记` |
| 341 | 其他 | `\(title)，\($0) 个` |
| 441 | 参数/字典值 | `已展开` |
| 441 | 参数/字典值 | `已折叠` |
| 589 | 其他 | `未命名章节` |
| 593 | 其他 | `这一页没有可预览的文字` |
| 665 | 其他 | `未知作者` |

### Mini Read/Views/Settings/设置分项/1 Reading/文字排版.swift（8）

| 行 | 分类 | 字面量 |
|---|---|---|
| 38 | 参数/字典值 | `字间距` |
| 52 | 参数/字典值 | `行间距` |
| 61 | 参数/字典值 | `段落间距` |
| 160 | 其他 | `基准 \(Int(settings.fontSize))pt` |
| 427 | 参数/字典值 | `上边距` |
| 434 | 参数/字典值 | `下边距` |
| 441 | 参数/字典值 | `左边距` |
| 448 | 参数/字典值 | `右边距` |

### Mini Read/Models/UserDataModel/LibrarySortOption.swift（6）

| 行 | 分类 | 字面量 |
|---|---|---|
| 50 | 返回值 | `添加时间（最新）` |
| 51 | 返回值 | `添加时间（最早）` |
| 52 | 返回值 | `书名（A-Z）` |
| 53 | 返回值 | `书名（拼音）` |
| 55 | 返回值 | `进度（未读优先）` |
| 56 | 返回值 | `进度（已完成优先）` |

### Mini Read/Views/Settings/设置分项/6 System/关于分项/开源许可.swift（6）

| 行 | 分类 | 字面量 |
|---|---|---|
| 31 | 参数/字典值 | `本应用以 \(license.displayName) 发布。` |
| 40 | 参数/字典值 | `在 GitHub 查看 LICENSE` |
| 62 | 其他 | `正在读取依赖清单…` |
| 127 | 其他 | `请稍后重试。` |
| 237 | 其他 | `许可证：\(GitHubAboutError.map(error).errorDescription ?? ` |
| 243 | 其他 | `依赖清单：\(GitHubAboutError.map(error).errorDescription ?? ` |

### Mini Read/Views/BookContentUI/BookCard.swift（5）

| 行 | 分类 | 字面量 |
|---|---|---|
| 602 | 其他 | `找不到这本书的封面文件，无法保存。` |
| 609 | 其他 | `没有相册写入权限。请到「设置 → 隐私与安全性 → 照片」里允许本 App 添加照片。` |
| 621 | 其他 | `无法把封面写入相册。` |
| 776 | 返回值 | `未读，作者 \(author)` |
| 777 | 返回值 | `阅读进度 \(percentText)，作者 \(author)` |

### Mini Read/Models/SettingsModels/ImageCacheQuality.swift（4）

| 行 | 分类 | 字面量 |
|---|---|---|
| 32 | 返回值 | `低（省内存）` |
| 33 | 返回值 | `标准` |
| 34 | 返回值 | `高` |
| 35 | 返回值 | `高清（最清晰）` |

### Mini Read/Services/ImportedFontStore.swift（4）

| 行 | 分类 | 字面量 |
|---|---|---|
| 277 | 返回值 | `无法访问所选文件，请重试。` |
| 278 | 返回值 | `字体文件复制失败，请检查存储空间。` |
| 279 | 返回值 | `该文件不是有效的字体文件。` |
| 280 | 返回值 | `字体注册失败，文件可能已损坏或系统不支持该格式。` |

### Mini Read/Views/BookContentUI/UIkit Composer/TextRender/TextRenderView.swift（4）

| 行 | 分类 | 字面量 |
|---|---|---|
| 484 | 其他 | `笔记：\(item.quote)` |
| 487 | 其他 | `双击打开操作菜单，或用自定义动作编辑` |
| 491 | 参数/字典值 | `打开菜单` |
| 499 | 参数/字典值 | `复制原文` |

### Mini Read/Views/Settings/设置分项/1 Reading/阅读背景.swift（4）

| 行 | 分类 | 字面量 |
|---|---|---|
| 24 | 返回值 | `纸张纹理` |
| 80 | 参数/字典值 | `阅读背景` |
| 236 | 参数/字典值 | `设为阅读背景` |
| 503 | 参数/字典值 | `设为阅读背景` |

### Mini Read/Views/TabViews/HomeSections/ReadingStats.swift（4）

| 行 | 分类 | 字面量 |
|---|---|---|
| 127 | 参数/字典值 | `今天还没读` |
| 127 | 参数/字典值 | `连续 \(streak) 天` |
| 149 | 参数/字典值 | `本周还没读` |
| 224 | 参数/字典值 | `小时` |

### Mini Read/Models/SettingsModels/AppAppearance.swift（3）

| 行 | 分类 | 字面量 |
|---|---|---|
| 36 | 返回值 | `跟随系统` |
| 37 | 返回值 | `浅色` |
| 38 | 返回值 | `深色` |

### Mini Read/Models/SettingsModels/ReaderTextAlignment.swift（3）

| 行 | 分类 | 字面量 |
|---|---|---|
| 34 | 返回值 | `两端对齐` |
| 35 | 返回值 | `左对齐` |
| 36 | 返回值 | `居中` |

### Mini Read/Services/FileFunctions/EPUBContentProtection.swift（3）

| 行 | 分类 | 字面量 |
|---|---|---|
| 78 | 参数/字典值 | `META-INF/encryption.xml 无法解析` |
| 106 | 其他 | `未知算法` |
| 107 | 其他 | `未知资源` |

### Mini Read/Views/BookContentUI/AnnotationListView.swift（3）

| 行 | 分类 | 字面量 |
|---|---|---|
| 104 | 其他 | `（原文已变化）` |
| 109 | 其他 | `未命名章节` |
| 113 | 其他 | `笔记` |

### Mini Read/Views/BookContentUI/UIkit Composer/PVC/ChapterLRUCache.swift（3）

| 行 | 分类 | 字面量 |
|---|---|---|
| 35 | 其他 | `LRU capacity 必须大于 0` |
| 67 | 调试日志 | `♻️ LRU 淘汰章节: \(evicted)（当前缓存 \(dict.count)/\(capacity)）` |
| 89 | 调试日志 | `♻️ LRU 缩容淘汰章节: \(evicted)（当前缓存 \(dict.count)/\(capacity)）` |

### Mini Read/Views/BookContentUI/UIkit Composer/UITextVC/TextVC.swift（3）

| 行 | 分类 | 字面量 |
|---|---|---|
| 137 | 其他 | `第\(text)页` |
| 140 | 其他 | `正在计算页码` |
| 147 | 其他 | `章节：\(title)` |

### Mini Read/App/StoreFailureView.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 163 | 其他 | `第 \(item.attempt) 次尝试 · \(item.path == .current ? ` |
| 190 | 其他 | `日志导出失败：\(error.localizedDescription)` |

### Mini Read/Models/SettingsModels/PageTurnStyle.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 39 | 返回值 | `仿真翻页` |
| 40 | 返回值 | `连续滑动` |

### Mini Read/Services/FileFunctions/EPUBUnzipGuard.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 51 | 参数/字典值 | `第 \(fileIndex + 1) 个条目` |
| 82 | 参数/字典值 | `（整包）` |

### Mini Read/Services/FileFunctions/deleteDir.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 24 | 调试日志 | `✅ 已删除目录及其内容：\(path)` |
| 32 | 调试日志 | `❌ 删除目录失败：` |

### Mini Read/Services/StorageCleaner.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 73 | 调试日志 | `🧹 启动自动清理分页缓存：超限 \(bytes) 字节（上限 \(limitMB) MB）` |
| 97 | 调试日志 | `⚠️ [StorageCleaner] 跳过越界路径：\(path)` |

### Mini Read/Services/TextPagelization/ChapterRender.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 64 | 调试日志 | `⚠️ 版心尺寸非正（\(usableSize)），拒绝排版` |
| 107 | 调试日志 | `⚠️ 排版结果为零页，拒绝作为可上屏章节` |

### Mini Read/Services/TextPagelization/ChapterTypography.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 311 | 参数/字典值 | `［图片：\(alt)］` |
| 311 | 参数/字典值 | `［图片］` |

### Mini Read/Services/TextPagelization/ContentProvider.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 9 | 常量初值 | `⏎<?xml version='1.0' encoding='utf-8'?>⏎<html xmlns:epub="http://ww…` |
| 33 | 常量初值 | `⏎<?xml version='1.0' encoding='utf-8'?>⏎<html xmlns:epub="http://ww…` |

### Mini Read/Views/BookContentUI/AnnotationEditorView.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 152 | 其他 | `颜色` |
| 186 | 其他 | `样式` |

### Mini Read/Views/BookContentUI/ReaderLoadingView.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 176 | 参数/字典值 | `正在打开` |
| 176 | 参数/字典值 | `正在打开《\(trimmedTitle)》` |

### Mini Read/Views/BookContentUI/UIkit Composer/TextRender/ReaderAccessibilityText.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 113 | 其他 | `图片：\($0)` |
| 113 | 其他 | `插图` |

### Mini Read/Views/Settings/设置分项/2 Library/BookStorageListView.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 74 | 参数/字典值 | `书籍占用` |
| 99 | 返回值 | `「\(usage.source.title)」及其 \(usage.totalBytes.storageFormatted) 文件将被…` |

### Mini Read/Views/Settings/设置分项/6 System/个性化.swift（2）

| 行 | 分类 | 字面量 |
|---|---|---|
| 160 | 参数/字典值 | `个性化` |
| 408 | 调试日志 | `图片保存失败: \(error)` |

### Mini Read/Models/SettingsModels/AvatarImageStore.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 63 | 调试日志 | `[AvatarImageStore] 保存失败: \(error)` |

### Mini Read/Services/Search/ChapterSearch.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 99 | 其他 | `第 \(chapterNumber) 章` |

### Mini Read/View Model/AboutViewModel.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 120 | 其他 | `未知错误` |

### Mini Read/Views/BookContentUI/ReaderSearchSheet.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 301 | 其他 | `已索引 \(viewModel.searchProgress.indexed) / \(viewModel.searchProgres…` |

### Mini Read/Views/BookContentUI/UIkit Composer/TextRender/AnnotationState.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 142 | 调试日志 | `⚠️ [Annotation] \(snapshots.count - resolved.count) 处标注无法定位到当前正文（已保…` |

### Mini Read/Views/BookContentUI/UIkit Composer/UITextVC/CoverPageViewController.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 220 | 其他 | `《\(bookTitle)》封面` |

### Mini Read/Views/Settings/设置分项/1 Reading/翻页与交互.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 39 | 参数/字典值 | `翻页与交互` |

### Mini Read/Views/Settings/设置分项/1 Reading/阅读辅助.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 130 | 参数/字典值 | `辅助功能` |

### Mini Read/Views/Settings/设置分项/2 Library/导入与格式.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 46 | 参数/字典值 | `导入与格式` |

### Mini Read/Views/Settings/设置分项/2 Library/视图与组织.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 39 | 参数/字典值 | `视图与组织` |

### Mini Read/Views/Settings/设置分项/3 Notes/高亮与标注.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 111 | 参数/字典值 | `高亮与标注` |

### Mini Read/Views/Settings/设置分项/6 System/关于分项/RemoteMarkdown.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 113 | 其他 | `⏎            ## 新增⏎            - 支持 **跨页选区**，长按按整句选中⏎            - …` |

### Mini Read/Views/Settings/设置分项/6 System/性能优化.swift（1）

| 行 | 分类 | 字面量 |
|---|---|---|
| 26 | 参数/字典值 | `性能优化` |

## 5. 重新生成

```sh
swiftc -c -wmo -o /tmp/out.o -emit-localized-strings \
  -emit-localized-strings-path <dir> <所有 .swift>
```

`-typecheck` **不会**产出 `.stringsdata`，必须是真正的编译作业（`-c` / `-emit-object`）。
