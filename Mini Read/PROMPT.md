# Mini Read 未实现功能开发提示词

用途：把本文件中的单条提示词完整复制给 AI Agent，一次只执行一条。每条提示词都假设 Agent 首次接触项目，因此包含必要的背景、文件线索、验收标准和验证要求。

---

## 0. 全局约束（所有任务都必须遵守）

项目背景：SwiftUI + SwiftData，iOS 18.5+，Xcode 26；SPM 依赖 Kanna / SWXMLHash / ZipArchive。SwiftUI 负责外壳，阅读器正文走 UIKit 分页（`Views/BookContentUI/UIkit Composer`）。

工程约定：

1. 设置实例一律走 `modelContext.appSettings()`，不要从 `@Query settings[0]` 取。
2. `AppSettings` 新增持久化属性必须同步补 `SettingsProfileSchema.fields` 与 `resetToDefaults()`；DEBUG 守卫会点名漏项。
3. 触觉反馈只经 `Haptics` / `triggerHaptic`，调用点不要再判断开关。
4. 本地身份（头像 + 昵称）在 `AvatarImageStore`，用 UserDefaults / Documents，不进 SwiftData。
5. 阅读会话标记走 `ReaderSessionStore`（UserDefaults 键 `MiniRead.activeReaderBookKey`）：
   - `BookContentView.onAppear` 记开；
   - `closeReader()` / 错误页关闭 / 删书时清；
   - 清键**不能**挂 `onDisappear`——它分不清「读者关了」和「子树被拆了」。
6. `UIPageViewController.setViewControllers` 的页数只认容器**实际**书脊 `appliedDoublePageSpread`，不要按 `isRegular`：两者在尺寸类切换/容器刚重建时可不同，传错会抛 `NSInvalidArgumentException` 打死进程。
7. 优先复用已有实现，禁止无关重构。不要为了炫技过度设计；不要新开一套与现有体系平行的架构。
8. 遵守 Apple HIG：内容优先、可预测、包容性（VoiceOver / Dynamic Type / Reduce Motion）、反馈克制、失败可恢复。
9. 所有涉及持久化 schema 的改动都必须考虑旧库兼容；不要直接删字段或改类型。
10. 每次完成后必须说明：改了哪些文件、为什么、验证结果、剩余风险。不要自行提交 git。

本机验证配方（xcodebuild 常因 `sandbox-exec: sandbox_apply: Operation not permitted` 失败）：

```bash
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
prod=$(ls -d ~/Library/Developer/Xcode/DerivedData/Mini_Read-*/Build/Products/Debug-iphonesimulator | head -1)
map="$prod/../../Intermediates.noindex/ZipArchive.build/Debug-iphonesimulator/ZipArchive.build/ZipArchive.modulemap"
inc="$prod/../../SourcePackages/checkouts/ZipArchive/SSZipArchive/include"
files=("${(@f)$(python3 - <<'PY'
import os
root='/Users/piednes/Documents/Projects/MiniReadProject/Mini Read/Mini Read'
for dp,dns,fns in os.walk(root):
    dns[:]=[d for d in dns if d not in ('.build','.git')]
    for fn in fns:
        if fn.endswith('.swift'): print(os.path.join(dp,fn))
PY
)}")
swiftc -typecheck -swift-version 5 -enable-bare-slash-regex \
  -Xfrontend -disable-sandbox -default-isolation MainActor \
  -sdk "$sdk" -target arm64-apple-ios18.5-simulator \
  -I "$prod" -Xcc -fmodule-map-file="$map" -Xcc -I"$inc" "${files[@]}"
```

基线：当前 128 个 Swift 文件，类型检查 0 error，17 条既有源码 warning。任务完成后 error 必须为 0，且不应新增 warning。

---

## 1. 推荐执行顺序与依赖

1. **P0-4**（迁移与隐私清单）→ 先建立数据安全底盘。
2. **P0-3**（characterOffset）→ 搜索跳转和位置恢复都依赖稳定字符锚点。
3. **P0-1**（搜索）与 **P0-2**（Accessibility）→ 都会改阅读器 UI，建议串行，避免冲突。
4. **P0-5**（导入加固）。
5. **P1-1**（设置清理）→ 会改 AppSettings 字段表，最好在 P1-2 之前。
6. **P1-2**（外观与统计）→ **P1-3**（会话恢复晋升）→ **P1-5**（搜索入口与面板重做 + SearchTabView 重写，只依赖 P0-1 的服务层）→ **P1-4**（测试 target）。
7. **P2-1**、**P2-2** 最后做，属于体验与维护优化。

---

# P0 提示词

## P0 · 1 章节内搜索 → 全书索引

> 注：本条的服务层（`Services/Search/`、索引器、跳转与临时高亮链路）已完成；UI 层（搜索按钮位置、面板呈现方式）已由 **P1-5** 重做——按钮移入 `BookContent` 浮动控件**左上方**，全部搜索 UI 收进一张 **sheet**。做 P1-5 时以 P1-5 的任务与验收为准，服务层与本条的验收口径仍然有效。

```text
你是资深 iOS 开发者，精通 SwiftUI、UIKit、Swift Concurrency 与电子书排版。请为 Mini Read 实现正文搜索功能，只做这一件事，不做无关重构。

背景：
- 当前只有书架/元数据搜索：Mini Read/Views/TabViews/TabScreens.swift:194-247。
- Mini Read/Services/TextPagelization/ChapterHTMLParser.swift 的注释声称产物可供「全书搜索」消费，但实际没有任何消费方。
- 正文渲染在 Mini Read/Views/BookContentUI/UIkit Composer/TextRender/TextRenderView.swift，由 ChapterLayout/ChapterPageSequence 负责分页；阅读器容器是 MainViewController.swift。
- 已有 ChapterLRUCache 与 PaginationCache，章节级缓存不应重复造轮子。
- P0-3 会补 PageProgress.characterOffset；本任务先按现有 blockOffset / src / pageIndex 做跳转，后续可平滑升级。

任务：
1. 先实现「章节内搜索」，不要一上来就做全书并行索引：
   - 在服务层新增轻量搜索组件，输入关键词与当前章节的结构化文本，输出命中列表。
   - 复用 ChapterHTMLParser 的段落/块结构与 blockOffsets，不要从渲染后的 NSAttributedString 反推。
   - 支持中文关键词子串匹配、大小写不敏感、空白/标点归一化即可，不要求完整分词。
   - 结果模型至少包含：src、chapterTitle、blockOffset、pageIndex、上下文摘要、命中 range。
2. 在阅读器外壳加搜索入口与结果面板：
   - 输入框、结果列表、上一处/下一处、无结果态、清空。
   - 每条结果显示章节名、页码、上下文；上下文中的命中词要有视觉区分。
   - 所有控件补 accessibilityLabel / accessibilityHint，结果列表 VoiceOver 可读。
3. 点击结果跳转：
   - 用现有锚点跳转链路打开对应章节并落到命中位置。
   - 命中处做临时高亮覆盖，不写入 ReaderAnnotation，不产生书签/笔记。
   - 切换关键词、关闭面板、换书时清理临时高亮。
4. 章节内稳定后再扩全书：
   - 后台逐章扫描，使用 Task + 代次号支持取消；换书、改排版、书被删除时作废旧索引。
   - 索引只驻留必要字段，不要缓存整本富文本。
   - 全书搜索结果按章节顺序排列，点击后仍能落到具体页与命中位置。

验收标准：
- 输入关键词能列出章/页码/上下文。
- 点击结果能落到命中位置并高亮。
- 无结果、空关键词、超长关键词、特殊字符不崩溃。
- 搜索过程中关闭阅读器或切书不崩溃、不留旧高亮。
- VoiceOver 能朗读输入框与每条结果；Reduce Motion 下无强制动画。

禁止：
- 不要把搜索结果持久化成标注。
- 不要改动 EPUB 源文件。
- 不要另建一套与 ChapterHTMLParser/ChapterLayout 平行的文本解析体系。

完成后运行全局类型检查，报告改动文件、验证结果和已知边界。
```

---

## P0 · 2 正文 VoiceOver 元素与 Dynamic Type

```text
你是资深 iOS 开发者与无障碍设计实践者。请为 Mini Read 阅读器正文补上 VoiceOver 与 Dynamic Type 支持，只做这一件事。

背景：
- Mini Read/Views/BookContentUI/UIkit Composer/TextRender/TextRenderView.swift:88 设置 isAccessibilityElement = false，正文在 :121 通过 draw 自绘，:325 的 accessibilityElements 目前只含标注元素。
- 全工程没有 UIContentSizeCategory 消费；AppSettings.fontSize 是独立数值，系统字号变化不会触发正文重排。
- 正文绘制依赖 ChapterLayout / ChapterTypography 生成的块与行几何信息；AnnotationDrawing 与标注点击区也在同一视图里，不能破坏现有选区与标注交互。

任务：
1. VoiceOver：
   - 把正文按段落/行暴露为 accessibilityElements，label 为真实文本，frame 使用现有排版几何。
   - 保留页码、章节标题、标注元素的无障碍信息；不要把所有文本塞进一个巨型元素。
   - 处理标注覆盖区域：VoiceOver 焦点与命中测试不要互相抢。
   - 给标签合适的 accessibilityTraits，例如标题/链接（若链接当前被拍平为文本，先保持文本语义，不要顺手改链接系统）。
2. Dynamic Type：
   - 定义清晰的字号策略：AppSettings.fontSize 作为基准字号，系统 UIContentSizeCategory 作为缩放因子；不要把两者简单相加。
   - 监听 contentSizeCategoryDidChangeNotification，在当前 MainActor 上重算 ChapterTypography 与分页。
   - 重排后保留当前阅读位置：优先用 P0-3 的 characterOffset；在 P0-3 未落地时退化为章节内最近锚点/pageIndex。
   - 更新页码显示、进度上报与缓存代次，不要出现「正文变了但页码没变」。
3. 性能：
   - accessibilityElements 按需生成或缓存，避免在每次 draw 里重建整章元素。
   - AX5/AX11 等极端字号下要能滚动/翻页，不允许文本被裁掉或布局死循环。

验收标准：
- VoiceOver 可从章节标题读到正文段落，标注元素仍可访问。
- 系统字号改变后正文尺寸跟随变化，分页与页码同步更新。
- Dynamic Type 与用户自定义字号同时存在时行为可解释，不会互相覆盖成不可读字号。
- 选区、长按、标注点击无回归；类型检查 0 error，不新增 warning。

禁止：
- 不要把正文改成 UIWebView/WKWebView。
- 不要为了 Accessibility 重写整个阅读器；优先给现有自绘层补 accessibilityElements。

完成后运行全局类型检查，并说明在 AX5/AX11 下如何验证。
```

---

## P0 · 3 PageProgress 增加 characterOffset 与旧数据迁移

```text
你是资深 iOS 开发者，熟悉 SwiftData 轻量迁移与阅读器位置恢复。请修复 PageProgress 的阅读位置锚点问题，只做这一件事。

背景：
- Mini Read/Views/BookContentUI/UIkit Composer/PVC/PageProgressModel.swift:8-21 的注释明确写了「页号 + 字符锚点」，但 :34-44 的实体只有 pageIndex。
- 书签 Bookmark.swift 与 ReaderAnnotation.swift 已经是字符偏移口径；ChapterLayout 已有锚点偏移解析能力。
- 当前改字号/边距/旋转后冷启动只按 pageIndex 恢复，会落到错误位置。

任务：
1. 给 PageProgress 增加 characterOffset 持久化字段：
   - 优先用 Optional Int，默认 nil，旧记录轻量迁移后保持 nil。
   - 保留 pageIndex 作为兜底与现有消费方的只读口径，不要删除。
   - 更新 init 默认值与所有写入点。
2. 写入侧：
   - 在 MainViewController 上报可见页进度时，同步记录当前可见页首个字符在章节内的偏移。
   - 偏移来源复用 ChapterLayout 的 blockOffsets / 锚点映射，不要新算一套。
   - 双页模式按左页作为进度锚点，与现有 pageIndex 口径一致。
3. 恢复侧：
   - 冷启动恢复时若 characterOffset 有效，用 ChapterLayout 在当前分页结果上反解页下标。
   - 反解失败或旧记录 characterOffset 为 nil 时，回退 pageIndex。
   - 恢复后上报的页码要与实际展示页一致。
4. 兼容：
   - 不要求用户清库；旧 store 打开后必须能继续读写。
   - 如果历史里有重复 PageProgress（同 bookKey + src），选择 updatedAt 最新的一条或做去重，避免恢复歧义。

验收标准：
- 改字号/旋转后冷启动仍回到原句，而不是原来的页序号。
- 旧库无 characterOffset 时仍能按 pageIndex 恢复到接近位置，不崩溃。
- 新旧迁移实测：用旧 schema store 打开新代码，Progress 不丢；再用新代码写入，重开仍正常。
- 类型检查 0 error；如有 harness 断言，请覆盖 nil/越界/重复记录。

禁止：
- 不要删除 pageIndex。
- 不要把字符偏移写进 AppSettings 或 UserDefaults；它属于书级进度数据。

完成后运行全局类型检查，报告迁移验证方式。
```

---

## P0 · 4 SwiftData SchemaVersion / MigrationPlan 与容器失败降级

```text
你是资深 iOS 开发者，负责 SwiftData 持久化稳定性与上架合规。请为 Mini Read 建立显式 schema 迁移与容器失败降级，并补齐隐私清单，只做这一件事。

背景：
- Mini Read/App/TheNewVelliumApp.swift:72-88 直接由当前 model 创建 ModelContainer，失败即 fatalError。
- 历史上多次依赖 SwiftData 轻量迁移；当前没有显式 SchemaVersion / MigrationPlan。
- 工程含 Kanna / SWXMLHash / ZipArchive 三个 SPM 依赖；Mini-Read-Info.plist 只注册 UIAppFonts，没有 PrivacyInfo.xcprivacy。

任务：
1. 建立显式版本与迁移计划：
   - 定义当前 SchemaVersion 与至少一条可演进的 MigrationPlan（V1 → V2，即使初始 stage 为空也要留出结构）。
   - 把 TheNewVelliumApp 的容器创建改为使用 MigrationPlan。
   - 保留现有轻量迁移能覆盖的字段变化；不要改变现有数据语义。
2. 容器失败降级：
   - 捕获 ModelContainer 创建错误，记录可诊断信息。
   - 给出可操作的 SwiftUI 错误页，例如「重启 App」「导出错误日志」「保留数据并进入只读书库」，不要再 fatalError。
   - 错误页要有明确 accessibilityLabel 与按钮语义。
3. 隐私清单：
   - 新建 PrivacyInfo.xcprivacy 并加入 target membership。
   - 按工程实际使用的 Required Reason API 声明；不要臆造未使用的 API。
   - 如果 UserDefaults 等 API 需要 required reason，按 Apple 当前规则填写；依赖库的隐私清单以官方声明为准，不要乱写第三方数据收集。

验收标准：
- 旧版本 store 能升级到新代码，书、书签、标注、设置值保留。
- 人为制造容器创建失败时进入错误页，进程不崩溃。
- 构建产物中包含 PrivacyInfo.xcprivacy。
- 类型检查 0 error，不新增 warning。

禁止：
- 不要在迁移里静默删用户数据。
- 不要为了「一步到位」把已有 61 个设置字段重建一遍。

完成后运行全局类型检查，并说明如何做旧库升级实测。
```

---

## P0 · 5 EPUB 导入加固

```text
你是资深 iOS 开发者，熟悉 EPUB/ZIP 安全与 Swift Concurrency。请加固 Mini Read 的 EPUB 导入流程，只做这一件事。

背景：
- Mini Read/Services/FileFunctions/epubImpoter.swift 当前直接整包解压，缺少条目数、总解压体积、压缩比、路径穿越校验。
- XML 解析在 ContainerDocument.swift、OPF/OPFDocument.swift、NCXDocument.swift 中倾向硬编码 UTF-8，UTF-16 合规 EPUB 会失败。
- 加密/DRM 书可能解压成功但正文不可用，当前没有明确用户提示。
- 导入已有 SHA-256 去重、串行队列、staging 与结构化错误，必须保留。

任务：
1. ZIP 预检与解压边界：
   - 用 ZipArchive 读取 central directory，限制条目数、单文件解压大小、总解压大小、压缩比。
   - 拒绝绝对路径、包含 .. 的路径、盘符、符号链接条目；目标路径必须规范化后仍位于 staging 目录内。
   - 超限或校验失败时中止导入、删除 staging 目录，返回结构化错误。
2. XML 编码嗅探：
   - 根据 BOM、XML 声明/meta  charset、前若干字节判断 UTF-8 / UTF-16LE / UTF-16BE，再交给 Kanna / SWXMLHash。
   - 嗅探失败时给出明确错误，不要默默按 UTF-8 解析成乱码。
3. DRM/加密：
   - 检测 META-INF/encryption.xml 或常见加密标记；确认无法解密时返回明确的用户可理解错误。
   - 不要尝试破解 DRM，也不要留下半可用书。
4. 导入错误展示：
   - 错误页/提示区分「格式不支持」「重复书」「体积超限」「疑似恶意包」「已加密/DRM」「XML 编码错误」。
   - 所有失败路径都要清理临时文件，不留孤儿目录。

验收标准：
- 恶意 EPUB（zip 炸弹、路径穿越、超多条目）被拒绝且不留残留。
- UTF-16 编码的合规 EPUB 能完成解析与导入。
- DRM 书给出明确提示，不会显示为可正常阅读。
- SHA-256 去重与「保留两者」逻辑不变。
- 类型检查 0 error。

禁止：
- 不要替换 ZipArchive 依赖。
- 不要改动已有书库目录结构。

完成后运行全局类型检查，说明恶意样例与 UTF-16 样例如何验证。
```

---

# P1 提示词

## P1 · 1 设置字段逐一「接通或下线」

```text
你是资深 iOS 开发者，负责设置系统的一致性治理。请清理 Mini Read 的悬空设置字段，只做这一件事。

背景：
- AppSettings 有 61 个持久化字段，SettingsProfileSchema.fields 与 resetToDefaults() 已同步覆盖。
- 但约二十个字段只有写入/展示、没有真实消费：
  - 模型外零引用：currentTheme、customBackgroundColor、customTextColor、customLinkColor、customSelectionColor、followSystemAppearance、listViewStyle、storageLocation、dateFormat；textAlignment 只有 UIKit label 的同名命中，没有正文消费。
  - 仅设置页自身使用：libraryViewMode、preloadPages、imageCacheQuality、appLanguage、developerMode、三个深色背景变体；cacheSizeLimit/autoCleanCache 只服务存储管理页自身。
- 用户信任来自「设置项说了就算数」；当前最系统性问题就是承诺未兑现。

任务：
1. 先做字段审计表：字段名 → 设置 UI 位置 → 读取点 → 决策（接通 / 下线 / 保留为兼容占位）。
2. 优先接通：
   - textAlignment：若排版支持左/居中/两端对齐，接到 ChapterTypography；如果只做两端对齐就下线该控件。
   - preloadPages：接到 MainViewController 的预取逻辑，替换写死的 ±1/+2。
   - imageCacheQuality / 缓存档位：接到封面与图片缓存层，或合并为一个清晰档位。
   - 旧主题字段：如果 ReadingBackground 已经取代它们，就明确下线旧字段，不要两套并存。
3. 下线规则：
   - 删除设置 UI 控件；从 AppSettings、resetToDefaults()、SettingsProfileSchema.fields 同步移除。
   - 对配置导入导出保留兼容：旧 key 可被识别并忽略或映射到新字段，不要因为旧文件含未知项就整体失败。
   - 不要删除用户书库数据；只清理设置偏好。
4. 保持 DEBUG 字段守卫有效；新增/删除字段后必须跑一次字段覆盖检查。
5. 更新相关设置页文案，避免继续承诺不存在的行为。

验收标准：
- 设置页不再出现无效果控件。
- 字段表、resetToDefaults()、读取点一一对应。
- 配置导出 → 清空 → 导入 round-trip 后，接通的偏好恢复正确。
- 类型检查 0 error，DEBUG 守卫通过。

禁止：
- 不要一次性删掉所有「看起来没用」的字段而不给迁移说明。
- 不要新增没有下游消费者的设置。

完成后运行全局类型检查，并附上字段审计表。
```

---

## P1 · 2 解除强制深色并统一统计口径

```text
你是资深 iOS 开发者与产品设计师，熟悉 Apple HIG 的 Light/Dark 外观与数据一致性。请修复 Mini Read 的外观偏好与统计口径问题，只做这一件事。

背景：
- Mini Read/App/TheNewVelliumApp.swift:95 写死 .preferredColorScheme(.dark)，架空 AppSettings.followSystemAppearance 与「个性化」页的浅色分支。
- 首页统计 Mini Read/Views/TabViews/HomeSections/ReadingStats.swift 自算今日/周分钟，与 Models/ReadingStats/ReadingStatsEngine.swift 的聚合口径独立；首页 streak 算了不显示，「30d avg」却配 WEEK 卡。
- ProfileSheet.swift 的统计卡点击只震动不跳转，最长连续天数算了不显示。

任务：
1. 外观：
   - 移除全局强制深色。
   - 让 followSystemAppearance / 显式浅色 / 显式深色三种偏好真实生效；用 root 层 preferredColorScheme 或等价 SwiftUI 方式。
   - 阅读器纸面主题仍由 ReadingBackground 独立控制，不要被系统外观覆盖成不可读组合。
   - 检查所有硬编码深色文字/卡片，在系统浅色下保持对比度。
2. 统计：
   - 首页、个人页、统计详情统一调用 ReadingStatsEngine 的同一组函数。
   - 修复「30d avg」与 WEEK 卡不匹配；明确展示当前范围与口径。
   - 展示 streak，统计卡点击要跳转到对应详情或明确禁用；不要只震动。
   - 给数字和单位补 accessibilityLabel，例如「本周阅读 123 分钟」。

验收标准：
- 系统浅色/深色切换可见，设置页偏好切换即时生效。
- 首页与统计页的今日分钟、本周分钟、连续天数一致。
- VoiceOver 能读清统计含义；系统浅色下无低对比度文字。
- 类型检查 0 error。

禁止：
- 不要在首页再造一套统计引擎。
- 不要为了浅色模式把阅读器纸张纹理全部重写。

完成后运行全局类型检查，并说明浅/深色与 AX 大字号下的检查点。
```

---

## P1 · 3 会话恢复从实验性晋升为稳定开关

```text
你是资深 iOS 开发者，负责阅读会话可靠性。请完成 Mini Read 阅读会话恢复的真机回归、功能晋升与多场景配置对齐，只做这一件事。

背景：
- Models/UserDataModel/ReaderSession.swift 只记未主动关闭的书键；清键不挂 onDisappear，只在主动关闭/错误页/删书时清。
- Views/TabViews/Tabs.swift:133-160 冷启动按 AppSettings.restoreReaderOnLaunch 决定是否恢复；开关目前在 ExperimentalFeatures.swift:57-59，默认 false。
- 11/28 工作记录称已关闭多场景，但当前工作区 project.pbxproj:272,309 仍为 INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES，Mini-Read-Info.plist 也没有对应 scene manifest。不能把记录当现实。

任务：
1. 真机回归四条路径（iPad mini A17 Pro 优先）：
   - 阅读中切后台被回收 → 冷启动回到同一本书同一位置；
   - 分屏/台前调度导致尺寸类变化 → 阅读器不自己关闭，且不崩溃；
   - 切书 → 新书键覆盖旧书键，旧书退场回调不误清；
   - 删书 → 清键，冷启动回书库。
2. 通过后把开关从「性能优化 → 实验性功能」移到稳定设置区（如「阅读辅助」）；是否把默认值改为 true 要在交付说明里明确建议，不要悄悄改。
3. 对齐多场景配置：
   - 按产品意图决定单场景还是多场景，并让 Info.plist 与工程生成设置一致。
   - 若沿用之前「单场景」意图，要关闭生成并把显式 manifest 写入 Info.plist；否则删除误导性记录。
4. 补充可诊断日志：恢复命中/未命中原因只写 DEBUG，不打用户隐私内容。

验收标准：
- 四条真机回归全部通过；至少有崩溃日志/截图证据。
- 工程配置与代码/文档记录一致。
- 开关位置符合用户预期；关闭时清键但不丢进度。
- 类型检查 0 error。

禁止：
- 不要把清键逻辑改回 onDisappear。
- 不要改 ReaderSessionStore 的 key 命名，除非同时做迁移。

完成后运行全局类型检查，并列出真机回归证据。
```

---

## P1 · 4 增加最小测试 target

```text
你是资深 iOS 开发者，负责工程可回归性。请为 Mini Read 增加最小 iOS Unit Test target，并覆盖核心纯函数，只做这一件事。

背景：
- 工程当前只有一个 application target，没有 unit / UI test。
- 解析器、锚点、分页偏移、设置字段守卫、阅读会话标记都已有可测试逻辑，但历史 harness 没沉淀进仓库。
- 后续 P0/P1 会改这些区域，必须先有回归网。

任务：
1. 在 Xcode 工程中新增 iOS Unit Test target，加入现有 scheme；不要一开始加 UI test。
2. 先覆盖以下纯函数/边界：
   - EPUBNavigation：nav / NCX / spine 兜底，fragment 保留，路径归一化。
   - 目录锚点：带编码的 fragment、分组项继承 fragment、无 fragment。
   - ChapterLayout：blockOffset → pageIndex 的边界与越界。
   - SettingsProfileSchema：字段数量与 AppSettings 属性一一对应；恢复默认值覆盖全部字段。
   - ReaderSessionStore：markOpen / clear(bookKey:) / clearStale() / 换书不误清。
3. 若 P0-1 / P0-3 已完成，补充：
   - 章节搜索的空关键词、中文子串、上下文裁剪；
   - PageProgress characterOffset 恢复与 pageIndex 回退。
4. 测试不要依赖网络、真机或具体用户数据；夹具放 test bundle。
5. 提供一条可脚本化运行命令；注意本机 xcodebuild 可能受沙箱限制，至少保证 target 在工程中可运行。

验收标准：
- 新增测试 target 存在且 scheme 可选中。
- 所有测试通过；失败时能定位到具体模块。
- 测试不修改 App 容器、不污染用户书库。
- 类型检查 0 error。

禁止：
- 不要为了测试重写业务逻辑。
- 不要引入大量第三方测试框架；优先 XCTest。

完成后报告测试数量、通过数与运行命令。
```

---

## P1 · 5 搜索入口与面板重做 + SearchTabView 重写

```text
你是资深 iOS 开发者，精通 SwiftUI 呈现链路（sheet / fullScreenCover）与阅读器交互。请重做 Mini Read 的正文搜索 UI 并重写 SearchTabView，只做这一件事，不做无关重构。

背景：
- P0-1 已完成搜索服务层（Services/Search/SearchText、ChapterSearch、ReaderSearchIndexer）与阅读器侧宿主（MainViewController 的 ReaderSearchHost、navigateTo 的 highlightLength、ChapterLayout.searchHighlight 临时高亮），这些是稳定的，本次不要动。
- P0-1 的 UI 层（搜索按钮挂在浮动按钮组内、iPad 浮层 / iPhone sheet 两套呈现）已废弃待重做。当前 BookContent.swift 浮动控件只有书签 / 目录 / 关闭三个按钮（iPad 右上、iPhone 底部）。
- SearchTabView（Views/TabViews/TabScreens.swift）目前用 NavigationLink 把 BookContentView push 进导航栈开书；书卡（BookCard）与合集（CollectionDetail）都用 fullScreenCover 开书，入口口径要统一。
- ContentsPanelViewModel 已有完整搜索状态机（attachSearchHost / beginSearch / endSearch / updateSearchQuery / searchImmediately / jump(to:) / selectAdjacentSearchHit(offset:) / searchState / searchProgress / selectedSearchHitID），直接复用，不要另起一套。
- PageViewControllerRepresentable 已有 onSearchHostReady 回调（makeUIViewController 里交出 ViewController 作 ReaderSearchHost），当前无人接线到 attachSearchHost，本次要接上。

任务：
1. 重写 SearchTabView：
   - 改用 fullScreenCover(item:) 呈现 BookContentView 开书，与书卡 / 合集入口一致；不再用 NavigationLink push。
   - 保留按书名 / 作者 / 出版社过滤的元数据搜索、空态与无结果态、可访问性。
2. 阅读器搜索按钮：
   - 在 BookContent.swift 的浮动控件中新增搜索按钮（SF Symbol magnifyingglass），固定放「左上方」：iPad 与 iPhone 都在顶部行的最左侧，与右侧按钮组共用同一可见性策略（点击纸面切换、自动隐藏延迟等现有行为不变）。
   - 补 accessibilityLabel / accessibilityHint。
3. 搜索 UI 全部收进一张 sheet：
   - 点击搜索按钮以 .sheet 呈现；输入框、清空、结果列表、上下文命中高亮、上一处/下一处、初始/搜索中/无结果/有结果四态、索引进度、关闭全部在这一张 sheet 里。
   - 结果行显示章节名、页码、上下文；上下文中的命中词有视觉区分；点击结果跳到命中位置并点亮临时高亮（复用既有 jump(to:) 链路）。
   - sheet 与目录面板互斥：打开一个先关另一个；sheet 呈现期间阅读控件保持可见、暂停自动隐藏。
   - 关闭 sheet / 离开阅读器时清理临时高亮与搜索状态（复用 endSearch()）。
4. 接线：
   - PageViewControllerRepresentable.onSearchHostReady → contentsViewModel.attachSearchHost，恢复阅读器与搜索状态机的连接。
   - 不改动 Services/Search/* 与 MainViewController 的索引 / 高亮实现。

验收标准：
- 搜索按钮在浮动控件左上方，随控件显隐。
- 点击搜索按钮弹出 sheet，所有搜索 UI 都在 sheet 内；输入关键词能列出章 / 页码 / 上下文，命中词有视觉区分。
- 点击结果 / 上一处 / 下一处能落到命中位置并高亮。
- 无结果、空关键词、超长关键词、特殊字符不崩溃；搜索中关闭 sheet、关阅读器、切书不崩溃、不留旧高亮。
- SearchTabView 点书用 fullScreenCover 打开阅读器，关闭后回到搜索页，不残留导航栈推入。
- VoiceOver 能朗读搜索按钮、输入框与每条结果；Reduce Motion 下无强制动画。
- 类型检查 0 error，不新增 warning。

禁止：
- 不要改 Services/Search/*、ReaderSearchIndexer、MainViewController 的搜索宿主与高亮链路。
- 不要把搜索结果持久化成标注；不要改动 EPUB 源文件。
- 不要为 SearchTabView 重写而顺手改书库 / 首页的开书链路。
- 不要另建一套与 ContentsPanelViewModel 搜索状态机平行的实现。

完成后运行全局类型检查，报告改动文件、验证结果和已知边界。
```

---

# P2 提示词

## P2 · 1 图片降采样、缓存上限与可取消索引

```text
你是资深 iOS 性能工程师。请优化 Mini Read 的长文本与图片内存表现，只做这一件事。

背景：
- PaginationCache.swift 的内存字典无容量上限，只有整体 invalidate。
- ChapterTypography.swift 以原尺寸构造 NSTextAttachment，图片随富文本归档落盘，图多书内存/磁盘双高。
- 全书搜索索引（P0-1 完成后）在后台逐章扫描，需要响应取消。
- VolumeKeyPager.swift 递归遍历 MPVolumeView 内部滑块并常驻静音音频，存在私有 API 与审核风险。

任务：
1. 图片：
   - 按显示目标尺寸做降采样，限制最大像素与最大字节数；保留可读文字图片，不要一刀切压糊。
   - 缩略图与原图职责分离；磁盘缓存写降采样后的数据。
2. 缓存：
   - 给 PaginationCache 内存层加 LRU 容量上限与-eviction 策略；保留代次锁与清盘语义。
   - 归档/解档安全策略按实际类型补齐，避免使用 requiringSecureCoding:false 的偷懒写法。
3. 全书索引：
   - 使用 Swift Concurrency Task + 代次号；换书、改排版、关阅读器时取消。
   - 取消后不允许继续写缓存或上报进度。
4. 音量键翻页：
   - 评估并给出替代方案或 feature flag；如果必须保留私有子视图遍历，要在代码注释与交付说明里标清风险，不要假装是公开 API。

验收标准：
- 大图 EPUB 的内存与磁盘占用可控；连续翻页不明显增长。
- 全书索引取消请求后 1 秒内停止，不留后台写盘。
- 缓存清盘竞态不回归。
- 类型检查 0 error，不新增 warning。

禁止：
- 不要改分页主链路。
- 不要为了性能牺牲正文可读性。

完成后运行全局类型检查，并给出性能验证方案。
```

---

## P2 · 2 iPad NavigationSplitView、无障碍标签与清理

```text
你是资深 iOS 开发者与代码维护负责人。请改善 Mini Read 的 iPad 导航范式与工程整洁度，只做这一件事。

背景：
- iPadOS 仍是四标签 TabView，设置页是自绘 HStack 伪分栏；Apple HIG 更推荐 NavigationSplitView 常驻侧栏与列可见性。
- iPhoneOSTabs.swift / iPadOSTabs.swift 的 tab 标题为空串，VoiceOver 只能读图标名。
- 死代码与开发入口仍在：BootSplash.swift 只有 Hello World；ContentProvider.swift 的 BookContentTest 含硬编码小说文本且零引用；AnnotationListView.swift 无引用；ContentsPanelModel.swift:95 有 TODO；FunctionTest.swift / ExperimentalFeatures.swift / AppDirectoryMonitor.swift 与「性能优化」页对普通用户可见。

任务：
1. iPad 导航：
   - 用 NavigationSplitView 承载 sidebar + 内容列；保留现有书库/首页/统计/设置功能入口。
   - 不要按 isRegular 整体替换根视图导致阅读器子树被拆；阅读器仍由根部呈现。
   - 列可见性、sidebar toggle、键盘导航要可用。
2. 无障碍：
   - 所有 tab / sidebar item 补明确 accessibilityLabel 与 accessibilityHint。
   - 空标题不再出现；图标按钮有语义名称。
3. 清理：
   - 删除确认无引用的死代码与硬编码测试文本。
   - 开发/实验入口加 DEBUG 门控或从发布配置移除；普通用户不应看到调试目录/测试入口。
   - 清理调试 print；保留必要的错误日志。
   - 处理 ContentsPanelModel.swift:95 的 TODO：要么改名，要么删除注释。
4. 约束：
   - 不要重写阅读器核心；MainViewController.swift 只在必要时做接口适配。
   - 改动要小步，iPhone 布局不能回归。

验收标准：
- iPad 有常驻侧栏与列可见性；切列不丢阅读器状态。
- VoiceOver 能读出每个导航项；无空标签。
- 发布配置不包含开发入口与调试文本。
- 类型检查 0 error，warning 不增加。

完成后运行全局类型检查，并说明 iPhone/iPad 两种尺寸的回归点。
```

---

## 9. 所有任务完成后的统一交付要求

每个 Agent 完成后必须输出：

1. **改动文件清单**：路径 + 一句话说明。
2. **设计决策**：为什么这样做，取舍是什么。
3. **兼容性**：旧数据 / 旧设置 / 旧书如何迁移或回退。
4. **验证结果**：类型检查、测试、模拟器或真机证据；失败项如实列出。
5. **剩余风险**：未覆盖的边界、需要用户决策的默认值或产品口径。
6. **不要自行提交 git**，不要修改 `.workbuddy` / `.workbuddy-ai` 目录。

如果任务因环境限制无法完整验证，必须明确写「未验证」及原因，不要用「应该没问题」代替证据。
