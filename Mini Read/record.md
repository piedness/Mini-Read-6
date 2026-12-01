# Mini Read 开发记录

## 阶段索引（按 PROMPT.md 推荐顺序）

| 阶段 | 内容 | 状态 |
|------|------|------|
| P0-4 | SwiftData 显式迁移 / 容器失败降级 / 隐私清单 | ✅ 2026-11-29（文末） |
| P0-3 | `PageProgress.characterOffset` 与旧数据迁移 | ✅ 2026-11-29（中段） |
| P0-1 | 章节内搜索 → 全书索引 | ✅ 2026-11-30 |
| P0-2 | 正文 VoiceOver 与 Dynamic Type | ✅ 2026-11-30 |
| P0-5 | EPUB 导入加固 | ✅ 2026-11-30 |
| P1-1 | 设置字段逐一「接通或下线」 | ✅ 2026-11-30 |
| P1-2 | 解除强制深色并统一统计口径 | ✅ 2026-11-30 |
| P1-3 | 会话恢复从实验性晋升为稳定开关 | ✅ 2026-11-30（文首） |
| P1-5 | 搜索入口与面板重做 + SearchTabView 重写 | ✅ 2026-11-30（文首，最新） |
| P1-4 | 测试 target | ⏭️ 下一步 |
| P2-* | 性能与维护优化 | 待做 |

> 阅读顺序建议：先看最新的 P1-5（搜索 sheet 重做 + SearchTabView fullScreenCover），再看 P1-3（会话恢复晋升 + 单场景对齐）、P1-2（解除强制深色 + 统计口径统一）、P1-1（字段审计 + 三个字段接通 + 14 个死字段下线）、P0-5（导入加固：zip 边界 / 编码嗅探 / DRM）、P0-2（正文无障碍与系统字号）、P0-1（正文搜索服务层），然后是 P0-3（含对 P0-4 版本表的修正）与 P0-4 的历史设计。

---

## P1-5 · 搜索入口与面板重做 + SearchTabView 重写（第九阶段）

- **日期**：2026-11-30
- **范围**：仅 P1-5（SearchTabView 改 fullScreenCover 开书 + 阅读器搜索按钮移入浮动控件左上方 + 全部搜索 UI 收进一张 sheet + 搜索宿主接线）。未开展 P1-4（测试 target）、P2-*。
- **状态**：功能开发 + 全局类型检查 0 error、warning 与基线一致 + 4 张搜索 sheet 快照通过；真机 / 交互流未实测，见 9.5。

### 9.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | **SearchTabView 重写**：开书从 `NavigationLink` push 改为 `fullScreenCover(item:)`，与书卡（`BookCard`）/ 合集（`CollectionDetail`）同一口径；保留元数据搜索（书名/作者/出版社）、空态/无结果态与可访问性 | 「用 fullScreenCover 打开书」 | ✅ |
| 2 | **搜索按钮**：`BookContent` 浮动控件新增 magnifyingglass 按钮，iPad 与 iPhone 都固定在**顶部行最左侧（左上方）**；与其余按钮同一显隐策略（点纸面切换 / 自动隐藏），书未就绪时禁用而非隐藏 | 「按钮放到浮动控件左上方」 | ✅ |
| 3 | **搜索 UI 全部收进一张 sheet**（新文件 `ReaderSearchSheet.swift`）：输入框 + 清空 + 关闭、初始/搜索中/无结果/有结果四态、结果行（章名 + 页码 + 上下文 + 命中黄底）、上一处/下一处、命中上限与索引进度提示，全部在 `.sheet` 内 | 「以 sheet 样式呈现所有搜索 UI」 | ✅ |
| 4 | 点击结果 / 上一处 / 下一处走既有 `jump(to:)` 字符锚点链路落页并点亮临时高亮；选中项随上一处/下一处自动滚入可视区（`ScrollViewReader`） | 「点击结果能落到命中位置并高亮」 | ✅ |
| 5 | sheet 与目录面板互斥（打开一个先关另一个，iPhone 双 sheet 互换留 320ms 转场窗）；sheet 呈现期间阅读控件保持可见、暂停自动隐藏 | 面板互斥 | ✅ |
| 6 | **接线修复**：`PageViewControllerRepresentable.onSearchHostReady` → `contentsViewModel.attachSearchHost`——开工时此链路无人调用（搜索状态机的 `searchHost` 恒为 nil，搜索永远不可用），本次接上 | 「恢复阅读器与状态机的连接」 | ✅ |
| 7 | 关闭 sheet（按钮 / 下滑 / 换面板）→ `endSearch()` 清理临时高亮与搜索状态；离开阅读器由 `dismantleUIViewController` 清高亮（既有行为） | 「不留旧高亮」 | ✅ |
| 8 | 无障碍：搜索按钮、输入框、清空、关闭、每条结果、上一处/下一处均有 label/hint；结果行合并为单元素朗读（章/页/上下文）；Reduce Motion 下滚动跟随无补间动画 | VoiceOver 可读、无强制动画 | ✅（代码级 + 快照，未真机朗读） |

### 9.2 改动文件清单

| 文件 | 说明 |
|------|------|
| `PROMPT.md` | 新增 P1-5 阶段规格（任务/验收/禁止）；执行顺序插入 P1-5；P0-1 节顶部加 UI 已由 P1-5 重做的注记 |
| `Views/TabViews/TabScreens.swift` | `SearchTabView` 重写：`fullScreenCover(item:)` 开书 + 行按钮化（整行可点）+ 无障碍标签 |
| `Views/BookContentUI/ReaderSearchSheet.swift` | **新增**。全部搜索 UI 的 sheet（输入行 / 四态 / 结果列表 / 命中高亮 / 上一处下一处 / 进度与上限提示 / 无障碍） |
| `Views/BookContentUI/BookContent.swift` | 浮动控件加搜索按钮（两端左上方）；搜索 sheet 呈现与 `endSearch` 清理；与目录面板互斥（320ms 换窗）；`onSearchHostReady` 接线；自动隐藏守卫补 `!isShowSearchSheet` |
| `record-evidence/p15/` | 快照 harness（`SnapshotMain.swift`、`build.sh`）+ 4 张截图（results / idle / noresults / narrow） |
| `record.md` | 本文件 |

**未动**（按 P1-5 禁止项）：`Services/Search/*`、`ReaderSearchIndexer`、`MainViewController` 的搜索宿主与高亮链路、`ContentsPanelViewModel` 搜索状态机、书库/首页开书链路、EPUB 源文件。

### 9.3 关键实现说明（设计决策）

**① 开工时的现场状态（重要背景）**
P0-1 记录中的 UI 层（`ReaderSearchPanel.swift`、BookContent 搜索按钮、`attachSearchHost` 接线）在本次开工时**已不在代码里**（服务层与状态机完好，`record-evidence/p01` 截图为当时的存在证据）。本次按新规格重建 UI 层，而不是在旧面板上打补丁——正好与「按钮左上方 + 单张 sheet」的要求一致。教训：record.md 的完成状态与代码现场可能漂移，开工先核对代码。

**② 为什么 iPad / iPhone 都用 sheet**
P0-1 是「iPad 浮层 / iPhone sheet」两套呈现。本次统一为一张系统 sheet：搜索是「输入 + 浏览结果」的有界任务，sheet 的模态语义（专注、下滑关闭、键盘避让）比自由浮层更贴合；也少维护一套 iPad 专属浮层布局。目录面板（iPad 浮层）不动。

**③ 互斥与 320ms 转场窗**
iPhone 上目录与搜索都是 sheet，SwiftUI 同一时刻只肯呈现一张：上一张还在退场就 present，第二次呈现会被吞掉并白点一次。`presentSearchPanel` / `presentContentPanel` 对称地「先关对方 → 320ms 后再开」（覆盖系统 sheet 退场典型时长），并在窗内二次校验状态防止竞态误开。

**④ 关闭即 `endSearch()`（清高亮 + 清关键词）**
`ContentsPanelViewModel.endSearch()` 是既有的面板关闭语义：清临时高亮、取消索引扫描、复位状态。`beginSearch()` 注释声称"输入框保留上一次关键词"与 `endSearch()` 清关键词互相矛盾；本次按「关闭 = 干净收场」取 `endSearch()` 语义（不留旧高亮是硬性验收），状态机本身未改。若产品想要"记住关键词"，改 `endSearch()` 一处即可，已列入遗留。

**⑤ 命中上下文的视觉区分**
`hit.context` + `hit.contextHighlight`（NSRange）换算：`Range(NSRange, in: String)` → `AttributedString.Index(_:within:)` 映射后给命中区间上暖黄底 + primary 字色，其余文字 secondary。全角/emoji 偏移由 `SearchText` 的可逆映射保证（P0-1 已测）。

**⑥ 搜索按钮的可用性门槛**
`isEnabled: contentsViewModel.canOpenReader`：搜索宿主在阅读器 representable 建好时才挂上（`onSearchHostReady`），解析失败/加载中的书搜不了。禁用而不是隐藏（与书签按钮同口径）。

**⑦ 输入框自动聚焦延迟 250ms**
sheet 转场与键盘动画抢主线程会掉帧；与 `BookContent.coverTransitionSettleDelay` 同思路，转场静默后再弹键盘。

### 9.4 兼容性

- **数据**：无 schema 变更、无迁移；搜索仍是内存态，不落盘。
- **服务层**：零改动，P0-1 的 90 条 harness 断言继续有效（本次快照的搜索结果与其同源："brown" 8 处命中一致）。
- **开书入口**：搜索入口从导航栈 push 改 cover 后，`ReaderSessionStore.markOpen`（onAppear）、关闭清键、冷启动恢复语义不变——它们都挂在 `BookContentView` 自身，与呈现方式无关；Tabs.swift 的注释（"入口各自呈现自己的阅读器"）现在三个入口全部为 cover，口径统一。
- **设置 / 阅读进度 / 标注**：未触碰。

### 9.5 验证结果与未验证项

**已验证**

1. **全局类型检查（PROMPT.md 配方）**：148 个 Swift 文件，**0 error**；warning 原始 32 行 / 去重 16 条，与 P1-3 记录的基线口径（32 行 / 约 16 条）完全一致，改动文件零新增 warning。
2. **搜索 sheet 快照（`record-evidence/p15/`，真实 `ContentsPanelViewModel` + 真实 `ReaderSearchIndexer` + 真实 `.sheet` 呈现，iPad mini A17 Pro / iOS 26.5）**：

| 场景 | 结果 | 证据 |
|------|------|------|
| `results`（"brown"，真实系统 sheet） | 8 条命中；输入行（词 + 清空 + 关闭）、结果行（章名/页码/上下文 + 命中黄底）、底部"找到 8 处 + 上一处/下一处"齐全；拖拽指示可见 | `sheet-results.png` |
| `idle`（空关键词） | 初始态（图标 + "在正文中查找" + 说明）完整 | `sheet-idle.png` |
| `noresults`（"zzzz"） | "没有找到「zzzz」" + 提示完整，无底部操作条 | `sheet-noresults.png` |
| `narrow`（370pt 模拟 iPhone 宽度） | 输入行、结果行换行、底部操作条均不裁切 | `sheet-narrow.png` |

> 快照做法沿用 p01/p12 配方：全部源码（排除 `MiniReadApp.swift`）+ `SnapshotMain.swift` 编译成 App 可执行文件，替换 `/tmp/MiniReadSnapshot.app` 二进制并 ad-hoc 签名后安装；`SIMCTL_CHILD_P15_*` 环境变量选场景。测试后已装回**正常 App 二进制（含本次改动）**，模拟器启动到首页正常（`/tmp/p15-normal-launch.png`），测试书与临时目录已清理。

**未验证（如实列出）**

1. **点击流**：「点搜索按钮 → 弹 sheet → 点结果 → 落页高亮 → 上一处/下一处」的真实手势链路——本机无 UI 自动化（idb/maestro 缺席、AppleScript 无辅助功能权限）。跳转与高亮本身由 P0-1 的 harness（90 条断言）+ 本次"接线恢复"（`onSearchHostReady`）代码路径覆盖，但**按钮点击 → sheet 弹出**这一段只有代码级证据。
2. **真机 VoiceOver 朗读**（label/hint 已配齐，快照无法听）。
3. **SearchTabView 的 cover 转场与关闭后回搜索页**：类型检查 + 与 `BookCard`/`CollectionDetail` 相同模式的代码级证据，未实际点按。
4. **浮动按钮左上方布局的实际截图**：快照无法注入点击唤出浮动控件（chrome 初始隐藏），布局正确性依据 HStack 结构（iPad：`searchButton, Spacer, 右侧三按钮`；iPhone 顶行左 search / 右 dismiss）。
5. **双 sheet 互换的 320ms 窗**：理论值（P0-1 时期实测过同款手法），本次未重放。

### 9.6 遇到的问题及解决方案

| 问题 | 解决 |
|------|------|
| 开工时 P0-1 的 UI 层（面板文件、按钮、接线）已缺失，与 record 不符 | 先核对代码现场再动工；按新规格重建 UI 层并接回 `attachSearchHost`（见 9.3-①） |
| `beginSearch()`（"保留上次关键词"）与 `endSearch()`（清关键词）语义矛盾 | 本次取 `endSearch()` 语义（关闭即收场）；状态机未改，如需"记住关键词"改一处即可（列入遗留） |
| 快照 harness 编译报 `PaginationConfig` 缺 `textAlignment` | P1-1 给 `PaginationConfig` 加了该参数；harness 在 `record-evidence/`（typecheck 扫描范围外）所以类型检查没拦住，补 `textAlignment: .justified` 修复。教训：改公共 init 时要 grep `record-evidence/` 里的 harness 调用点 |
| 输入框自动聚焦后键盘遮住底部操作条 | harness 在启动 2.8s 后主动 `resignFirstResponder`（只动验证代码，不动产品逻辑） |
| warning 计数口径（原始行数 ≠ 实际警告数） | 沿用 P1-3 的口径：原始 32 行含诊断头 + 注释片段重复，去重 16 条与基线一致 |

### 9.7 遗留事项与下一步计划

1. **下一步：P1-4 测试 target**。P1-5 后适合入测的纯逻辑：`SearchText` 归一化 / 命中裁剪、`ChapterSearch.pageIndex` 二分、`selectAdjacentSearchHit` 边界（无选中/首尾/越界）、`SearchTabView` 过滤；UI 点击流待有 UI 自动化后再补。
2. **「记住上次关键词」的产品口径**（9.3-④）：若要保留，把 `endSearch()` 里 `searchQuery = ""` 移出并同步注释。
3. **顶部标题与左上按钮的潜在重叠**：章节标题可配置为「偏左」（`ReaderChrome`），此时会与左上搜索按钮同高同区。当前标题是 UIKit 文本、按钮是玻璃圆盘，重叠时观感受损但不挡操作；若产品在意，可给标题加左避让（依赖 `ReaderChromeMetrics` 扩一个 `leadingButtonReserve`）。
4. **搜索结果列表的"跟随高亮"**已随本次一并做掉（P0-1 遗留 4.7-7 的 `ScrollViewReader`）；命中总数精确值（当前上限 400 截断）仍是 P0-1 遗留 4.7-3 的口径。
5. **真机回归**：真机 VoiceOver + 点击流（9.5-1/2）待设备可用时补，证据补录回本节。

### 9.8 剩余风险

- **320ms 转场窗**：系统 sheet 退场若慢于 320ms（低端机 / 首次冷启），互换面板仍可能吞一次点击；窗内二次校验只防竞态误开，不防"没开成功"。
- **`endSearch()` 清关键词**：与 `beginSearch()` 注释不一致（9.3-④），后续维护者可能困惑；已在两处留言。
- **搜索按钮与自定义顶部标题的重叠**（9.7-3）：视用户字号 / 标题长度而定，未实测最坏情况。
- **快照与真机渲染差异**：快照是 iOS 26.5 模拟器 iPad 形态；iPhone 真机 sheet（detent 行为、键盘避让）未实拍。

---

## P1-3 · 会话恢复从实验性晋升为稳定开关（第八阶段）

- **日期**：2026-11-30
- **范围**：仅 P1-3（开关晋升到稳定设置区「辅助功能」+ 单场景对齐 + 诊断日志 + 四路径代码审查）。未开展 P1-4（测试 target）、P2-*。
- **状态**：功能开发 + 全局类型检查 0 error、不新增 warning；**四条真机回归未执行**（本机无真机），见 8.5。

### 8.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 「启动时回到上次阅读」开关从「性能优化 → 实验性功能」移到「阅读体验 → 辅助功能 → 启动恢复」，保留立即落盘语义（自定义 Binding + `modelContext.save()`，不依赖 SwiftData 自动保存） | 「移到稳定设置区」 | ✅ |
| 2 | 同步更新四处入口注释（`ReaderSession.swift`×2、`SettingModel.swift`、`Tabs.swift`），并删掉 `ExperimentalFeatures.swift` 里随之失效的「阅读」Section 与不再被引用的 `appSettings` 计算属性 | 「工程配置与代码/文档记录一致」 | ✅ |
| 3 | 单场景对齐：`project.pbxproj` 两处 `INFOPLIST_KEY_UIApplicationSceneManifest_Generation` YES→NO，`Mini-Read-Info.plist` 写入显式 `UIApplicationSceneManifest`（`UIApplicationSupportsMultipleScenes=false` + 空 `UISceneConfigurations`） | 「让 Info.plist 与工程生成设置一致」 | ✅ |
| 4 | `restoreReaderIfNeeded()` 补 `#if DEBUG` 门控诊断日志，四条路径（无键 / 开关关 / 书找不到 / 命中）各打一条 `[ReaderRestore]`，不打印用户隐私内容 | 「补充可诊断日志」 | ✅ |
| 5 | 四路径代码审查：`markOpen`（`onAppear`）、`clear(bookKey:)`（关闭按钮，键比对防误清）、`clearStale()`（删书 / 错误页移除）、新书键覆盖旧书键的时序，逻辑均已正确，本次无需改动 | 「四条回归路径」 | ✅（审查通过，真机待验） |

### 8.2 改动文件清单

**修改（5 个源文件 + 2 个工程配置）**

| 文件 | 说明 |
|------|------|
| `Views/Settings/设置分项/1 Reading/阅读辅助.swift` | 新增「启动恢复」Section 与 `restoreOnLaunchBinding`（立即落盘）；注入 `@Environment(\.modelContext)` |
| `Views/Settings/设置分项/6 System/DevOptionLinks/ExperimentalFeatures.swift` | 移除「阅读」Section 与开关；更新顶部注释；删除失效的 `appSettings` 计算属性 |
| `Models/UserDataModel/ReaderSession.swift` | 两处入口注释由「性能优化 → 实验性功能」改为「阅读体验 → 辅助功能 → 启动恢复」 |
| `Models/SettingsModels/SettingModel.swift` | `restoreReaderOnLaunch` 注释同步更新入口位置 |
| `Views/TabViews/Tabs.swift` | 恢复入口注释更新 + 四条路径 `#if DEBUG` 诊断日志 |
| `Mini Read.xcodeproj/project.pbxproj` | Debug/Release 两处 `INFOPLIST_KEY_UIApplicationSceneManifest_Generation` YES→NO |
| `Mini-Read-Info.plist` | 新增显式 `UIApplicationSceneManifest`（`UIApplicationSupportsMultipleScenes=false`） |

### 8.3 设计决策

1. **开关落在「阅读辅助」而非新建页**：该页本就是「阅读器 chrome / 阅读体验」的稳定分区，`restoreReaderOnLaunch` 语义（冷启动接回阅读器）与之同域，无需为单个开关新开导航项。
2. **保留立即落盘语义**：原实现注释点明「只在下一个进程里被读取」，改动后仍用自定义 Binding + `modelContext.save()`，没有退化成普通 `$settings` 绑定去等自动保存。
3. **默认值保持 `false`，不悄悄改**：按 PROMPT「不要悄悄改」的要求，本次**未**改动默认值。交付建议：现阶段建议仍默认关闭（行为变化应显式选择，避免老用户升级后冷启动行为突变）；若产品希望新用户默认开启，需单独决策并配合一次字段归位迁移（参考 P1-1 的 `SettingsWiringMigration` 模式），不建议在无迁移说明时直接翻转。
4. **单场景为产品意图**：阅读器由根部 `fullScreenCover` 呈现、`ReaderSessionStore` 全进程单键，多场景会引入「多个窗口各自记/清同一键」的竞态，与当前设计不符；沿用 11/28「关闭多场景」的意图。做法按 PROMPT 指示：关闭 Xcode 生成 + 显式 manifest（`UIApplicationSupportsMultipleScenes=false`），而非保留生成、只补一个多场景 key。
5. **日志用 `#if DEBUG` + `print` 而非 `Logger`**：`TabsView` 属 UI 层，与仓库内多数视图的 `print` 风格一致；`os.Logger` 仅 `StoreBootstrap` 等启动/服务层在用。两者都满足「只写 DEBUG、不打隐私内容」，取最贴近调用点的一档。

### 8.4 兼容性

- **无 schema 变更**：`restoreReaderOnLaunch` 字段本身未动，只换了 UI 入口，旧 store / 旧设置值照常读写，无需迁移。
- **配置 round-trip 不受影响**：字段仍在 `SettingsProfileSchema.fields` 与 `resetToDefaults()` 中（本次未改这两处），导出/导入配置行为不变。
- **单场景 manifest**：对既有用户是「收紧」而非「放宽」——多窗口能力被关闭。单场景下 `scenePhase`（active/inactive/background）语义不变，`BookContent` 的后台落盘与 `syncIdleTimerForScenePhase` 不受影响。

### 8.5 验证结果与未验证项

**已验证**

- 全局 `swiftc -typecheck`（128+ Swift 文件，`-default-isolation MainActor` 配方）：**0 error**；warning 全部为既有 actor-isolation / nil-coalescing 警告，改动文件未新增 warning（`ExperimentalFeatures.swift` 上残留的 3 条 `StorageCleaner` 静态方法 actor 警告为历史既有，位于本次未触碰的清盘代码）。
- `plutil -lint Mini-Read-Info.plist` 通过；`plutil -p` 确认 `UIApplicationSupportsMultipleScenes=false` 写入正确。
- `grep` 复核 `project.pbxproj` 两处 `INFOPLIST_KEY_UIApplicationSceneManifest_Generation = NO`。

**未验证（如实列出）**

1. **四条真机回归**：需要 iPad mini A17 Pro（及一台 iPhone），本机无真机，无法执行「切后台被回收→冷启动回同书同位 / 分屏台前调度尺寸类变化 / 切书旧键不误清 / 删书清键」。代码路径已逐一审查并确认逻辑正确，但按 PROMPT 要求不以「应该没问题」代替证据。
2. **单场景 manifest 的实际启动**：本机 `xcodebuild` 因 `sandbox_apply: Operation not permitted` 不可用，无法产出一个新 `.app` 验证「关闭生成 + 显式 manifest」后 app 仍正常启动。manifest 结构对齐 Apple 文档（`UIApplicationSupportsMultipleScenes=false` + 空 `UISceneConfigurations` 是标准初始结构），SwiftUI `@main App` 的 `WindowGroup` 场景由运行时自注册，不依赖 `UISceneConfigurations` 条目；但需 xcodebuild 恢复后补一次真构建启动确认。
3. **开关迁移后的 UI 视觉**：未跑模拟器截图验证「辅助功能」页新增 Section 的布局（改动仅为插入一个标准 Section + Toggle + footer，风险低）。

### 8.6 遇到的问题及解决方案

| 问题 | 解决 |
|------|------|
| 移动开关后 `ExperimentalFeaturesView.appSettings` 变成无引用死代码（原仅服务开关 Binding） | 连同 `// MARK: - 阅读` 注释一并删除，避免误导后续维护 |
| 「分屏/台前调度」回归路径与「单场景」意图表面冲突 | 厘清后按产品意图走单场景（见 8.3-4）；多场景下的尺寸类切换场景不再是可达路径，但「旋转等其它尺寸类变化下阅读器不误清键」的底层保障（清键只挂主动关闭，不挂 `onDisappear`）始终成立 |
| 基线 warning 数 17 与本配方 grep 到的 32 条不符 | 32 条是把「warning 头行 + 源片段 `- warning:` 注释行」都计入；去重后约 16 条实际警告，与基线一致，无新增 |

### 8.7 遗留事项与下一步计划

1. **P1-4 测试 target**：把 `ReaderSessionStore`（markOpen / clear / clearStale / 换书不误清）、`restoreReaderIfNeeded` 的命中/未命中分支固化为 XCTest，正好补上本阶段「真机回归」无法自动化覆盖的空缺。
2. **真机回归**（8.5-1/2）：待拿到真机与可用的 `xcodebuild` 后补齐四条路径 + 单场景启动确认，证据（崩溃日志/截图）再补录回本记录。
3. **默认值决策**：是否把 `restoreReaderOnLaunch` 默认翻转为 `true`，需产品拍板；若翻转，需按 P1-1 模式加一次性字段归位迁移，避免老用户行为突变。

---

## P1-2 · 解除强制深色并统一统计口径（第七阶段）

- **日期**：2026-11-30
- **范围**：仅 P1-2（三态外观 + 根视图 `preferredColorScheme` + 统计口径统一 + 背景对比度 + 一次必要的 schema V3 迁移）。未开展 P1-3（会话恢复晋升）、P1-4（测试 target）、P2-*。
- **状态**：功能开发 + 全局类型检查 0 error + 6 阶段 104 条 harness 断言 + 4 张外观/统计快照完成；真机未实测，见 7.8。

### 7.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 三态外观 `AppAppearanceMode`（system / light / dark），根视图 `preferredColorScheme` 真实生效 | 「让三种偏好真实生效」 | ✅ |
| 2 | 移除全局写死 `.preferredColorScheme(.dark)` | 「移除全局强制深色」 | ✅ |
| 3 | 旧 `followSystemAppearance` 一次性折算进三态（`AppAppearanceMigration`），只跑一次 | 「旧库升级」 | ✅ |
| 4 | 个性化页新增三态「外观」分段控件，写字段即生效、不触发正文重排广播 | 「设置页偏好切换即时生效」 | ✅ |
| 5 | 配置文件旧键折算：导入旧文件里的 `followSystemAppearance` → 三态，新键优先 | 「配置 round-trip」 | ✅ |
| 6 | 阅读器纸面/墨色仍由 `ReadingBackground` 独立控制（`readerChromeColorScheme`），不被系统外观覆盖 | 「阅读器纸面独立」 | ✅ |
| 7 | 背景对比度蒙层：按背景亮度在浅/深色下压白/黑蒙层，保证文字可读 | 「系统浅色下无低对比度文字」 | ✅ |
| 8 | 首页统计卡改用引擎：WEEK 卡「30d avg」→「日均」（本周 ÷ 已过天数）；TODAY 卡展示连续天数 | 「修复 30d avg 与 WEEK 不匹配」「展示 streak」 | ✅ |
| 9 | 首页 / 个人页 / 统计详情三处统一走 `ReadingStatsInput` + `ReadingStatsEngine` | 「统一调用同一组函数」 | ✅ |
| 10 | 个人页统计卡点击跳转「阅读数据」详情，不再只震动；「连续阅读」卡展示最长连续 | 「点击跳转」「最长连续天数算了要显示」 | ✅ |
| 11 | 个人页热力图直接用引擎 `heatmapDays`，不再自己扫 session | 「不要再造一套引擎」 | ✅ |
| 12 | 统计数字/单位补 `accessibilityLabel`（如「本周阅读 40 分钟，日均 40 分」） | 「VoiceOver 读清统计含义」 | ✅ |
| 13 | **schema V3 迁移**：`AppSettings` 加 `appAppearanceMode` 列，旧 store 无损升级 | 全局约束 9（旧库兼容） | ✅ |

### 7.2 改动文件清单

**新增（3 个源文件）**

| 文件 | 说明 |
|------|------|
| `Models/SettingsModels/AppAppearance.swift` | 三态外观枚举 + `colorScheme` 映射 + `AppAppearanceMigration` 一次性折算 |
| `Views/BackgroundTheme/BackgroundContrast.swift` | WCAG 亮度 + 对比度蒙层（纯函数 `nonisolated`，含 1×1 图片平均亮度取样） |
| `Models/ReadingStats/ReadingStatsInput+Models.swift` | SwiftData 模型 → 统计输入快照的唯一 `@MainActor` 映射 |

**修改**

| 文件 | 说明 |
|------|------|
| `App/ContentView.swift` | 根视图 `preferredColorScheme(settings.preferredAppColorScheme)`，替代写死深色 |
| `App/MiniReadApp.swift` | 启动顺序里补 `AppAppearanceMigration.runIfNeeded`（首帧前完成折算） |
| `Models/SettingsModels/SettingModel.swift` | 新增 `appAppearanceMode` 字段；`followSystemAppearance` 标注下线；`resetToDefaults()` 补三态 |
| `Models/SettingsModels/SettingsProfile.swift` | 字段表 +`appAppearanceMode`、退休表 +`followSystemAppearance`；`filterKnown` 折算旧键 |
| `Models/SettingsModels/ReadingBackground.swift` | `UIColor(hex:)` 改 `nonisolated`，供后台线程亮度计算 |
| `Models/StoreSchema.swift` | 冻结 `LegacyStoreModels.AppSettings`（61 字段）；V1/V2 改引冻结副本；新增 V3；迁移计划补 V2→V3 |
| `Models/ReadingStats/ReadingStatsEngine.swift` | overview 增 `weekAverageSeconds` / `currentStreak` / `longestStreak` / `heatmapDays`；insights 增 `chaptersReadTotal` |
| `Views/Settings/设置分项/6 System/个性化.swift` | 新增三态「外观」分段控件 + 页脚说明 |
| `Views/TabViews/HomeSections/ReadingStats.swift` | 首页卡改用引擎；WEEK 副标题「日均」；TODAY 副标题「连续 N 天」 |
| `Views/Settings/ProfileSheet.swift` | 个人页四卡用引擎 + 点击跳详情 + 热力图用 `heatmapDays` + 最长连续展示 |
| `Views/ReadingStats/ReadingStatsStyle.swift` | 对比度工具 `StatsPalette.readable` / `secondaryText`（≥4.5:1） |
| `Views/ReadingStats/ReadingStatsView.swift` | reload 改走 `ReadingStatsInput` 统一映射 |
| `Views/TabViews/HomeSections/Collection.swift` | 移除翻面快照的硬编码深色（浅色外观下会变黑卡） |
| `Views/BackgroundTheme/AppBackground.swift` | 背景之上按亮度压对比度蒙层 |

验证产物（`record-evidence/p12/`）：`HarnessMain.swift`、`SnapshotMain.swift`、`build.sh`、`harness-output.txt`、`typecheck-summary.txt`、`customize-light.png` / `customize-dark.png` / `home-light.png` / `home-dark.png`。

### 7.3 关键实现说明（设计决策）

1. **三态是「最小完整表达」，不是给 Bool 打补丁。** 旧 `followSystemAppearance` 只能表达「跟随 / 不跟随」，而「不跟随」时是浅还是深没地方存——这正是根视图当年干脆写死深色的原因。`AppAppearanceMode` 用 system / light / dark 三档把这件事一次说清，`system` 映射为 `nil`（交给系统），另两态映射显式配色方案。
2. **根视图只做一次 `preferredColorScheme`。** 它必须挂在窗口内容的根上才改写整个 App；放在设置页只能改设置页自己。`ContentView` 用一个 `@Query` 观察 `AppSettings`，外观偏好变化时重算配色方案。
3. **阅读器纸面与外壳外观是两条正交的线。** `BookContent` 的 `chromeScheme`（`readerChromeColorScheme`）仍与纸面明暗相反，独立于 `appAppearanceMode`——把外壳切成浅色，不会把读者的暗纸面也翻成亮纸。
4. **外观迁移在首帧前完成。** `AppAppearanceMigration` 只跑一次：`true` → 跟随系统、`false` → 深色（强制深色时代的实际外观），记账键 `vellium.appAppearance.didMigrateToP12`，二次启动不覆盖用户之后的选择。配置文件里同一份「旧键 false → 深色」折算在 `filterKnown` 里也有一份，两处口径一致。
5. **统计数字只有一个真值。** 首页原先自带一套 `reduce`，今日/本周/「30d avg」来自三个窗口，连续天数算了没人展示。现在「模型 → 快照」只有 `ReadingStatsInput` 一个初始化器，聚合只有 `ReadingStatsEngine.build`；首页、个人页、详情页三处都读同一份 `overview`，换统计范围也不会改写「此刻的状态」（今日/本周/连续在四档范围下数值一致，harness 有专项断言）。
6. **日均分母是「本周已过去的天数」不是 7。** 周一早上把「本周 30 分」摊到 7 天会得出一个没人对得上账的 4 分。`weekAverageSeconds = weekSeconds ÷ weekElapsedDays`（今天算一天）。
7. **对比度按「背景亮度」而不是「外观档位」。** 用户自定义的深色底、夜景照片在浅色系统下同样需要抬亮，浅色渐变在深色系统下同样需要压暗。`BackgroundContrast.scrim` 解一元一次方程算出蒙层透明度；图片亮度用 1×1 双线性取样在后台线程量，几毫秒。
8. **颜色对比度工具补到 `StatsPalette`。** 强调色是用户取色器挑的，可能是浅黄浅粉，直接当文字会掉到 2:1。`readable(_:)` 按 WCAG 把明度往背景反侧推到 ≥5:1，色相不变。
9. **`AppSettings` 加列必须走 schema 版本。** 这是本次最重要的一处纠偏——见 7.4。

### 7.4 兼容性与迁移（schema V3）

P1-2 给 `AppSettings` 新增了 `appAppearanceMode`（String，带默认值）。这是一次真实的 schema 变化：`StoreSchemaV1/V2` 此前都直接引用顶层 `AppSettings`，加列会让它们的形状从 61 字段「漂移」成 62 字段，历史 store 的校验和就再也匹配不上任何 stage——升级路径断掉（正是 `StoreSchema.swift` 文件头警告的那条）。本阶段按文件头流程补齐：

- 冻结 `LegacyStoreModels.AppSettings`（61 字段，含 `followSystemAppearance`、无 `appAppearanceMode`）作为迁移专用副本；
- `StoreSchemaV1` / `StoreSchemaV2` 改引这份冻结副本，形状锁定；
- 新增 `StoreSchemaV3`（3.0.0）引用顶层 `AppSettings`（62 字段），`CurrentStoreSchema` 改指 V3；
- `StoreMigrationPlan` 追加 `.lightweight(V2 → V3)`：轻量迁移自动给旧行补 `appAppearanceMode = "system"`，与迁移前的强制深色行为在外观层一致；真正的旧布尔折算由 `AppAppearanceMigration` 启动时完成。

**迁移链路**：V1（无 characterOffset、61 字段 AppSettings）→ V2（加 characterOffset）→ V3（加 appAppearanceMode）。旧的 14 个退休列仍未删（删列留到未来 V4）。

harness `schema` 阶段用真实磁盘 store 实测：V2 写入一条设置 → `StoreBootstrap.openCurrent(at:)` 打开 → 字号/背景色/旧外观布尔全部保留、`appAppearanceMode` 补默认 `system`。DEBUG 守卫 `StoreSchemaGuard`（版本递增 / 相邻有 stage / CurrentStoreSchema 指向最新 / 相邻形状互异）一并通过。

### 7.5 验证结果

1. **全局类型检查**：148 个 Swift 文件，`swiftc -typecheck` **0 error**；顶层唯一 warning 14 处，全部在 P1-2 未触碰的文件（actor 隔离 / nil 合并），**未新增**。见 `record-evidence/p12/typecheck-summary.txt`。
2. **harness**（`simctl spawn` 在 iPad mini A17 Pro / iOS 26.5 运行）：6 阶段、**104 条断言全 PASS，0 FAIL**（1 NOTE 为内置背景图取样跳过）。见 `record-evidence/p12/harness-output.txt`。
   - `appearance`（23）：三态枚举、未知值回退跟随系统、字段表 47 + 退休表 15 = 62 属性、快照不含退休键、重置不写退休字段。
   - `profile`（10）：旧键 false/true 折算、新旧键并存以新键为准、导出不含退休键、round-trip 保留外观。
   - `migrate`（6）：旧布尔 → 三态、记账、二次启动不覆盖、空库不插行。
   - `stats`（40）：今日/本周/日均/连续/最长/累计、跨午夜按日切分、四档范围下「此刻的状态」一致、热力图 84 格、近 7 天趋势与自然周分开、空数据归零。
   - `contrast`（18）：亮度计算、深色底在浅色下压白蒙层、亮图在深色下压黑、极端值不 NaN、透明度在 0…1。
   - `schema`（7）：schema 守卫、V2→V3 真实磁盘迁移、字段保留 + 新字段补默认。
3. **快照**（`record-evidence/p12/`，真实视图 + 内存容器）：
   - `customize-light.png` / `customize-dark.png`：「外观」三态分段控件在浅/深色下均可见，文字对比度正常；
   - `home-light.png` / `home-dark.png`：TODAY 卡「40 分钟 · 连续 3 天」、WEEK 卡「40 分钟 · 日均 40 分」，浅/深色下均清晰可读。
4. **未验证**：真机（物理 iPad mini A17 Pro）上的系统外观跟随切换与户外强光下对比度观感；书库为空，未在真实阅读数据上肉眼对比三处统计数字（逻辑层由 harness 覆盖）。

### 7.6 遇到的问题及解决方案

1. **`AppSettings` 加列导致旧库升级路径断掉（关键）。** 初版实现只加了 `appAppearanceMode` 字段，没动 `StoreSchema`——V1/V2 仍引用顶层 `AppSettings`，形状随之漂移，旧 store 校验和失配。修复：冻结 `LegacyStoreModels.AppSettings`、V1/V2 改引冻结副本、新增 V3 + `V2→V3` 轻量迁移、`CurrentStoreSchema` 改指 V3，并加 `schema` harness 阶段实测迁移。
2. **harness 连续天数断言与测试数据冲突。** `lastOpenedDates: [now, day(-3)]` 里的 `day(-3)` 会让连续天数从 3 变 4（lastOpened 也计入 activeDays，是引擎的既定口径），与「含昨天与前天 = 3」的意图相悖。修正测试数据为 `[now]` 并加注释说明。
3. **快照可执行文件里残留 debug dylib。** 替换 App 二进制后 `.app` 里还躺着 `Mini Read.debug.dylib`，直接启动会加载旧的未打补丁实现。快照脚本删掉它并重新 codesign 后再 `simctl install`。

### 7.7 遗留事项与下一步计划

- **P1-3（下一步）**：`restoreReaderOnLaunch` 仍在「性能优化 → 实验性功能」，真机四条路径回归通过后晋升到稳定设置区（如「阅读辅助」）。
- **未来 schema V4**：删除 14 个退休列（`followSystemAppearance` 等），需再冻结一份 V3 的 `AppSettings` 副本 + V3→V4 轻量迁移；步骤见 `StoreSchema.swift` 文件头。
- **P2-1**：`PaginationCache` 内存层仍无 LRU 上限；`ChapterTypography` 原尺寸 `NSTextAttachment` 仍会推高内存。
- **真机复测**：系统外观三态跟随切换、强光/暗光下对比度、三处统计数字在真实书库上的肉眼一致性。

### 7.8 剩余风险

- 老用户首次升级时 `followSystemAppearance == false` 会被折算成「深色」——这是强制深色时代的真实外观，但若用户曾在系统浅色下用「不跟随」期望的是浅色，会看到一次外观跳变（绝大多数用户是默认 `true` → 跟随系统，不受影响）。
- 对比度蒙层按图片**平均亮度**取样：一张「上半亮、下半暗」的图可能只取到中间亮度，局部文字仍有低对比度风险；这是单层蒙层的上限，极端图需用户自己换背景。
- 14 个退休列仍占数据库列与磁盘空间，在 V4 删列前不回收（与 P1-1 一致，是期望行为）。
- 未在真机验证系统「跟随系统」档在 iPad 台前调度/分屏下的即时切换，以及 VoiceOver 对统计卡「日均」副标题的实际朗读顺序。

---

## P1-1 · 设置字段逐一「接通或下线」（第六阶段）

- **日期**：2026-11-30
- **范围**：仅 P1-1（字段审计、死字段下线、三个字段接通、缓存偏好的全局消费、旧配置兼容）。未开展 P1-2 的外观改造与统计统一。
- **状态**：功能开发 + 全局类型检查 + 6 阶段 67 条 harness 断言 + 5 张设置页快照 + 启动冒烟完成；真机未实测，见 6.9。

### 6.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 61 项持久化字段逐项审计：设置 UI 位置 → 读取点 → 决策 | 「先做字段审计表」 | ✅ 见 6.2 |
| 2 | `textAlignment` 接通：新增 `ReaderTextAlignment`，进入 `PaginationConfig` 与分页摘要，正文段/引用按用户选择排版 | 「对齐方式接到 ChapterTypography」 | ✅ |
| 3 | `preloadPages` 接通：预取窗口由写死的 `-1/+1/+2` 改为「前 1 + 后 N」，`pageCache` 容量联动 | 「替换写死的 ±1/+2」 | ✅ |
| 4 | `imageCacheQuality` 接通：档位 → 解码倍率 + `NSCache.totalCostLimit`，换档清缓存并进加载 key | 「接到封面与图片缓存层」 | ✅ |
| 5 | `maxImageCacheCount` 与 `@AppStorage("bgImageCacheLimit")` 合并，旧键单向往迁后删除 | 「合并为一个清晰档位」 | ✅ |
| 6 | `cacheSizeLimit` / `autoCleanCache` 从「只在存储页生效」扩展到**启动时**也检查并清理分页缓存 | 「缓存档位接到缓存层」 | ✅ |
| 7 | 14 个零引用字段下线：UI 入口移除、配置文件不再导出、重置不再写入；模型列保留为兼容占位 | 「删除 UI / 字段表 / reset，同步移除」 | ✅（列保留，见 6.5） |
| 8 | 旧配置文件兼容：退休键与未来未知键一律忽略，不影响同文件里的有效项 | 「旧 key 可被识别并忽略，不整体失败」 | ✅ |
| 9 | DEBUG 字段守卫升级：`retiredNames` 扣除、两张表互斥检查、退休表过期检查 | 「DEBUG 字段守卫有效」 | ✅ |
| 10 | 一次性存量归位：三个从未生效的字段写回接通后的默认值；背景图张数从旧键迁入 | 「不静默改变老用户行为」 | ✅ |

### 6.2 字段审计表（61 项 = 47 生效 + 14 退休）

> 「已接通」= 本次之前就有真实读取方；「本次接通」= 之前只有 UI/存储、本次补上下游；
> 「待接通」= 明确由后续阶段消费；「下线」= 无读取方且无保留价值，设置层移除、模型列保留。

| # | 字段 | 设置 UI 位置 | 读取点 | 决策 |
|---|------|--------------|--------|------|
| 1 | fontFamily | 文字排版 → 字体 | `PaginationConfig` / `resolveReadingUIFont` / `TextVC` | 已接通 |
| 2 | fontSize | 文字排版 → 字号 | `ReaderTypeScale` / `PaginationConfig` | 已接通 |
| 3 | lineSpacing | 文字排版 → 行间距 | `ChapterTypography` / `PaginationConfig` | 已接通 |
| 4 | paragraphSpacing | 文字排版 → 段落间距 | 同上 | 已接通 |
| 5 | letterSpacing | 文字排版 → 字间距 | 同上 | 已接通 |
| 6 | marginTop | 文字排版 → 页边距 | `ReaderMargins` / `PaginationConfig` | 已接通 |
| 7 | marginBottom | 同上 | 同上 | 已接通 |
| 8 | marginLeft | 同上 | 同上 | 已接通 |
| 9 | marginRight | 同上 | 同上 | 已接通 |
| 10 | textAlignment | 文字排版 → 对齐方式（新增） | `ChapterTypography.body/quote` + `stableDigest` | **本次接通** |
| 11 | firstLineIndent | 文字排版 → 首行缩进 | `ChapterTypography` | 已接通 |
| 12 | currentTheme | 无 | 无（纸面由 `ReadingBackground` 决定） | 下线 |
| 13 | customBackgroundColor | 无 | 无 | 下线 |
| 14 | customTextColor | 无 | 无 | 下线 |
| 15 | customLinkColor | 无 | 无 | 下线 |
| 16 | customSelectionColor | 无 | 无 | 下线 |
| 17 | followSystemAppearance | 无（P1-2 的入口） | 无；P1-2 接根视图 `preferredColorScheme` | 待接通 |
| 18 | readingBackgroundMode | 阅读背景 → 背景类型 | `ReadingBackground` / `MainViewController` | 已接通 |
| 19 | readingBackgroundColorHex | 阅读背景 → 预设 / 自定义 | `ReadingBackground` / `ReadingTextTone` | 已接通 |
| 20 | readingBackgroundImageSource | 阅读背景 → 纸张 | `ReadingBackgroundImageLoader` | 已接通 |
| 21 | pageTransitionStyle | 翻页与交互 | `PageTurnStyleResolver` / `setupPageVC` | 已接通 |
| 22 | volumeKeysTurn | 翻页与交互 | `VolumeKeyPager` | 已接通 |
| 23 | showPageNumber | 阅读辅助 | `TextVC` / `ReaderChrome` | 已接通 |
| 24 | pageNumberPosition | 阅读辅助 | `ReaderChrome` | 已接通 |
| 25 | pageNumberFormat | 阅读辅助 | `MainViewController.globalPageNumber` | 已接通 |
| 26 | showChapterTitle | 阅读辅助 | `TextVC` | 已接通 |
| 27 | chapterTitlePosition | 阅读辅助 | `ReaderChrome` | 已接通 |
| 28 | autoHideToolbar | 阅读辅助 | `BookContent` 自动隐藏 | 已接通 |
| 29 | toolbarHideDelay | 阅读辅助 | `BookContent` | 已接通 |
| 30 | keepScreenOn | 阅读辅助 | `BookContent` idleTimer | 已接通 |
| 31 | restoreReaderOnLaunch | 性能优化 → 实验性功能 | `TabsView.restoreReaderIfNeeded` | 已接通（P1-3 晋升） |
| 32 | libraryViewMode | 原「视图与组织 → 显示方式」（已移除） | 无（书架始终自适应网格） | 下线 |
| 33 | listViewStyle | 无 | 无 | 下线 |
| 34 | sortBy | 视图与组织 → 排序方式 / 书架工具栏 | `LibrarySortOption` / `BookCardFlow` | 已接通 |
| 35 | duplicateHandling | 导入与格式 | `TabsView.handleImportSuccess` | 已接通 |
| 36 | storageLocation | 无（存储页展示真实路径） | 无 | 下线 |
| 37 | cacheSizeLimit | 存储管理 → 缓存大小上限 | 存储页 + **启动**自动清理 | **本次接通（全局）** |
| 38 | preloadPages | 存储管理 → 预加载后续章节（0…5） | `MainViewController.prefetchWindow` + `pageCache` 容量 | **本次接通** |
| 39 | imageCacheQuality | 存储管理 → 封面缓存画质（枚举档位） | `CoverThumbnail`（倍率 + 内存预算） | **本次接通** |
| 40 | autoCleanCache | 存储管理 → 空间不足时自动清理 | 存储页 + **启动**自动清理 | **本次接通（全局）** |
| 41 | defaultHighlightColor | 高亮与标注 | `AnnotationEditor` / 阅读器菜单 | 已接通 |
| 42 | highlightOpacity | 高亮与标注 | `AnnotationDrawing` | 已接通 |
| 43 | defaultAnnotationStyle | 高亮与标注 | 阅读器菜单 | 已接通 |
| 44 | annotationLineWeight | 高亮与标注 | `AnnotationDrawing` | 已接通 |
| 45 | showNoteIndicators | 高亮与标注 | `TextRenderView` | 已接通 |
| 46 | noteIndicatorStyle | 高亮与标注 | `TextRenderView` | 已接通 |
| 47 | showNoteCount | 高亮与标注 | 目录面板 | 已接通 |
| 48 | appLanguage | 原「通用设置 → 界面语言」（已移除） | 无（无本地化资源） | 下线 |
| 49 | dateFormat | 无 | 无 | 下线 |
| 50 | hapticFeedback | 通用设置 → 触觉反馈 | `Haptics` | 已接通 |
| 51 | developerMode | 原存储管理开发者区（改 `#if DEBUG`） | 无 | 下线 |
| 52 | appTintColorHex | 个性化 → 强调色 | `TabsView.tint` / 控件 tint | 已接通 |
| 53 | appBackgroundMode | 个性化 → 背景模式 | `AppBackgroundView` | 已接通 |
| 54 | appBackgroundColorHex | 个性化 → 纯色背景 | `AppBackgroundView` | 已接通 |
| 55 | appBackgroundGradientStartHex | 个性化 → 渐变起点 | `AppBackgroundView` | 已接通 |
| 56 | appBackgroundGradientEndHex | 个性化 → 渐变终点 | `AppBackgroundView` | 已接通 |
| 57 | appBackgroundImageSource | 个性化 → 图片背景 | `AppBackgroundView` / 背景图历史 | 已接通 |
| 58 | maxImageCacheCount | 个性化 → 保留历史图片（改为绑设置） | `BackgroundImageHistory.load/applyLimit` | **本次接通** |
| 59 | appBackgroundColorHex_Dark | 原「重置背景」深色分支（已移除） | 无 | 下线 |
| 60 | appBackgroundGradientStartHex_Dark | 同上 | 无 | 下线 |
| 61 | appBackgroundGradientEndHex_Dark | 同上 | 无 | 下线 |

### 6.3 改动文件清单

**新增**

| 文件 | 说明 |
|------|------|
| `Models/SettingsModels/ReaderTextAlignment.swift` | 对齐方式枚举：持久化值 → `NSTextAlignment`，未知值回退两端对齐 |
| `Models/SettingsModels/ImageCacheQuality.swift` | 封面画质档位：解码倍率 + `NSCache` 字节预算 |
| `Models/SettingsModels/SettingsWiringMigration.swift` | 一次性存量归位 + `bgImageCacheLimit` → `maxImageCacheCount` 迁移 |
| `record-evidence/p11/HarnessMain.swift` | 6 阶段验证 harness（61 条断言） |
| `record-evidence/p11/SnapshotMain.swift` | 设置页快照宿主（真实视图 + 内存容器） |

**修改**

| 文件 | 说明 |
|------|------|
| `Models/SettingsModels/SettingModel.swift` | 14 个字段标注下线；`preloadPages` 默认 2；`resetToDefaults()` 只覆盖 47 个生效字段；新增 `defaultPreloadPages` |
| `Models/SettingsModels/SettingsProfile.swift` | 字段表 61 → 47；新增 `retiredNames`；DEBUG 守卫扣除退休项并检查两表互斥 / 过期 |
| `Services/TextPagelization/ChapterTypography.swift` | `PaginationConfig.textAlignment` 进摘要；正文段 / 引用按用户选择对齐 |
| `Services/StorageCleaner.swift` | 新增启动时按 `cacheSizeLimit` / `autoCleanCache` 清理分页缓存 |
| `App/MiniReadApp.swift` | 启动顺序接入存量归位、封面画质、分页缓存自动清理 |
| `Views/BookContentUI/UIkit Composer/PVC/ChapterLRUCache.swift` | 新增纯函数 `ReaderPrefetchWindow`（窗口 / 上限 / 容量） |
| `Views/BookContentUI/UIkit Composer/PVC/MainViewController.swift` | `pageCache` 容量按设置推导；预取窗口改用 `ReaderPrefetchWindow` |
| `Views/TabViews/HomeSections/CollectionCover.swift` | 封面缓存接入画质档位（倍率 / 预算 / 换档清缓存 / 加载 key） |
| `Views/TabViews/Tabs.swift` | 设置变更时同步封面画质（覆盖配置文件套用与恢复默认） |
| `Views/Settings/设置分项/1 Reading/文字排版.swift` | 新增「对齐方式」分段控件 + 页脚说明 |
| `Views/Settings/设置分项/2 Library/存储管理.swift` | 预加载改名/收敛 0…5；画质枚举；自动清理页脚；开发者区改 `#if DEBUG` |
| `Views/Settings/设置分项/2 Library/视图与组织.swift` | 移除无效的「显示方式」 |
| `Views/Settings/设置分项/6 System/通用设置.swift` | 移除无效的「界面语言」 |
| `Views/Settings/设置分项/6 System/个性化.swift` | 保留张数改绑 `maxImageCacheCount`；重置背景改用内置浅/深默认值 |

### 6.4 关键实现说明（设计决策）

1. **下线 ≠ 删列。** 全局约束 9 明确「不要直接删字段或改类型」，P0-4 也警告不要为一步到位重建 61 个字段。删列必须新增 `StoreSchemaV3` 并为 V1/V2 冻结 `AppSettings` 副本；本次不做 schema 变更，而是把 14 个字段降级为**只占列的兼容占位**：不进 `fields`、不进 `resetToDefaults()`、UI 无入口、导入被忽略。`retiredNames` 让 DEBUG 守卫继续能点名真正漏掉的字段。
2. **接通前先归位。** `textAlignment` / `preloadPages` / `imageCacheQuality` 从未被读取，存量值不承载用户意图。若直接接通，老用户升级后会突然换对齐方式、突然多预取、封面突然变糊。`SettingsWiringMigration` 在首次启动时统一写回安全默认值（两端对齐 / 2 章 / 标准），与 `PageTurnStyleMigration` 同一纪律。
3. **预取窗口与缓存容量必须同源。** 只把窗口放大到 5 而 `pageCache` 仍是 5，会让刚预取的章立刻被 LRU 淘汰。现在 `ReaderPrefetchWindow.cacheCapacity` = `max(5, ahead + 3)`，默认 2 章时容量仍是 5（内存不回归），上限 5 章时容量 8。
4. **画质档位选「倍率 + 预算」而不是重编码。** 封面是显示驱动的降采样，`standard` 倍率取 1.0，与 P1-1 之前逐字节一致；低档 0.75 省内存，高档 1.25 / 1.5 给裁切与旋转留余量。换档清空 `NSCache` 并以新倍率进 key，不会出现「换了档、屏幕上还是旧图」。
5. **对齐只作用于正文段与引用。** 标题保持左对齐（居中会破坏多级标题的层级感），版权页继续按自身惯例（CJK 居中 / 西文左对齐）。把 `textAlignment` 放进 `stableDigest`，换对齐自动触发整章重排与缓存失效。
6. **`maxImageCacheCount` 是「背景图历史张数」的真身。** 设置页此前写 `@AppStorage("bgImageCacheLimit")`，模型里那一列是死值；现在 UI 直接绑字段，旧键在首次启动时单向往迁后删除，用户已选的张数不会丢。
7. **自动清理必须有全局触发点。** 原先只有「打开存储管理页」才检查，等于承诺了一个平时触发不到的行为；现在启动时在后台量一次分页缓存目录，超过 `cacheSizeLimit` 或设备空间不足就调用 `PaginationCache.purgeDisk()`，主线程只负责 `invalidateAll()`。只动可重建缓存，不碰书、进度、字体。

### 6.5 兼容性与迁移

- **SwiftData schema 未变**：61 个属性一个没删、类型一个没改，旧 store 直接打开；`StoreSchemaV1/V2` 与迁移计划不动。
- **旧设置值**：14 个退休字段可能仍是任意历史值，但没有任何读取方，行为上等同不存在；未来做 V3 删列时再统一清理。
- **旧配置文件**：`SettingsProfileStore` 仍用 `knownNames` 过滤；含退休键 / 未来键的文件只套用认识的项。harness 用「fontSize + currentTheme + customTextColor + libraryViewMode + someFutureKey」验证：只写入 1 项、已知项生效、退休键不落库。
- **存量归位**：`SettingsWiringMigration` 只跑一次（`UserDefaults` 记账），设置行不存在且无旧键时直接记账；二次启动不覆盖用户之后的选择（harness 验证）。
- **旧背景图张数**：`bgImageCacheLimit` 存在时迁入 `maxImageCacheCount`（夹 3…20）并删除旧键；不存在时保留模型当前值。
- **分页缓存**：`textAlignment` 进摘要会让所有旧磁盘缓存键失效一次（预期行为，重排后重建）。
- **回退**：不涉及用户书库数据；如要回退代码，退休字段仍在模型里，旧版本可继续读写。

### 6.6 验证结果

1. **全局类型检查**：145 个 Swift 文件，`swiftc -typecheck` **0 error**，顶层 warning **17 条**（与基线 17 条一致，未新增）。见 `record-evidence/p11/typecheck-summary.txt`。
2. **harness**（`record-evidence/p11/HarnessMain.swift`，`simctl spawn` 在 iPad mini A17 Pro / iOS 26.5 运行）：6 个阶段、**67 条断言全部 PASS**，0 FAIL。输出见 `record-evidence/p11/harness-output.txt`。
   - `fields`（11 条）：61 属性 = 47 字段 + 14 退休；两表互斥；变异全部 47 项后 `resetToDefaults()` 逐项还原；退休字段不进快照、不被重置。
   - `profile`（11 条）：47 项快照全量套用、round-trip 不丢值；旧键混合文件只写入已知项；真实文件导出（剔除退休键）→ 临时 JSON → `importProfile` → 清空后的设置全量恢复。
   - `align`（10 条）：枚举回退；三种对齐产生三个不同摘要；正文段与引用段的 `NSParagraphStyle.alignment` 真的跟随。
   - `prefetch`（17 条）：首/中/末章、单章、`ahead=0`、非法 center、上限收敛、容量联动；运行期缩容淘汰最久未用且不淘汰 pinned 章。
   - `quality`（11 条）：未知档回退；标准档倍率 1.0 / 预算 96MB；倍率与预算单调；换档清缓存、同档不重复清。
   - `migration`（7 条）：真实内存 SwiftData 容器里造「老设置」→ 归位 → 旧键迁入并删除 → 二次启动不覆盖。
3. **设置页快照**（`record-evidence/p11/`，真实视图 + 内存容器）：
   - `settings-typography.png`：「间距与排版」出现带标签的「对齐方式」三档控件，页脚完整；
   - `settings-library.png`：只剩「排序方式」，无「显示方式」；
   - `settings-general.png`：无「界面语言」；
   - `settings-storage.png`：「预加载后续章节：2 章」「封面缓存画质：标准」「空间不足时自动清理」+ 真实行为页脚；
   - `settings-customize.png`：「保留历史图片 5 张」正常显示。
4. **启动冒烟**：替换可执行文件后 `simctl launch` 正常进入首页（`home-after-p11.png`），无迁移 / 守卫相关崩溃。
5. **未验证**：真机（iPad mini A17 Pro 物理机）上的实际翻页 / 封面清晰度主观检查；书库为空，未在真实 EPUB 上肉眼对比三种对齐。逻辑层由 harness 覆盖。

### 6.7 遇到的问题及解决方案

1. **分段控件在 List 里丢掉 label**：首版快照只剩三个色块，用户不知道在调什么。改为 `VStack { Label + Picker.labelsHidden }`，与滑块行同一视觉语言。
2. **新枚举被默认 MainActor 隔离**：`ImageCacheQuality.pixelScale` / `ReaderTextAlignment.resolve` 被 `CoverThumbnail` 的非隔离加载路径引用，一次引入 7 条 warning。把两个枚举标成 `nonisolated enum`、锁标成 `nonisolated static let` 后回到 17 条基线。
3. **预取上限与缓存容量不匹配**：旧 UI 允许 0…20，`pageCache` 固定 5。现在 UI 收敛 0…5、读侧 `normalizedAhead` 兜底、容量按 ahead 推导；默认 2 章时容量不变。
4. **`maxImageCacheCount` 与 `bgImageCacheLimit` 双真值**：直接切换会让老用户已选的张数丢失。改为单向迁移（旧键优先、迁完即删），并保留越界夹取。
5. **`developerMode` 是永远打不开的开关**：没有任何 UI 写它，存储页的目录浏览器因此永远不出现。改为 `#if DEBUG` 编译门控，发布包连代码都不留。
6. **退休字段与 DEBUG 守卫冲突**：字段表删掉 14 项后守卫会把它们报成「漏掉」。新增 `retiredNames` 并从缺失集合中扣除，同时检查两表重叠与退休表过期，避免两张清单各自腐烂。

### 6.8 遗留事项与下一步计划

- **P1-2（下一步）**：`followSystemAppearance` 目前无 UI、无读取方，是 P1-2 的输入；P1-2 需要移除 `MiniReadApp` 的 `.preferredColorScheme(.dark)`，让跟随系统 / 浅色 / 深色三态生效，并统一 `ReadingStatsEngine` 口径。本次刻意没有提前做，避免与 P1-2 冲突。
- **P1-3**：`restoreReaderOnLaunch` 仍在「性能优化 → 实验性功能」，真机四条路径回归通过后再晋升到稳定设置区。
- **未来 schema V3**：删除 14 个退休列（需冻结 `AppSettings` V1/V2 副本 + V2→V3 轻量迁移），步骤见 `StoreSchema.swift` 文件头。
- **P2-1**：`PaginationCache` 内存层仍无 LRU 容量上限；本次只做了预取窗口与封面缓存，未改分页主链路。
- **真机复测**：三种对齐 + 四档画质在真实 EPUB（含插图、长段落）上的观感与内存曲线。

### 6.9 剩余风险

- 老用户首次升级时 `textAlignment` / `preloadPages` / `imageCacheQuality` 会被归位到安全默认值；这是有意为之，但若用户曾通过手改配置文件设过这些值，会被覆盖一次。
- 画质「低」档（0.75 倍）在大屏 iPad 上会让封面略软；「高清」档（1.5 倍）内存预算 192MB，低内存设备可能更早触发 NSCache 回收。
- 启动自动清理是异步的：若首帧后立刻进入阅读，清理可能与首章排版并发；`purgeDisk()` 自带代次锁，最坏情况是首章缓存刚写就被清掉、下次翻页重建，不会读到半截数据。
- 退休字段仍占数据库列与配置文件之外的存储空间；在 V3 之前，导出文件不会再包含它们（这是期望行为）。
- 未在真机验证 VoiceOver 对新「对齐方式」控件的朗读顺序；已补 label/value/hint，但未做实际听读。

---

## P0-5 · EPUB 导入加固（第五阶段）

- **日期**：2026-11-30
- **范围**：仅 P0-5（zip 预检与解压边界 / XML 编码嗅探 / DRM 识别 / 导入错误分类与清理）。未开展 P1-1 及后续阶段。
- **状态**：功能开发 + 类型检查 + 5 阶段 99 条 harness 断言 + 导入错误提示与首页快照完成；真机未实测，见 5.7。

### 5.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 自写 ZIP 中央目录读取器（EOCD / ZIP64 / 逐条元数据），解压前完成边界校验 | 「用 ZipArchive 读取 central directory，限制条目数 / 单文件 / 总量 / 压缩比」 | ✅ |
| 2 | 路径安全：拒绝绝对路径、`..` 段、盘符、UNC、符号链接条目、加密条目 | 「拒绝绝对路径 / `..` / 盘符 / 符号链接；规范化后仍在 staging 内」 | ✅ |
| 3 | 解压期用 `SSZipArchiveDelegate` 按同一套限额复查，越界立刻中止整包 | 「超限或校验失败时中止导入、删除 staging」 | ✅ |
| 4 | 文本编码嗅探：BOM / XML 声明 / HTML meta / UTF-16 零字节特征 → 再用 Kanna 解析 | 「根据 BOM、XML 声明/meta charset、前若干字节判断，再交给 Kanna」 | ✅ |
| 5 | 解码后把声明/meta 的编码改写成 utf-8，避免 libxml2 二次解码 | 「嗅探失败给明确错误，不默默按 UTF-8 解成乱码」 | ✅ |
| 6 | DRM 识别：`rights.xml` / `sinf.xml` / `encryption.xml` 非字体算法 → 拒绝；仅字体混淆 → 放行 | 「检测 encryption.xml 或常见加密标记，确认无法解密时给明确错误」 | ✅ |
| 7 | 错误细分为 6 类（格式不支持 / 体积超限 / 疑似恶意 / 已加密 DRM / XML 编码错误 / 文件损坏），每类独立提示标题 | 「错误页区分格式不支持、体积超限、疑似恶意、DRM、XML 编码错误」 | ✅ |
| 8 | 所有失败路径统一清理 staging 与备份，删除失败只记日志不抛错 | 「所有失败路径清理临时文件，不留孤儿目录」 | ✅ |
| 9 | 元数据解析改为带诊断的 `EPUBBook.load`，container.xml 的 `full-path` 也做路径校验 | 同上（路径穿越不止在 zip 层） | ✅ |
| 10 | SHA-256 去重、串行队列、唯一命名、keepBoth 语义原样保留 | 「SHA-256 去重与保留两者逻辑不变」 | ✅ |

### 5.2 改动文件清单

新增（4 个）：

| 文件 | 说明 |
|------|------|
| `Services/parseFunctions/TextFileDecoder.swift` | 编码嗅探 + 解码 + 声明归一化。`strict`（元数据，判定不了返回 nil）/ `lenient`（正文，兜底容错）两种模式 |
| `Services/FileFunctions/ZIPPreflight.swift` | EOCD / ZIP64 定位、中央目录逐条解析、限额与路径校验、`ZIPInventory` 统计 |
| `Services/FileFunctions/EPUBUnzipGuard.swift` | `SSZipArchiveDelegate` 实现，解压期按同一套限额复查并中止 |
| `Services/FileFunctions/EPUBContentProtection.swift` | DRM / 字体混淆判定 |

修改（9 个）：

| 文件 | 说明 |
|------|------|
| `Services/FileFunctions/epubImpoter.swift` | 主流程改为「预检 → 哈希 → 复制 → 带守卫解压 → 结构 → DRM → 严格解析」，错误枚举扩到 13 例并加 `noticeTitle` / `category`，统一 `discardImportArtifacts` |
| `Services/parseFunctions/ContainerDocument.swift` | 新增 `init(strict:) throws` + `LoadFailure`（unreadable / encodingUndetermined / structureInvalid / opfPathUnsafe），编码走嗅探 |
| `Services/parseFunctions/OPF/OPFDocument.swift` | 同上：`init(strict:) throws` + `LoadFailure`，编码走嗅探 |
| `Services/parseFunctions/NCXDocument.swift` | 编码走嗅探（宽松），XML 失败仍退回 HTML 容错解析 |
| `Services/parseFunctions/epubParser.swift` | 新增 `EPUBBook.LoadFailure` 与 `static load(contentsOf:)`；私有指定初始化器复用同一批属性赋值；原 `init?(contentsOf:)` 行为不变 |
| `Services/parseFunctions/EPUBNavigation.swift` | 新增 `EPUBPath.isSafeRelativePath`（`nonisolated`，zip 与 container.xml 共用）；`readText` / `inspectChapter` 改走嗅探解码 |
| `Views/BookContentUI/UIkit Composer/PVC/MainViewController.swift` | 两处章节读取（正文加载 / 全书页码索引）改走嗅探解码 |
| `Services/Search/ReaderSearchIndexer.swift` | 全书索引的章节读取同上（否则 UTF-16 书会变成搜索盲区） |
| `Views/TabViews/Tabs.swift` | 导入失败提示标题从写死的「导入失败」改为 `error.noticeTitle` |

验证产物（`record-evidence/p05/`）：`HarnessMain.swift`、`SnapshotMain.swift`、`harness-output.txt`、`alert-drm.png`、`alert-bomb.png`、`home-after-p05.png`。

### 5.3 关键实现说明（设计决策）

#### 5.3.1 为什么自己读中央目录，而不是换掉 ZipArchive

ZipArchive 的公开头文件只导出 `SSZipArchive` 类，`unzFile` / `unzGetGlobalInfo` 属于内部 minizip，Swift 侧拿不到；`SSZipArchive` 也没有「列条目」的公开 API。可选方案只有两个：换依赖，或者自己读 zip 元数据。

选后者：
- 中央目录是纯字节结构（EOCD → 逐条 46 字节头），一个文件 180 行就能读完，风险和体量都远小于换依赖；
- 需求本来就是「**拒绝**」而不是「净化」。ZipArchive 自带路径净化，会把 `../../x` 改写成 `x` 继续解压——这与「疑似恶意包要中止」的验收相反；
- 解压仍只走 ZipArchive，依赖、产物、目录结构都不变。

限额（`ZIPPreflightLimits.epub`）：条目 ≤ 8000、单条解压 ≤ 256MB、整包 ≤ 1GB、单条压缩比 ≤ 200∶1、整包 ≤ 120∶1（压缩比只对 ≥1MB 的条目生效，否则几百字节的小文件会误报）、中央目录 ≤ 16MB。取值都留了数倍余量，只拦「明显不是书」的包。

ZIP64：EOCD 里的条目数/偏移被标成 `0xFFFF` / `0xFFFFFFFF` 时，先找 locator（`PK\x06\x07`）再读 ZIP64 结束记录；找不到且条目数就是 65535，按「条目超限」报而不是「文件损坏」——用户该做的动作一样，但文案更贴近事实。

#### 5.3.2 解压期为什么还要复查一次

预检读的是**声明的元数据**。畸形包可以让中央目录写小、本地头写大。ZipArchive 的解压循环在每个条目落盘**之前**回调 `zipArchiveShouldUnzipFileAtIndex:totalFiles:archivePath:fileInfo:`，这里按同一套限额复查，返回 `false` 即中止整包。

一个容易踩空的点：Swift 里这个回调如果不满足 ObjC 选择器，编译器**不会报错**（optional 协议方法），只是永远不被调用。所以 harness 里直接用 `responds(to: NSSelectorFromString("zipArchiveShouldUnzipFileAtIndex:totalFiles:archivePath:fileInfo:"))` 验证运行时确实暴露了该方法——这条断言比「代码看起来对」可靠。

delegate 拿不到条目名（`fileInfo` 里没有），只能按序号标识；真正的路径校验在预检里完成，两边分工明确。

#### 5.3.3 编码嗅探的判定顺序（踩过的坑）

第一版顺序是「BOM → 声明 → UTF-8 合法性 → UTF-16 特征」，结果 **UTF-16LE 无 BOM** 的书被判成 UTF-8：`<?xml` 的 UTF-16LE 字节是 `3C 00 3F 00`，而 NUL 在 UTF-8 里是合法码位，`String(data:encoding:.utf8)` 成功返回，得到一串夹着 NUL 的「合法乱码」。

正确顺序（也是 XML 规范 Appendix F 的思路）：

1. BOM（UTF-8 / UTF-16LE/BE / UTF-32LE/BE）；
2. 开头若干字节的零字节交错 → 判 UTF-16 字节序，并**用它去读声明**；
3. XML 声明 `encoding="…"`（作者写下的契约，优先于字节序推测）；
4. HTML `<meta charset>`（含 `content="text/html; charset=…"`）；
5. 都没有才用字节序探测结果，最后才试 UTF-8。

`.strict` 下「声明了未知编码」和「既非 UTF-8 也非 UTF-16」都返回 nil，由导入层转成「XML 编码错误」；`.lenient`（正文）退化为 UTF-8 容错解码——目录和正文是可退化信息，不该因为一个坏字节让整章打不开。

#### 5.3.4 为什么解码后要改写声明

把 UTF-16 解成 Swift `String` 再交给 Kanna 时，数据已经是 UTF-8，但文件里还写着 `encoding="utf-16"`。libxml2 会按声明再解一次，结果解析失败或乱码。所以 `normalizeDeclaredEncoding` 只改开头 4KB 内的编码名（保留 `standalone` 等其它属性、保留引号风格），HTML 的 `charset=` 同理。这是「嗅探」能真正生效的前提，不是可选优化。

#### 5.3.5 DRM 与字体混淆的分界

商业 EPUB 里 `META-INF/encryption.xml` 很常见，但多数只混淆**字体**（`http://www.idpf.org/2008/embedding`、`http://ns.adobe.com/pdf/enc#RC`），正文完全可读。把这类书当 DRM 拒掉会误伤大量正常书。

判定：`rights.xml`（Adobe ADEPT）/ `sinf.xml`（FairPlay）存在 → DRM；`encryption.xml` 的每条 `EncryptedData` 必须**同时**满足「算法在字体混淆白名单」且「目标是字体扩展名」才放行，否则 DRM。空壳 `encryption.xml`（没有 EncryptedData）视为干净。

字体混淆不做去混淆（不在本阶段范围）：这类书正常导入，但内嵌字体注册后字形是错的，排版会退回系统字体。

#### 5.3.6 错误分类与清理

`EPUBImportError` 增加 `noticeTitle`（提示框标题）与 `category`（稳定标识，供日志与断言）。标题分 6 类：无法读取文件 / 无法写入书库 / 文件已损坏 / 格式不支持 / 体积超限 / 疑似恶意文件 / 已加密 DRM / XML 编码错误。UI 侧只改了标题来源，提示结构不变。

所有失败路径走同一个 `discardImportArtifacts(extrSubdir:backupURL:context:)`：逐项删除、失败只 `print`（孤儿目录由 `StorageCleaner` 按「目录在、书库无记录」回收）。刻意不让清理失败冒泡——删不掉不是导入失败的理由，但留下记录便于排查。

#### 5.3.7 解析栈的「诊断化」而不是「重写」

`EPUBBook.init?(contentsOf:)` 只有一个 nil，导入层无法区分「不是 EPUB」和「编码读不出来」。做法是给 `ContainerDocument` / `OPFDocument` 各加一个 `init(strict:) throws`，原来的 `init?` 变成 `try?` 的薄包装；`EPUBBook` 加 `static load(contentsOf:) -> Result<_, LoadFailure>` 与一个私有的「只装配不做 IO」的指定初始化器。既有调用方（目录面板 / 元数据编辑 / FunctionTest）一行都不用改。

顺带补了一处真实漏洞：`container.xml` 的 `rootfile/@full-path` 以前直接拼磁盘路径，`../../../../etc/passwd` 会被当成 OPF 去读。现在与 zip 条目共用 `EPUBPath.isSafeRelativePath`。

### 5.4 兼容性

- **旧书**：已解压的书不受影响（导入只在新增时执行）；旧 `bookItem.importHash` 为空串，去重逻辑不变。
- **旧设置 / 旧库**：本阶段不碰 SwiftData 与 AppSettings，schema 不变（仍是 V2）。
- **行为差异（有意）**：
  1. 条目数 > 8000、单条解压 > 256MB、整包 > 1GB 的包现在会被拒绝。正常 EPUB 远低于这些阈值（一本 300 页带图的书通常 < 50MB）。
  2. 含 `..` / 绝对路径 / 符号链接的包从「被净化后继续解压」改为「直接拒绝」。这类包在合法书里不存在。
  3. `encryption.xml` 里出现非字体算法现在会在写库前拒绝，而不是导入一本打不开的书。
- **编码**：UTF-8 / ASCII / UTF-16（含无 BOM）/ GBK 等 IANA 编码均可解析；判定不了的返回明确错误而不是乱码。

### 5.5 验证结果

#### 5.5.1 全局类型检查（PROMPT.md 配方）

- **142 个 Swift 文件**（基线 138，新增 4），**0 error**；
- **34 条 warning，与基线逐条 diff 完全一致**（基线是 17 条真实 warning + 17 条续行格式重复），本阶段零新增。

#### 5.5.2 harness（`record-evidence/p05/HarnessMain.swift`，`simctl spawn` 在 iPad mini A17 Pro / iOS 26.5 运行）

5 个阶段、**99 条断言全部 PASS**，输出见 `harness-output.txt`：

| 阶段 | 断言数 | 覆盖内容 |
|------|--------|----------|
| `zip` | 20 | 正常包统计；`../../`、`/etc/passwd`、`C:\`、符号链接、加密条目被拒；条目数 / 单条体积 / 整包体积 / 压缩比超限被拒；非 zip 与空文件识别；路径判定函数 6 组边界 |
| `encoding` | 24 | UTF-8、UTF-16LE/BE（有/无 BOM）、GBK+meta 解码；未知编码严格模式返回 nil / 宽松模式兜底；声明改写保留 `standalone`；磁盘文件读取；UTF-16 章节 → `ChapterHTMLParser` 解析出标题与段落 |
| `protection` | 6 | 无标记 clear、rights.xml / sinf.xml / AES → DRM、仅字体混淆 → obfuscatedFonts(1)、空壳 encryption.xml → clear |
| `guard` | 7 | **ObjC 选择器确实暴露**；正常条目放行；条目数 / 单条体积 / 加密标志中止；拒绝后持续拒绝 |
| `import` | 42 | 正常 EPUB 与 **UTF-16 合规 EPUB** 端到端导入（书名/作者/哈希/目录/备份/baseURL 逐项）；同文件两次导入哈希一致且目录不覆盖；DRM / AES / 缺 container / container 指向归档外 / OPF 编码未知 / zip 炸弹 / 路径穿越 全部按预期分类拒绝；**失败路径零残留**（staging 与备份目录前后快照对比） |

#### 5.5.3 UI（iPad mini A17 Pro / iOS 26.5 模拟器）

| 场景 | 结果 | 证据 |
|------|------|------|
| 含本次改动的 App 启动 | 首页正常渲染（Home / 统计卡 / Collections），无崩溃 | `home-after-p05.png` |
| DRM 错误提示 | 标题「已加密 / DRM 保护」+ 完整说明，无裁切 | `alert-drm.png` |
| 疑似恶意包提示 | 标题「疑似恶意文件」+ 压缩比与文件名，无裁切 | `alert-bomb.png` |

> 提示快照用真实 `EPUBImportError` 文案渲染系统 Alert（`SnapshotMain.swift`），验证的是**用户最终看到的文字与排版**；提示的触发路径由 `import` 阶段的分类断言覆盖。测试后已把正式 App 二进制装回并删除测试数据。

### 5.6 遇到的问题及解决方案

| 问题 | 根因 | 解决 |
|------|------|------|
| UTF-16LE 无 BOM 的书被判成 UTF-8，解出带 NUL 的「合法乱码」 | NUL 是合法 UTF-8 码位，`String(data:encoding:.utf8)` 会成功 | 把零字节特征探测提到 UTF-8 合法性之前，再用它读声明（见 5.3.3） |
| `EPUBPath` 是 MainActor 默认隔离，`ZIPPreflight`（nonisolated）调用它报 `ActorIsolatedCall` | 工程开了 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` | 给 `isSafeRelativePath` 标 `nonisolated`；新增的四个服务类型整体标 `nonisolated`，可在导入队列安全执行 |
| delegate 回调「写了但不确定会不会被调用」 | ObjC optional 协议方法名不匹配时编译器不报错 | harness 断言 `responds(to:)`（见 5.3.2） |
| 模拟器启动后落到「书库暂时打不开」错误页 | 容器里 11/29 23:50 生成的 store 是由**中间版本**（P0-3 重构版本表之前）写入的，SwiftData 报 `Cannot use staged migration with an unknown model version`（134504），`openReadOnly` 也打不开 | 与本次改动无关：探测程序证明「全新位置 + 当前 schema + 迁移计划」可以正常建库。把该测试库移到 `/tmp/p05-stale-store/` 后重启即恢复首页。**列为 P0-4 的遗留边界**（见 5.7） |
| 编译脚本 `ld: open() failed, errno=21 (Is a directory)` | 输出路径与已存在的目录同名 | 工具脚本问题，换输出文件名即可 |

### 5.7 遗留事项与下一步

1. **P1-1 设置字段治理**（PROMPT.md 推荐的下一阶段）：字段审计表 → textAlignment / preloadPages / imageCacheQuality 接通或下线。本阶段未触碰 AppSettings。
2. **P0-4 的真实边界：未知模型版本的老 store**。`openReadOnly` 兜底现在按版本表从新到旧试，但对「版本哈希不在表里」的库仍然全失败，用户只能看到错误页（进程不崩，符合 P0-4 的降级目标）。要不要为这种库加「V0 兼容 / 引导清库」需要产品决策，建议放到 P1 阶段单独处理。
3. **字体混淆不去混淆**：这类书能导入、正文可读，但内嵌字体会退回系统字体。若要做，需要在字体注册链路上按 IDPF/Adobe 算法解混淆。
4. **大图 EPUB 未降采样**：本阶段只限制体积，不压缩图片；内存/磁盘优化属 P2-1。
5. **未做真机验证**：全部证据来自模拟器（iPad mini A17 Pro / iOS 26.5）与进程内 harness；真机的文件 App 选择器、iCloud Drive 安全作用域、真机磁盘配额未实测。

### 5.8 剩余风险

- **限额是拍出来的**：8000 条目 / 256MB / 1GB / 200∶1 没有真实书库分布支撑。若用户反馈「正常书被拒」，优先调 `ZIPPreflightLimits.epub`，不要改判定逻辑。
- **ZIP64 只做了「读得出就校验」**：>4GB 的包会被 1GB 总限额先拦下，ZIP64 分支实际只在条目数/偏移溢出时走到；分支本身没有大包实测。
- **编码嗅探的 GBK 分支依赖系统 IANA 表**：GB18030 在 iOS 上可用（harness 已验证），但 Shift-JIS / EUC-KR 等未逐一实测。
- **`container.xml` 的路径校验用了字符串前缀比较**：`load` 里 `opfURL.path.hasPrefix(baseURL.path)` 对 `/a/book` 与 `/a/book2` 这种同前缀目录会误判为「在内部」。前面已有 `isSafeRelativePath` 挡掉 `..` 与绝对路径，这条只是二次防御，当前不构成绕过；若将来放宽第一道校验需要同步改成按路径分量比较。
- **导入提示的 UI 只验证了文案与排版**，未做「点击导入 → 选择恶意文件 → 看到提示」的 UI 自动化点击流（需要驱动系统文件选择器）。

---

## P0-2 · 正文 VoiceOver 与 Dynamic Type（第四阶段）

- **日期**：2026-11-30
- **范围**：仅 P0-2（正文无障碍元素 + 系统字号缩放）。未开展 P0-5（导入加固）及后续阶段。
- **状态**：功能开发 + 类型检查 + 75 条 harness 断言 + 4 组排版/焦点框截图完成；真机 VoiceOver 与 App 内改系统字号未实测，见 4.7。

### 4.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 字号策略：`AppSettings.fontSize` 为基准 × 系统档位倍率，夹在 10…72pt | 「基准字号 + 系统缩放因子，不相加」 | ✅ |
| 2 | 有效字号进分页摘要；四边距按**有效**字号裁剪 | 极端字号下正文不被裁 | ✅ |
| 3 | `PaginationConfig.typeScale` 不参与摘要（有效字号相同 → 版面相同 → 共用缓存） | 缓存不来回失效 | ✅ |
| 4 | 监听 `UIContentSizeCategory.didChangeNotification`，在当前 MainActor 上走同一条重排序列 | 「重算排版 + 分页」 | ✅ |
| 5 | `appliedTypeScale` / `systemTypeScale` 分离：旧摘要用旧倍率，新加载用新倍率 | 系统字号变化能被识别为「排版变了」 | ✅ |
| 6 | 重排后位置：复用 P0-3 的 `repaginationAnchor`（字符锚点） | 重排后回到原句 | ✅ |
| 7 | 页码、进度、整书页数索引、搜索索引随同一次重排更新 | 「正文变了页码也要变」 | ✅ |
| 8 | 页眉/页脚字号跟随倍率（上界 26pt）；扉页书名/作者同源 | 极端字号下 chrome 不突兀 | ✅ |
| 9 | 排版产物写入段落语义属性：标题层级 / 引用 / 列表 / 图片 + alt | VoiceOver 标题与图片语义 | ✅ |
| 10 | 正文按**段落**暴露 `UIAccessibilityElement`，label 为真实文本、frame 为逐行几何 | 「不要塞进一个巨型元素」 | ✅ |
| 11 | traits：标题 `.header`+`.staticText`、图片 `.image`、正文 `.staticText`、标注 `.button` | 「合适的 accessibilityTraits」 | ✅ |
| 12 | 标注避让：段落焦点框从标注**逐行**矩形里扣除，多行段落对并集再扣一次 | 「焦点与命中测试不互相抢」 | ✅ |
| 13 | 阅读顺序：标注插在所属段落**之后**，不是永远页首/页尾 | 朗读顺序与纸面一致 | ✅ |
| 14 | 饰纹（`·  ·  ·`）/ 纯空白段不朗读；跨页段落只读本页可见部分 | 朗读不夹噪音 | ✅ |
| 15 | 图片段落朗读「图片：alt」，不朗读附件占位符 | 图片可被听见 | ✅ |
| 16 | 元素按页构建并缓存，标注变化才失效 | 「避免每次 draw 重建整章元素」 | ✅ |
| 17 | 设置页：字号标注为「基准」，页脚说明「相乘不相加」 | 「行为可解释」 | ✅ |

### 4.2 改动文件清单

| 文件 | 说明 |
|------|------|
| `Services/TextPagelization/ReaderTypeScale.swift` | 新增。12 档系统字号 → 倍率表；`effectiveFontSize` / `chromeFontSize` 的上下界；纯值表，可独立验证 |
| `Services/TextPagelization/ReaderTextSemantics.swift` | 新增。`ReaderTextRole`（body/h1-h4/quote/listItem/image）+ 两个富文本属性键 + 读取入口 |
| `Views/BookContentUI/UIkit Composer/TextRender/ReaderAccessibilityText.swift` | 新增。页内段落切分、朗读文本归一、饰纹过滤、焦点框逐行扣除（矩形相减）、多行并集收紧 |
| `Services/TextPagelization/ChapterTypography.swift` | `PaginationConfig` 增加 `typeScale`；从设置构造时先算有效字号、边距按有效字号裁剪；标题/引用/列表/图片写语义属性；`contentSchemaVersion` v4 → v5 |
| `Views/BookContentUI/UIkit Composer/PVC/MainViewController.swift` | `appliedTypeScale` / `systemTypeScale` / `makePaginationConfig`；系统字号通知与处理；摘要用旧倍率、加载用新倍率；首屏对齐当前档位；`makeControllers` 改收配置快照 |
| `Views/BookContentUI/UIkit Composer/UITextVC/TextVC.swift` | 接收 `typeScale`；页眉/页脚字号 = 16 × 倍率，收在 26pt |
| `Views/BookContentUI/UIkit Composer/UITextVC/CoverPageViewController.swift` | 接收 `typeScale`；书名/作者/间距按有效字号分层，书名夹在正文上界 |
| `Views/BookContentUI/UIkit Composer/TextRender/TextRenderView.swift` | 重写 `accessibilityElements`：段落 + 图片 + 标注，插序、traits、按页缓存；附件焦点框用整行 `boundingRect` |
| `Views/Settings/设置分项/1 Reading/文字排版.swift` | 字号显示「基准 Npt」；字体排印段补「相乘而非相加」说明 |
| `record-evidence/p02/` | harness 源码、75 条断言输出、8 张截图（4 组版面 + 4 组焦点框） |
| `record-evidence/p01/SnapshotMain.swift` | 配置构造补 `typeScale: 1`（P0-1 证据保持可编译） |
| `record.md` | 本文件 |

### 4.3 关键实现说明（设计决策）

**① 两个字号是乘法，不是加法**
`AppSettings.fontSize`（10…50pt）是读者对正文的偏好，有字号单位；`UIContentSizeCategory` 是系统级"相对默认档放大多少"，没有字号单位。把档位折成 pt 再相加，等于让两次偏好各算一遍绝对值（基准 50 + AX5 的 43 = 93pt），两个偏好还会互相污染。这里只做一件事：`有效字号 = clamp(基准 × 倍率, 10, 72)`。

**② 倍率表在 AX 段刻意收敛**
系统正文在 AX5 的倍率约 3.1×，直接乘到 28pt 上是 87pt——一页三四个字，翻页成本高于收益。表里 AX5 取 2.1，再叠 72pt 上界：**读者仍可继续调大系统字号，只是阅读器不再线性跟满**。下界 10pt 与设置滑块一致，损坏设置（0）也不会排出 0pt 正文。

**③ 摘要只吃有效字号**
`typeScale` 放进 `PaginationConfig` 但不进 `stableDigest`：两套"基准 × 倍率"只要有效字号相同，TextKit 版面逐点相同，共用缓存是正确的；把倍率也塞进摘要会让同一版面产生两份磁盘缓存。它留在配置里是为了让**页眉/页脚**与本次正文用同一个倍率（否则重排窗口里页脚字号会来自另一个时刻的系统档位）。

**④ 为什么需要两个倍率字段**
Dynamic Type 通知到达时，若只有一个字段，`previousDigest` 会用新倍率去算旧版面 → `layoutChanged` 恒为 false → 正文永远不重排。`appliedTypeScale` 记录"已上屏的版面用的倍率"，`systemTypeScale` 读当前系统档位；`applySettingsChange` 用旧值算旧摘要、新值算新摘要，认定变化后才把新值写回 `appliedTypeScale`（且写在 `reloadPages()` 之前，保证本次重排整批使用新倍率）。

**⑤ 语义属性跟着富文本走，而不是另存一份块结构**
磁盘分页缓存只存整章富文本（`DiskEntry` 只有 attributedString / pageCount / anchors），块数组（`ChapterBlock`）留在解析侧。把"这是标题 / 这是图片 + alt"写成富文本属性，缓存命中时语义天然还在，也不会与正文漂移。代价是 `contentSchemaVersion` 升到 v5：旧磁盘缓存不可达、首次打开要重排一次（一次性、后台）。否决的方案：按"字号比正文大"猜标题——字体/字重一变就可能误判，且图片 alt 猜不出来。

**⑥ 段落粒度，而不是整页或整行**
整页一个元素，读屏用户只能"从头听到尾或跳过整页"；按行切又会在每行末尾硬断句。按段落切与 DOM/阅读本身的粒度一致；跨页段落在两页各出现一次，各自只朗读本页看得见的部分（与翻页顺序一致）。

**⑦ 焦点框避让：扣洞 + 并集再收紧**
标注的焦点框与段落框如果完全重叠，触摸探索会"想点笔记却读了一遍正文"。做法：
1. 逐行取标注矩形（不用整段外接矩形，否则跨行标注会把短行右侧空白也框进去）；
2. 每个段落行矩形减去这些洞，取剩余最大的一块；
3. 多行段落的逐行残片取并集后**再扣一次**——外接矩形没法是凹的，不二次收紧就会把中间那行被挖走的区域重新框回来；
4. 整段都被标注盖住时不返回空框，而是回退原框：宁可重叠，也不能让正文在无障碍树里消失。
局限（如实记录）：`accessibilityFrame` 只有一个矩形，多行段落中间夹一处标注时仍可能框到标注的一部分；要彻底解决得把段落按行拆成多个元素，会牺牲段落粒度，本次不做。

**⑧ 缓存与性能**
`accessibilityElements` 每次被问都会走段落切分 + 逐行取几何，VoiceOver 一次朗读里会反复问。按页缓存，只有标注投影变化（`annotationStateDidChange`）才失效；正文与排版在视图生命周期内不变。构建成本 = 本页段落数 × 行数，与章节长度无关。

**⑨ 页眉/页脚跟着长，但收在 26pt**
正文在 AX5 会到两倍多，页脚还钉在 16pt 会像另一套界面；但页码/标题不是正文，长到 30pt 以上会抢版面。扉页书名/作者同样按有效字号分层，书名另收在 72pt。

### 4.4 兼容性

- **数据**：无 schema 变更、无迁移、无新增设置字段。`AppSettings` 61 个字段未动，`SettingsProfileSchema` 无需同步。
- **分页缓存**：`contentSchemaVersion` v4 → v5，旧磁盘条目在新键下不可达；不删用户数据，旧文件由缓存压力/「清除缓存」回收。首次打开旧书会重排一次（后台）。
- **旧书 / 旧设置**：书库目录、EPUB 源文件、阅读位置、书签/标注全部不受影响；字号设置仍是 10…50 的基准值，语义不变。
- **未接通的设置**：`textAlignment` 等 P1-1 的悬空字段本次不碰，避免与下一阶段冲突。
- **降级**：把代码退回 P0-1 版本可正常打开同一 store（本次没有 schema 改动）；只是 v5 缓存文件读不到，会重排。

### 4.5 验证结果

**全局类型检查（PROMPT.md 配方）**：138 个 Swift 文件（P0-1 后 135 + 新增 3），**0 error**，**17 条 warning**，与基线 17 条逐条一致（无新增）。

**harness（`record-evidence/p02/HarnessMain.swift`，`simctl spawn` 在 iPad mini A17 Pro / iOS 26.5 运行）**：5 个阶段、**75 条断言全部 PASS**，输出见 `harness-output.txt`。

| 阶段 | 条数 | 覆盖 |
|------|------|------|
| `scale` | 20 | 12 档倍率严格递增、`.large`=1、未知档回退；28×AX5=58.8（乘法口径）、10pt/72pt 上下界、0pt 损坏值；页脚 16→26pt；配置字号与摘要联动、`typeScale` 不进摘要；极端字号边距收缩且版心仍容四行；真实排版页数在 AX5 下显著增加（断言 AX5 > 默认档）；整书页码随章页数变化；字符锚点在两套排版下都落在包含该字符的页 |
| `semantics` | 13 | 标题/引用/列表/图片角色落在正确的块偏移；正文段不写属性；图片 alt 可读；**归档→解档后语义仍在**（缓存命中路径） |
| `text` | 23 | 整页切 3 段（饰纹不读）、不换行空格归一、跨页段落只读本页、饰纹页/纯换行页/越界页返回空、焦点框让开标注、整段被覆盖时回退、矩形相减面积守恒且残片不与洞相交、图片朗读 alt、饰纹判定 |
| `layout` | 5 | 真实排版下逐页都有段落元素、朗读文本确实是本页文字、页首偏移严格递增（默认档与 AX5）、首页有标题角色、AX5 下按字符锚点仍能定位 |
| `view` | 14 | 真实 `TextRenderView`：段落元素 ≥2、标题带 `.header`、每个元素有 label 与 frame、**元素缓存复用同一批对象**、标注新增 1 元素且带 `.button`、笔记作为 value、三个自定义动作、标注插在段落之间、删除标注后恢复、空章返回空数组不崩 |

**离屏快照（真实 `TextViewControllerTest` + 真实 `ChapterLayout` + 真实 `TextRenderView` 绘制）**：

| 场景 | 结果 | 证据 |
|------|------|------|
| 基准 20 · 默认档 | 2 页；7 个元素（1 标题 + 5 段/列表 + 1 标注），逐段绿框、标题红框、标注蓝框 | `page-large.png` / `frames-large.png` |
| 基准 20 · AX3 | 3 页；字号 36pt，标题 54pt，约 9 字/行，无裁切 | `page-ax3.png` / `frames-ax3.png` |
| 基准 20 · AX5 | 4 页；字号 42pt，标题换两行；标题红框自动落到标注下方（不与蓝框重叠） | `page-ax5.png` / `frames-ax5.png` |
| 基准 50 · AX5（夹到 72pt） | 9 页；72pt 下每行 4~6 字，仍能翻页、无裁切 | `page-max.png` / `frames-max.png` |

> 快照做法：harness 在模拟器进程内用 `UIGraphicsImageRenderer` 渲染真实 `TextVC` 的图层；焦点框叠加图按元素 `accessibilityFrameInContainerSpace` 转坐标系后用红（标题）/绿（正文）/蓝（标注）描边。

### 4.6 遇到的问题及解决方案

| 问题 | 解决 |
|------|------|
| 新增 `NSAttributedString.Key` 静态属性在非隔离的段落构建器里被读 → 2 条 Swift 6 隔离 warning | 键声明为 `nonisolated static let`（不可变 Sendable 常量），warning 回到 17 条基线 |
| `runBookPageCountIndexing` 里 `let pageSize` 改造后无人使用 → 新增 warning | 删除该局部变量 |
| harness `system` 阶段想断言"进程读到的系统档位"，但非 App 进程里 `UIApplication.shared.preferredContentSizeCategory` 为空、倍率恒 1.0 | 删掉该阶段，不做假断言；系统档位 → 倍率的映射改由 `scale` 阶段逐档覆盖，真机/App 内验证列入遗留 |
| 标注元素原先排在段落**之前**（先听到"笔记：…"再听到正文） | 先放段落，再把落在它区间内的标注插入其后 |
| 多行段落的逐行残片取并集后，中间那行被挖走的区域又被框回来 | 对并集再执行一次 `largestRemainder`（扣洞取最大块） |
| 图片段落的焦点框被 `lineRects` 按 `font.lineHeight` 裁成一条细带 | 附件单独走 `layoutManager.boundingRect(forGlyphRange:in:)` 取整行 |
| 真实图片缺失时 role=image 但没有 alt 属性（走的是占位文本路径） | harness 改为写一张真 PNG 走附件路径；占位文本路径的朗读文本就用正文本身 |

### 4.7 遗留事项与下一步

1. **下一步（按 PROMPT.md 顺序）：P0-5 EPUB 导入加固**（ZIP 预检、XML 编码嗅探、DRM 提示、错误分型）。
2. **App 内 Dynamic Type 实测被环境阻塞**：模拟器容器仍是 P0-3 记录的 `134504` 污染态（启动即书库错误页），进不了阅读器；非 App 的 harness 进程又读不到系统档位。恢复容器或换一台干净设备后，按这几步补测：设置 → 显示与亮度 → 文字大小 → AX5 → 回 App 打开书 → 页数/页码变化且位置不丢 → 调回默认档再确认一次。
3. **真机 VoiceOver 回归清单**（未做）：逐段左右滑动朗读、标题是否报「标题」、图片是否报 alt、标注双击是否弹菜单、自定义动作是否可用、页码/章节标题是否可聚焦。
4. **焦点框单矩形局限**：多行段落中间夹标注时，框仍可能覆盖标注的一部分。若要彻底分离，需要把段落拆成「标注前 / 标注后」两段元素——会牺牲段落粒度，留待产品判断。
5. **超大字号下的首行缩进**：`firstLineHeadIndent = fontSize × 2`，72pt 时缩进 144pt，首行只剩两三个字。若要优化，可在 `fontSize > 40` 时把缩进降为一字（需同时进 `contentSchemaVersion` 或摘要）。
6. **扉页书名上界 72pt**：与正文上界一致；若产品要求书名更大，需要单独设计（当前 1.3/1.8 倍会被上界夹住）。
7. **列表项朗读带项目符号**：label 以「• 」开头（保留列表语义），VoiceOver 可能读作「bullet」；若嫌噪音，可去掉前缀并在角色上补语义。

### 4.8 剩余风险

- **v5 缓存失效成本**：升级后首次打开每本书会重排当前章 + 后台整书索引；大书首屏会比平时慢一次。没有数据风险。
- **系统字号极值时版面很"碎"**：72pt 下每页 4~6 字、页数接近原来的 4~5 倍，整书页数索引与搜索索引的构建时间同比上升（仍在后台，不阻塞首屏）。
- **iPad 窗口级文字大小**：倍率优先取 `view.traitCollection.preferredContentSizeCategory`，App 级偏好只作兜底；分屏/台前调度下窗口 trait 变化的时序未真机验证。
- **VoiceOver 朗读顺序**依赖 UIKit 对 sibling（页眉 label 与正文元素）的几何排序；正文内部顺序由我们保证，跨视图顺序未真机验证。
- **`ReaderTextRole` 只用于无障碍**：正文/引用/列表目前不给额外 traits（引用与正文同为 `.staticText`），若将来要"引用"语义需要新增 trait 策略。

---


## P0-1 · 正文搜索：章节内 → 全书索引（第三阶段）

- **日期**：2026-11-30
- **范围**：仅 P0-1（正文搜索 + 临时高亮）。未开展 P0-2（VoiceOver / Dynamic Type）及后续阶段。
- **状态**：功能开发 + 类型检查 + 90 条 harness 断言 + 模拟器快照全部完成；未做真机 VoiceOver 与 UI 自动化点击，见 4.7。

### 4.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 搜索文本归一化：空白/标点丢弃、大小写折叠、全角折半角、符号保留 | 中文子串、大小写不敏感、空白/标点归一 | ✅ |
| 2 | 折叠坐标 → 原文 UTF-16 偏移的可逆映射（组合字符/emoji 不劈开） | 命中 range 精确 | ✅ |
| 3 | 章节索引 `ChapterSearchDocument`：块原文 + 每页起始偏移 + 文本长度 | 复用块结构/blockOffsets，不反推富文本 | ✅ |
| 4 | 命中模型：src / 章序号 / 章名 / 字符偏移 / 长度 / 页号 / 上下文 / 上下文高亮 | 结果至少含这些字段 | ✅ |
| 5 | 上下文摘要：空白折叠、首尾省略号、命中在摘要里的精确 range | 上下文命中词可视觉区分 | ✅ |
| 6 | 当前章优先索引 → 后台逐章扫描（`Task` + 代次 + `Task.isCancelled`） | 章节内先稳、再扩全书 | ✅ |
| 7 | 索引作废：换书 / 改排版 / 尺寸变化 / 章序变化 | 旧索引不得盖新排版 | ✅ |
| 8 | 阅读器搜索入口（iPad 顶部按钮组 / iPhone 底部按钮组） | 阅读器外壳有入口 | ✅ |
| 9 | 面板：输入框、清空、结果列表、命中底色、上一处/下一处、初始/搜索中/无结果/有结果四态、索引进度 | 结果面板完整 | ✅ |
| 10 | 点击结果落页：复用字符锚点跳转链路，落页后点亮临时高亮 | 点击落到命中位置并高亮 | ✅ |
| 11 | 高亮清理：改关键词 / 关闭面板 / 任何落页 / 离开阅读器 | 不留旧高亮 | ✅ |
| 12 | 无障碍：输入框、清空、关闭、每条结果、上一处/下一处均有 label/hint；Reduce Motion 不做强制动画 | VoiceOver 可读、无强制动画 | ✅（代码级，未真机朗读） |
| 13 | `ChapterRender.Outcome` 顺带产出搜索块，索引不再额外排版一次 | 复用同一渲染入口 | ✅ |

### 4.2 改动文件清单

| 文件 | 说明 |
|------|------|
| `Services/Search/SearchText.swift` | 新增。归一化、折叠映射、命中查找、上下文摘要；纯 Foundation，可独立验证 |
| `Services/Search/ChapterSearch.swift` | 新增。`SearchBlockText` / `ChapterSearchDocument`（页号二分）/ `ChapterSearchHit` / 匹配入口 / 搜索输出与进度模型 / 面板四态枚举 |
| `Services/Search/ReaderSearchIndexer.swift` | 新增。索引会话（书 + 章序 + 标题 + 排版摘要）、当前章优先、后台逐章扫描、代次与取消；`ReaderSearchHost` 协议 |
| `Views/BookContentUI/ReaderSearchPanel.swift` | 新增。搜索面板（输入、结果、命中底色、上一处/下一处、空态、进度、无障碍） |
| `Services/TextPagelization/ChapterTypography.swift` | `listItemPrefix` 常量（排版与搜索共用）；新增 `searchableBlocks`（块原文 + 整章偏移） |
| `Services/TextPagelization/ChapterRender.swift` | `Outcome` 新增 `searchBlocks`；前置页（版权/扉页）为空 |
| `Services/TextPagelization/ChapterLayout.swift` | 新增 `SearchHighlightState` + 章内观察者；`ChapterLayout.searchHighlight` 关联对象 |
| `Views/BookContentUI/UIkit Composer/TextRender/TextRenderView.swift` | 观察搜索高亮并绘制（暖黄底 + 细描边，画在字形之下） |
| `Views/BookContentUI/UIkit Composer/UITextVC/TextVC.swift` | `applySearchHighlight(_:)`、`sharedChapterLayout` |
| `Views/BookContentUI/UIkit Composer/PVC/MainViewController.swift` | 持有索引器；`navigateTo`/`jumpTo` 增加 `highlightLength`；落页清高亮；搜索宿主实现；排版/尺寸/章序变化时作废索引；representable 注册与拆除 |
| `Models/ReaderTOC.swift` | `TOCJumpRequest.searchHighlightLength` |
| `View Model/ContentsPanelModel.swift` | 搜索状态机（防抖、四态、进度、选中项）、跳转意图、上一处/下一处、attach/end |
| `Views/BookContentUI/BookContent.swift` | 搜索按钮；面板呈现（iPad 浮层 / iPhone sheet）；与目录面板互斥；离场清理 |
| `record-evidence/p01/` | harness 源码、90 条断言输出、5 张截图 |
| `record.md` | 本文件 |

### 4.3 关键实现说明（设计决策）

**① 坐标只有一套：整章排版文本里的字符偏移**
搜索命中直接产出 `characterOffset`，与 `ChapterLayout` 分页、书签锚点、`PageProgress.characterOffset` 完全同源。跳转走既有 `TOCJumpRequest → jumpTo → showPages(explicitArrayIndex:)` 链路，没有"搜索页码"这种第二个坐标系。页号只是展示值：索引里存「每页首字符偏移」，命中时二分得到章内页号；因此后台索引不需要把 `ChapterLayout` 留在内存里。

**② 归一化不能"一刀切丢标点"**
`#`、`%`、`&` 在 Unicode 里是 Po（标点），一刀切会把 `#1` 折成 `1`、`50%` 折成 `50`，命中一大片无关内容。实际规则：ASCII 侧只丢"分隔性标点"（逗号/句号/引号/括号/连字符），保留可出现在词内的符号（`# % & @ $ _ + = / \ * ~ ^ | < >`）；非 ASCII 侧只丢标点，保留文字、货币与数学符号；全角 ASCII（U+FF01…FF5E）先折半角。中文因此能"你好世界"搜到"你好，世界"。

**③ 搜索块来自排版同一趟，不从富文本反推**
`ChapterTypography.typeset` 追加每个块时记录 `blockOffsets`；`searchableBlocks` 只用「块原文 + 块起点」推出可搜索单元。列表项要跳过项目符号：`listItemPrefix` 提成常量，排版与搜索共用，前缀长度一旦漂移命中就会指到前一个字。图片/分隔线不参与搜索（附件与饰纹不是作者正文）。

**④ 索引只留必要字段**
每章：块原文 + 每页起始偏移（一章几百个 Int）+ 文本总长。不缓存富文本、不持有 `ChapterLayout`、不落盘。一本 60 万字的书约等于正文本身的内存占用；换书/退出阅读器即释放。

**⑤ 当前章优先 + 后台扫描 + 代次**
第一次搜索先 `await` 建当前章（读者在等这一章的结果），随后 `Task` 逐章扫描其余章节。每个章节边界都校验 `Task.isCancelled` 与代次；换书/改排版调用 `invalidate()` 换代次并取消任务。扫描每 6 章回调一次外壳，外壳用同一关键词重跑「已建好的索引」，不重新排版。

**⑥ 临时高亮与标注彻底分离**
`ChapterLayout.searchHighlight` 是章级关联状态（与 `SelectionState` 同构、弱观察者表），只存在内存里：不写 `ReaderAnnotation`、不产生书签/笔记、不落盘。任何一次 `showPages` 先清旧高亮，搜索跳转在落页后重新点亮本次命中；改关键词、关面板、离开阅读器也都清。

**⑦ 面板材质与对比度**
搜索面板的正文（上下文、页码、结果计数）是次要灰度，最初用 `.regularMaterial` 浮在浅色纸面上时几乎看不清。改为 `.thickMaterial` 并把次要文字从 `.secondary` 提到 `.primary.opacity(0.5~0.72)`，浅纸/暗纸两种纸面都保持对比度。

### 4.4 兼容性

- **数据**：无 schema 变更、无迁移、无新增持久化字段；搜索索引只在内存，退出即释放。
- **书库/EPUB**：只读章节文件，不改 EPUB 源文件、不改书库目录结构。
- **既有功能**：书签/目录/标注跳转走同一条 `navigateTo`，新增参数默认 nil，行为不变；落页清高亮只在有高亮时是有效操作。
- **磁盘分页缓存**：搜索不读也不写 `PaginationCache`，不会影响既有缓存键与体积。

### 4.5 验证结果

**全局类型检查（PROMPT.md 配方）**：135 个 Swift 文件，**0 error**，**17 条 warning**，与基线逐条一致（无新增）。

**harness（`record-evidence/p01/HarnessMain.swift`，`simctl spawn` 在 iPad mini A17 Pro / iOS 26.5 运行）**：3 个阶段、**90 条断言全部 PASS**，输出见 `harness-output.txt`。

| 阶段 | 覆盖 |
|------|------|
| `text`（29 条） | 折叠（中文标点/空白/大小写）、跨标点命中、原文区间覆盖标点、`C++`/`#1`/`50%` 保留、纯标点/空白/空串、超长截断、emoji 前后偏移、重叠匹配、上下文高亮与省略号、页号二分边界 |
| `doc`（44 条） | 真排版下 6 个块的偏移逐块对齐正文、列表项跳过项目符号、4 处"关键词"命中的偏移/页号与 `ChapterLayout` 完全一致、上下文高亮精确、换字号重排后字符锚点不变而页号必变、特殊关键词无结果、单章上限 |
| `index`（17 条） | 当前章优先命中、后台补齐 3 章、结果按章序、换关键词收敛、作废后文档清空但上下文保留并可重建、换书整体替换且旧书关键词不再命中 |

**模拟器快照（`record-evidence/p01/SnapshotMain.swift`，真实 `ContentsPanelViewModel` + 真实 `ReaderSearchIndexer` + 真实 `ChapterLayout`）**：

| 场景 | 结果 | 证据 |
|------|------|------|
| 搜索 "brown"（600pt 面板） | 8 条结果，章节/页码/上下文/命中黄底齐全；底部"找到 8 处"+ 上一处/下一处完整 | `panel-results.png` |
| 同结果（370pt 窄版式，模拟 iPhone sheet） | 输入行、结果行、底部操作条均不裁切 | `panel-results-narrow.png` |
| 无结果（"zzzz"） | 空态文案完整，不显示底部条 | `panel-no-results.png` |
| 初始态（空关键词） | 图标 + 标题 + 说明完整 | `panel-idle.png` |
| 命中临时高亮 | 黄底精确套住 "brown"，与字形对齐、无偏移 | `highlight-on-page.png` |

> 快照做法：把 `SnapshotMain.swift` + 全部源码（排除 `MiniReadApp.swift`）编译成 App 可执行文件，替换模拟器 `Mini Read.app` 的二进制并 ad-hoc 签名；用 `SIMCTL_CHILD_P01_*` 环境变量选择场景。测试后已装回**正常 App 二进制**（含本次改动）并删除测试书。

### 4.6 遇到的问题及解决方案

| 问题 | 解决 |
|------|------|
| `#1`、`50%` 搜不到：`#`/`%` 在 Unicode 里是 Po，被"丢标点"规则误伤 | ASCII 白名单 + 全角折半角（4.3-②） |
| `aa` 在 `aaa` 里只命中 1 处 | 查找游标按 1 个字符前进，而不是按词长 |
| `AttributedString` 不能用 `String.Index` 区间赋值 | `Range(nsRange, in: attributedString)` 换算 |
| 把索引构建写成 `nonisolated` 静态函数，引入 3 条 Swift 6 并发警告（`ChapterRender.outcome`/`textStorage`/`characterOffset`） | 沿用工程既有的「主线程方法内 `DispatchQueue.global` + 完成回调」形态；去掉显式 `@MainActor`，让闭包随工程默认隔离推断，警告回到 17 条基线 |
| `deinit` 里调 `searchIndexer.cancelScan()` 报"主线程方法在非隔离上下文" | 后台任务弱持有索引器：阅读器释放后，扫完当前章即自行退出；`deinit` 不再跨隔离调用 |
| 快照 harness 用 `bookExtrSubdir` 拼章节路径，索引 0 章 | 章节相对路径的基准是 `resourceBaseURL`（OPF 所在目录），与阅读器 `epubBaseURL` 一致 |
| `simctl install` 换掉数据容器，原测试书丢失 | 现场生成最小 EPUB（container.xml / OPF / nav / 2 章）复现验证；容器里的测试书已清理 |
| 面板浮在浅色纸面上时次要文字对比度不足 | `.thickMaterial` + 次要文字改用 `primary` 透明度分级（4.3-⑦） |

### 4.7 遗留事项与下一步

1. **下一步（按 PROMPT.md 顺序）：P0-2 正文 VoiceOver 与 Dynamic Type**。搜索结果的 `characterOffset` 可直接用于 P0-2 的"重排后保留位置"。
2. **搜索索引性能**：每次关键词变化都会对已索引章节的块文本重新折叠一遍。60 万字书约几十毫秒（有 220ms 防抖），但连续输入长词仍可感知。P2-1 可考虑按章缓存折叠文本或做前缀增量；本次不做，避免过早引入第二份内存常驻数据。
3. **命中上限口径**：单章 40、全书 400。超过 400 时底部显示"已显示前 400 处"；单章截断没有单独提示（高频字如"的"）。若产品需要"共 N 处"的精确值，需要索引记命中总数。
4. **页码是章内口径**（"第 N 页"）。阅读器的整书页码设置（`ReaderChrome`）不影响搜索结果；若要统一，需要把章页码折算成整书页码，依赖全书页数索引完成。
5. **未验证（如实列出）**：
   - 真机 VoiceOver 朗读搜索面板与结果（只做了 label/hint 代码级配置与截图）；
   - UI 自动化点击流（本机无 idb/maestro，且 AppleScript 无辅助功能权限），"点击结果 → 落页 → 高亮"由「真实跳转链路代码 + 高亮绘制截图 + harness 偏移/页号断言」三部分间接覆盖；
   - 模拟器的 App 数据容器处于 P0-3 记录的 `134504` 污染态（版本元数据 1.0.0 + 新形状哈希），真实 App 只能停在书库错误页，无法在 App 内走完整搜索交互；快照用独立 harness 绕开了这一点。
6. **搜索面板与目录面板互斥**：iPhone 上两者都是 sheet，切换时留 320ms 转场窗（`presentSearchPanel` / `presentContentPanel`）。若系统转场更长，可能出现"点了要再点一次"——需要在 P1 真机回归时留意。
7. **搜索结果不随阅读位置滚动**：列表始终从第一条开始，上一处/下一处才带动选中。长列表下连续跳转时，选中的那一条可能不在可视区；后续可加 `ScrollViewReader` 跟随。

### 4.8 剩余风险

- **索引与正文漂移**：索引来自读者当前排版配置的同一条渲染入口，正常情况下字符偏移完全一致；若某章磁盘缓存来自更早的内容模型（v4 之前），阅读器会用缓存正文而索引用新排版，命中偏移可能差几个字符。`applySearchHighlight` 会按本章文本长度裁剪，越界时静默不画；跳页仍按偏移反解，最坏落在邻近页。
- **一次性索引全书的 CPU/内存**：大书首次搜索会在后台逐章排版，进度以"已索引章数"呈现；读者在此期间看到的结果是部分的（面板有提示）。扫描可被关闭面板/换书取消，但单章排版本身不可中断（一章通常 < 1s）。
- **`SearchText` 的语言假设**：折叠按 Unicode 标点类别处理，未做词干/变音符号归一（如 `café` vs `cafe`）。中文场景够用，欧洲语言可能搜不到带变音符号的写法。

---

## P0-3 · PageProgress 增加 characterOffset 与旧数据迁移（第二阶段）

- **日期**：2026-11-29
- **范围**：仅 P0-3（阅读位置锚点 + 旧库迁移），未开展 P0-1/P0-2 及后续阶段。
- **状态**：功能开发 + 类型检查 + harness + 模拟器端到端全部完成；遗留事项见 3.9。
- **编号说明**：本节的小节编号 `3.x` 专指 P0-3；下面 P0-4 正文里的 `3.x` 属于它自己的第 3 节，两者无关。

### 3.1 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | `PageProgress` 新增 `characterOffset: Int?`（Optional，旧记录迁移后保持 nil） | 加持久化字段、旧数据轻量迁移 | ✅ |
| 2 | 写侧：`savePageProgress` 与页号同一次落盘写入该页首字符偏移 | 「上报进度时同步记录偏移」 | ✅ |
| 3 | 读侧：`showPages` / `spineLocationFor` 用偏移在当前排版上反解页下标 | 「冷启动按锚点恢复」 | ✅ |
| 4 | 回退：偏移为 nil / 反解失败时退回 `pageIndex` | 旧库无锚点仍能恢复 | ✅ |
| 5 | 双页口径：进度仍以 spread 左页为准，偏移取左页首字符 | 与既有 pageIndex 口径一致 | ✅ |
| 6 | 同键重复记录收敛：读写都只认 `updatedAt` 最新的一条 | 「重复记录不产生歧义」 | ✅ |
| 7 | 版本表重构：V1 冻结历史 `PageProgress` 形状、V2 承载新字段、单条 lightweight stage | 旧库升级、留出可演进结构 | ✅ |
| 8 | `StoreSchemaGuard` 新增「相邻版本形状必须不同」守卫 | 防再次踩 Duplicate checksums | ✅ |
| 9 | `openReadOnly()` 改为当前版本（原因见 3.5） | 只读兜底不崩 | ✅（有取舍） |

### 3.2 改动文件清单

| 文件 | 说明 |
|------|------|
| `Mini Read/Views/BookContentUI/UIkit Composer/PVC/PageProgressModel.swift` | `PageProgress` 增加 `characterOffset: Int?`；新增 `PageProgressSnapshot`（读取快照）与 `PageProgress.newest(_:)`（重复记录收敛规则）；注释写明「不做一次性回填」的理由 |
| `Mini Read/Models/StoreSchema.swift` | 新增 `LegacyStoreModels.PageProgress`（**冻结**的历史形状）；V1 改引用它、V2 引用当前 `PageProgress`；删除「形状相同的空版本」；`StoreSchemaGuard` 增加形状指纹比对 |
| `Mini Read/App/StoreBootstrap.swift` | `openReadOnly()` 改为当前版本 + `allowsSave:false`，注释记录实测到的 fatal cast 崩溃与取舍 |
| `Mini Read/Views/BookContentUI/UIkit Composer/PVC/MainViewController.swift` | `savePageProgress` 写偏移；`loadPageProgress` 返回 `PageProgressSnapshot?` 并按最新一条取；新增 `pageStartCharacterOffset` / `arrayIndex(forCharacterOffset:in:)` / `resumeArrayIndex(from:in:)`；`showPages` 与 `spineLocationFor` 接入「偏移优先、页号兜底」 |
| `Mini Read/Views/BookContentUI/UIkit Composer/UITextVC/TextVC.swift` | 新增 `pageStartCharacterOffset`（与书签锚点同坐标，不取预览文字） |
| `record-evidence/p03/HarnessMain.swift` | 新增。8 个阶段的验证 harness（见 3.7） |
| `record-evidence/p03/e2e-*.png` | 端到端截图：字号 18 / 字号 28 / 无锚点回退 |
| `record.md` | 本文件 |

### 3.3 关键实现说明（设计决策）

**① 偏移从哪来、写到哪去**
- 来源是 `ChapterLayout.characterOffset(forPage:)`——书签锚点用的同一套坐标，没有另算一套。
- 写入点仍是原来的 `savePageProgress`：页号与偏移在同一次写入里更新，因此不存在「页号是新的、锚点是旧的」这种半更新状态。解不出偏移（扉页 / 空白页 / 页面已不在缓存）就写 nil，恢复侧退回页号——宁可退回旧口径，也不拿旧锚点去指新页。
- 双页模式保存的仍是 `displayProgressIndex`（spread 左页），偏移取左页首字符，与既有 pageIndex 口径一致。

**② 恢复为什么能「回到原句」**
- `ChapterLayout.pageIndex(forCharacterOffset:)` 在当前分页结果上反解，越界会夹到末页（不会跳错章）。
- 前置页章节还要把 layout 页下标换算成数组下标（`ChapterPageSequence.arrayIndex`），与书签跳转同一套换算。
- 恢复优先级：`explicitArrayIndex`（书签）> `resumeCharacterOffset`（重排锚点）> **PageProgress 偏移** > `pageIndex` > 章首。原有的两条高优先级路径语义不变。

**③ 旧记录不做一次性回填**
回填需要逐章排版（一本书几十上百章），冷启动会卡；而读者下一次落页就会写入真实偏移。因此迁移只加列、旧记录保持 nil，由阅读过程自然补齐（实测：回退启动一次后 `pageIndex=20 / characterOffset=2975`）。

**④ 重复记录**
历史实现用 `fetch(...).first` 读写，而 SwiftData 不保证 `.first` 顺序；同键多条时恢复位置会在两条之间随机跳。现在读写都 `sortBy: updatedAt desc` + `PageProgress.newest`，只认最新一条。**读路径不删记录**（只读会话里写库会失败并留下上下文脏状态），清理交给删书路径按 bookKey 整批删除。

### 3.4 版本表重构（P0-4 埋的雷）

P0-4 把 V2 定义成「与 V1 形状相同的空版本戳」，当时只有一条 stage，能跑通。但 Core Data 的 staged migration 用**模型校验和**定位 stage：

```
NSInvalidArgumentException: Duplicate version checksums across stages detected.
```

这是 ObjC 异常，`do/catch` 接不住，进程直接 abort。实测（iOS 26.5 模拟器 + macOS 26.7 两份独立探针一致）：只要 V1 与 V2 形状相同且计划里存在**第二条** stage，打开旧 store 必崩。也就是说，按 P0-4 的原计划「加 V3」的那一天，所有老用户的旧库都会打不开。

修正：
- 不保留形状相同的版本。版本号只出现在形状真正不同的地方。
- V1 引用 `LegacyStoreModels.PageProgress`（无 `characterOffset` 的冻结副本），V2 引用当前 `PageProgress`；`2.0.0` 直接定义为「带锚点的形状」。
- P0-4 期间打过 2.0.0 戳的 store 形状与 V1 相同、校验和也相同，打开时会被识别成 V1 并正常迁移——harness `stamped2` 专门验证了这条路径。
- `StoreSchemaGuard` 增加形状指纹（实体名 + 属性名集合）比对，再有人复制一份空版本戳会在启动时就点名。

### 3.5 只读兜底为什么回退到「只用当前版本」

P0-3 的冻结类型让 V1 与当前 `PageProgress` 成了两个不同的 Swift 类（实体名同为 `PageProgress`）。用 V1 打开容器后，App 只要 fetch `PageProgress`：

```
Fatal error: Failed to cast model PageProgress ... to PageProgress
```

——`fatalError`，接不住。**容器用哪一版模型打开，App 就只能用那一版的类型取数据**，所以只读兜底必须与业务代码用同一套类型。

代价（如实记录）：形状比当前版本旧的 store 无法只读打开（Core Data 会尝试就地迁移，只读库上必然失败，失败后还会走「恢复」路径留下半可用容器）。因此 `openReadOnly()` 只试当前版本一次，打不开就退回错误页，错误页文案已改成「可能已损坏，或来自只读模式下无法迁移的旧版本」。**这是相对 P0-4 的一处能力回退**，详见 3.10 第 1 条。

### 3.6 兼容性

- **旧库升级**：V1（1.0.0 形状）→ 单条 lightweight stage → V2（2.0.0）。全程不删行、不改字段语义；书、书签、标注、进度、设置全保留，`characterOffset` 为 NULL。
- **P0-4 旧戳库**：2.0.0 但形状是旧的 store → 校验和命中 V1 → 正常迁移（实测）。
- **旧设置 / 旧书**：设置字段未增删；书库目录结构未动。
- **降级回退（实测，结论不乐观）**：把 11/23 的旧构建装回同一份 V2 store，App **能正常打开**（可选新列被忽略）；但旧构建没有版本化 schema，打开时会把 store 元数据改写成 `NSStoreModelVersionIdentifiers = ["1.0.0"]` + 新形状的模型哈希。之后再装回新构建，会报 CoreData 134504 `Cannot use staged migration with an unknown model version.` ——版本标识说 1.0.0，哈希却是带 `characterOffset` 的形状，迁移计划匹配不到任何 stage。**降级是一次性的断路**，旧构建本身没有版本信息，新代码无法补救。
- **下一次改 schema**：按 `StoreSchema.swift` 文件头流程；注意「任何模型加/改字段都要为旧版本冻结副本」这条。

### 3.7 验证结果

**全局类型检查（PROMPT.md 配方）**：131 个 Swift 文件，**0 error**，**17 条 warning**，与基线（131 文件 / 17 条）逐文件一致，无新增。

**harness（`record-evidence/p03/HarnessMain.swift`，装入 iPad mini A17 Pro / iOS 26.5 模拟器进程运行）**：8 个阶段，`guard`/`migrate`/`stamped2`/`anchor`/`dedupe`/`readonly`/`readonly2` 在最终代码上全部 PASS；`realstore` 首轮 PASS、复跑时因副本已被旧构建污染而失败（见 3.6 降级回退）。完整输出见 `record-evidence/p03/harness-output.txt`。

| 阶段 | 断言 |
|------|------|
| `guard` | 版本表自检通过；版本 1.0.0 → 2.0.0；V1 的 `PageProgress` 4 字段 / V2 5 字段（含 characterOffset） |
| `migrate` | V1 旧库 → 当前打开成功；书/书签/标注/设置齐全；旧进度 pageIndex=3 保留、锚点为 nil；写入 4321 后重开仍在 |
| `stamped2` | P0-4 的 2.0.0 旧形状 store 被识别为 V1 并迁移成功 |
| `anchor` | 同一正文 wide 25 页 / narrow 48 页；页首偏移严格递增；双向反解都落在包含该字符的页；负偏移→首页、超大偏移→末页、末字符→末页 |
| `dedupe` | 同键 2 条记录中选中 updatedAt 最新的一条（pageIndex=9 / offset=900） |
| `readonly` | 旧形状 store 只读打开被**明确拒绝**（进程存活）；失败尝试零写入（体积与 mtime 均未变）；随后正常路径仍能迁移打开 |
| `readonly2` | 当前形状 store 只读打开成功、进度与锚点可读、零写入（139264 bytes 未变） |
| `realstore` | 模拟器里那份真实旧库副本（书 1 / 进度 6）迁移成功，6 条旧进度锚点全为 nil，且可写回（首次运行；该副本后来被旧构建污染，见 3.10 与 `harness-output.txt` 末尾说明） |

**模拟器端到端（手工编译 App 二进制替换 bundle 后运行）**：

| 场景 | 结果 | 证据 |
|------|------|------|
| 真实旧库冷启动 | 首页正常渲染（书目 / 集合），无错误页 | `e2e-home-after-migration.png` |
| 页号 0 + 锚点 9696 冷启动 | 直接落到 **37/76** 双页正文（段145–148 / 段149–152）——若按页号会停在首页 | `e2e-reader-font18.png` |
| 把字号从 18 改成 28 后冷启动 | 落到 **63/132**，仍显示 段143–147（同一句附近）；若按页号 36 会跳到约段85 | `e2e-reader-font28.png` |
| 落页写回 | 启动后库里变成 `pageIndex=36 / characterOffset=9369`（= 该页首字符），证明写侧生效 | sqlite 查询（见下方说明） |
| 无锚点旧记录（pageIndex=20、offset NULL） | 落到 **21/132**（页号回退），并被补写成 `pageIndex=20 / characterOffset=2975` | `e2e-reader-pageindex-fallback.png` |

> 端到端做法：`swiftc -emit-executable` 手工编译 App（含 SPM 目标的 `.o`），替换 `Mini Read.app` 内二进制、ad-hoc 签名后 `simctl install/launch`；会话键通过启动参数（NSArgumentDomain）注入。测试后已把原始 App 包与测试数据恢复。

### 3.8 遇到的问题及解决方案

| 问题 | 解决 |
|------|------|
| 给版本表加第二条 stage 时 `Duplicate version checksums across stages detected` 直接 abort（macOS / iOS 两份探针复现） | 重构版本表：V1 冻结历史类型、删除形状相同的空版本、2.0.0 承载新形状；守卫增加形状指纹比对 |
| 只读兜底用 V1 打开后 fetch `PageProgress` → `Failed to cast model ... to PageProgress` | 只读改用当前版本；旧形状 store 明确拒绝（3.5） |
| 用新版本打开只读旧库时 Core Data 走「恢复」路径，容器建成但 fetch 崩 | 同上，只读不再尝试任何迁移 |
| 冻结类型会不会改变实体名（导致旧库"未知实体"）| 探针打印 `Schema(versionedSchema:).entities.name`，嵌套类型仍是 `PageProgress`；harness 各阶段实测通过 |
| harness `guard let x = ..., x > 0 else { 用到 x }` 编译失败 | 绑定与判断拆成两行 |
| `xcodebuild` 仍因 SwiftPM 沙箱不可用 | 沿用 PROMPT 的 swiftc 配方；另外用 `swiftc -emit-executable` 手工产物做 UI 端到端（见 3.7） |
| `defaults write` 写容器内 plist 被 cfprefsd 缓存覆盖 | 改用启动参数 `-MiniRead.activeReaderBookKey <path>` 注入 NSArgumentDomain |

### 3.9 遗留事项与下一步计划

1. **下一步（按 PROMPT.md 顺序）：P0-1 章节内搜索 → 全书索引**。可直接复用本次的 `chapterOffset` 锚点做搜索结果跳转（原计划里「按 blockOffset 跳转、后续升级」现在可以一步到位用字符偏移）。
2. **P0-2（VoiceOver / Dynamic Type）** 的重排恢复可以完全复用 `resumeArrayIndex` 与 `repaginationAnchor`，不需要新的坐标体系。
3. **只读兜底的能力回退**（3.5）：若产品要求「旧形状 store 也能只读浏览」，可行方案是「把 store 复制到临时目录、在副本上迁移后再只读打开」——需要在 P0-5/P1 阶段评估磁盘占用与副本清理。
4. **`V1` 目前只冻结了 `PageProgress`**。其它 7 个模型仍直接引用顶层类型：将来任何一个加/改字段，都必须同样为旧版本冻结副本，否则 V1 形状漂移、旧库匹配不上任何 stage。建议 P1-1（设置字段治理）动 `AppSettings` 前先补这一步。
5. **旋转场景未在真机单独验证**：它与改字号走同一条 `invalidatePagination → repaginationAnchor → showPages(resumeCharacterOffset)` 链路，harness 已覆盖两种版心往返；真机旋转仍建议在 P1-3 真机回归时一并确认。
6. **不做一次性回填**：旧记录要等读者下一次落页才写入锚点。若产品要求「升级后立刻精确恢复」，需要在阅读器首帧之后后台补算一次（有成本，暂不做）。

### 3.10 剩余风险

- **只读兜底只在当前形状上可用**（3.5）：旧形状 store 在错误页点「以只读模式打开」会失败，读者只能重试或导出日志。数据安全，但少了一条自救路径。
- **版本号 2.0.0 被复用**：P0-4 期间打过 2.0.0 戳的 store 与当前 2.0.0 形状不同。已实测其可正常迁移（`stamped2`）；但反向——用 P0-4 / 更早的构建去打开 P0-3 写出的 store——会把元数据改写成"1.0.0 + 新形状哈希"，之后新构建无法再打开（134504）。**发布前必须确认没有旧构建在用户设备上来回切换**；已发布过带版本化 schema 的构建后，这条风险才真正可控。
- **锚点粒度是「页首字符」**：若读者停在跨页段落中间，恢复后页面从该页首字符开始，可能比原来多显示半段前文。这是与书签一致的既有语义，不是新引入的偏差。
- **手工编译的 App 二进制**只用于验证，不代表 Xcode 产物；`PrivacyInfo.xcprivacy` 等资源仍来自旧 bundle。

---

## P0-4 · SwiftData 显式迁移 / 容器失败降级 / 隐私清单（第一阶段）

- **日期**：2026-11-29
- **范围**：仅 P0-4（迁移与隐私清单），未开展 P0-3 及后续阶段。
- **状态**：功能开发 + 验证全部完成；遗留事项见文末。

---

## 1. 已完成的功能点

| # | 功能点 | 验收对应 | 状态 |
|---|--------|----------|------|
| 1 | 显式 `SchemaVersion`（V1/V2）+ `StoreMigrationPlan`（V1→V2 轻量迁移） | 旧库可升级、留出可演进结构 | ✅ |
| 2 | 容器创建改走迁移计划（`StoreBootstrap.open()`，不再手写 `Schema([...])`） | TheNewVelliumApp 容器创建改造 | ✅ |
| 3 | 容器打开失败降级：三态 `StoreOpenOutcome`，错误页替代 `fatalError` | 人为制造失败进错误页、不崩溃 | ✅ |
| 4 | 错误页三动作：重试 / 以只读模式打开 / 导出错误日志，全部带 `accessibilityLabel` + `accessibilityHint` | 错误页可操作、可访问 | ✅ |
| 5 | 只读兜底：V1 形状 + `allowsSave == false` 打开，store 零写入 | 「保留数据并进入只读书库」 | ✅ |
| 6 | 诊断报告（`StoreBootstrap.diagnosticReport()` / `writeDiagnosticReport()`）：错误链 + store 文件清单，不含书籍内容 | 记录可诊断信息 | ✅ |
| 7 | `PrivacyInfo.xcprivacy`：按实际调用点声明 Required Reason API（UserDefaults / DiskSpace） | 隐私清单补齐 | ✅ |
| 8 | DEBUG 人为失败开关（`MINIREAD_STORE_OPEN`）与 `StoreSchemaGuard` 自检 | 验收可复现 | ✅ |

---

## 2. 改动文件清单

| 文件 | 说明 |
|------|------|
| `Mini Read/Models/StoreSchema.swift` | 新增。`StoreSchemaV1`（历史形状 1.0.0）/ `StoreSchemaV2`（当前 2.0.0）/ `StoreMigrationPlan` / `CurrentStoreSchema` / DEBUG `StoreSchemaGuard`，文件头含「下一次改 schema 怎么加版本」流程注释 |
| `Mini Read/App/StoreBootstrap.swift` | 新增。打开持久化容器唯一入口：`open()`（当前版本+迁移计划）/ `openReadOnly()`（V1、不迁移、不允许保存）/ 失败快照与诊断报告；DEBUG 模拟失败 |
| `Mini Read/App/StoreFailureView.swift` | 新增。书库打不开时的根视图：人话说明 + 重试 / 只读 / 导出日志 + 折叠技术详情；所有控件带无障碍标签 |
| `Mini Read/App/MiniReadApp.swift` | 修改（原 `TheNewVelliumApp.swift`，随重命名落地为 `MiniReadApp.swift`）。容器创建改走 `StoreBootstrap`，删除 `fatalError`；根视图按 `StoreOpenOutcome` 三分支（ready / readOnly / failed）；只读分支注入 `isReadOnlyStore` 环境值 |
| `Mini Read/PrivacyInfo.xcprivacy` | 新增。隐私清单（跟踪：无；收集数据：无；Required Reason API：UserDefaults CA92.1、DiskSpace 85F4.1+E174.1） |
| `record.md` | 本文件 |
| `record-evidence/p04/` | 验证证据：2 张错误页截图、1 张正常启动截图、迁移验证 harness 源码 |

---

## 3. 关键实现说明（设计决策）

### 3.1 显式版本与迁移计划

- **V1 = 历史形状快照**（所有已发布版本写出的 store，8 个模型，SwiftData 默认 1.0.0）；**V2 = 本版本版本戳**，内容与 V1 相同，V1→V2 是一条**空的轻量迁移**——只为把结构立起来：下一次真正改 schema（如 `PageProgress.characterOffset`）只需新增 V3 + 一条 stage。
- **模型类型不嵌进版本枚举**：Apple 样例把模型嵌在各 VersionedSchema 里（每版本一套类型），但本工程模型被上百文件直接引用且 V1/V2 形状相同，复制类型等于重建 61 个设置字段加全部引用点。`VersionedSchema` 只要求 `models` 与 `versionIdentifier`，这里直接引用顶层模型类型；将来某版本真改了形状，再为那个版本引入差异类型。
- **DEBUG 守卫** `StoreSchemaGuard.issues()`：版本号严格递增、相邻版本都有 stage、`CurrentStoreSchema` 指向计划内最新、每版本实体化数量与 `models` 一致。改 schema 最容易犯的两类错（忘了挪 `CurrentStoreSchema`、漏 stage）启动即点名。

### 3.2 容器失败降级（为什么不再 fatalError）

- 打不开的原因相当一部分是临时的（备份恢复写目录中、磁盘满、系统升级后权限修复），重启就好；以前这些全变闪退，读者不知原因、无自救手段，开发者也拿不到诊断。
- `StoreOpenOutcome` 三态：`.ready`（当前版本+迁移计划）/ `.readOnly`（V1 形状、不迁移、`allowsSave=false`）/ `.failed`（错误页）。
- **只读兜底为什么用 V1 而不是当前版本**：V1 是所有已发布 store 的形状，对现有 store **不需要迁移**，打开过程不写任何字节——这正是「保留数据」的含义；用当前版本打开会触发迁移写入，与刚失败的路径是同一件事。局限（代码内已留注释）：store 若已比 V1 新（V3 落地后），要改成「从新到旧逐版本试」。
  > P0-3 修正：该假设在"模型类型按版本分化"之后不成立——只读容器必须用业务代码那套类型，否则 fetch 会 fatal。现已改为只用当前版本，见文首 3.5。
- 错误页**刻意不提供「重置书库」**：最慌的时刻不做不可逆决定；真要清库由开发者看日志后知情指导。
- 诊断报告只有版本号 / 文件大小 / 错误链，**不含书籍内容**，也**不读磁盘剩余空间**（那属于 Required Reason API，其规则禁止随报告离开设备）。

### 3.3 隐私清单

见第 4 节「隐私清单审计」——清单本身每一条都注明了审计依据，本节不重复。

---

## 4. 隐私清单审计

> 本节是 `PrivacyInfo.xcprivacy` 注释中引用的「审计依据与逐条调用点」。

### 4.1 声明的 API 与逐条调用点

**NSPrivacyAccessedAPICategoryUserDefaults（CA92.1：访问 app 自身容器内偏好）**

| 调用点 | 键 | 用途 |
|--------|----|------|
| `Models/SettingsModels/AvatarImageStore.swift:36,39,75,82` | `hasCustomAvatar` | 头像有无标记 |
| `Models/UserDataModel/ReaderSession.swift:44,49,58,71` | `MiniRead.activeReaderBookKey` | 阅读会话标记 |
| `Models/SettingsModels/PageTurnStyle.swift:121` | 翻页样式迁移标记 | 一次性迁移 |
| `Services/StorageAnalyzer.swift:203,207` | `bgImageHistory` / `hasCustomAvatar` | 存储统计展示 |
| `Views/Settings/设置分项/6 System/个性化.swift:29,87,103` | `bgImageHistory` / `bgImageCacheLimit`（@AppStorage） | 背景图历史、缓存上限 |

全部是只有本 App 可读写的键，无 App Group / 扩展 / App Clip → CA92.1。

**NSPrivacyAccessedAPICategoryDiskSpace（85F4.1 + E174.1）**

| 调用点 | API | 用途 |
|--------|-----|------|
| `Services/StorageAnalyzer.swift:272-278` | `volumeTotalCapacityKey` + `volumeAvailableCapacityForImportantUsageKey` | `deviceCapacity()` |

- **85F4.1**（把容量展示给用户）：`StorageAnalyzer.swift:219` 把 `deviceCapacity()` 汇入存储报告，存储管理页展示。
- **E174.1**（写给用户看的磁盘空间不足提示/自动清理）：`设置分项/2 Library/存储管理.swift:394-399` `autoCleanIfNeeded`——可用空间低于 1 GB 时自动清理分页缓存并把结果写给用户。信息不离开设备。

### 4.2 未使用的 API（grep 全量审计确认 0 调用，不声明）

- **文件时间戳**（`stat`/`lstat`/`fstat`/`fstatat`/`getattrlist`/`NSFileCreationDate`/`NSURLCreationDateKey`/`contentModificationDate` 等）：App 代码 0 调用。
- **系统启动时间**（`systemUptime` / `sysctl(KERN_BOOTTIME)`）：0 调用；正文动画用的 `CACurrentMediaTime` 不在 Apple 清单内。
- **活跃键盘**（`UITextInputMode.activeInputModes`）：0 调用。

### 4.3 第三方依赖（以官方自带清单为准，不在 App 清单重复声明）

| 依赖 | 自带 PrivacyInfo.xcprivacy | 内容 |
|------|---------------------------|------|
| ZipArchive（SSZipArchive） | 有（`SSZipArchive/Supporting Files/PrivacyInfo.xcprivacy`） | 文件时间戳 0A2A.1（解压时读文件日期） |
| Kanna | 有（`Sources/Kanna/PrivacyInfo.xcprivacy`） | 空 API 列表 |
| SWXMLHash | 无 | 不触碰 Required Reason API，无需清单 |

### 4.4 其他

- `NSPrivacyTracking = false`，无跟踪域名；`NSPrivacyCollectedDataTypes` 为空——书籍、笔记、统计全部留在本机；唯一网络请求（GitHubAboutService）只带静态 User-Agent，不上传用户数据。
- 文件时间戳 API 之上的文件大小读取（`fileSizeKey`，如 `StoreBootstrap.storeFiles`）不属于任何 Required Reason 类别，无需声明。

---

## 5. 兼容性

- **旧库升级**：旧 store（1.0.0）→ 命中 V1 → 跑 V1→V2 空轻量迁移 → 打上 2.0.0 版本戳。全程不删行、不改字段语义；书、书签、标注、进度、设置值全保留（harness 实测，见 6.2）。
- **旧设置 / 旧书**：模型形状未动，设置字段未增删；书库目录结构未动。
- **回退旧构建**：V1/V2 实体哈希一致，理论上旧代码（无版本化 `Schema([...])`）可直接打开 2.0.0 戳的 store；**未实测降级回退**（见剩余风险）。
  > P0-3 已实测：能打开，但旧构建会把元数据改写成"1.0.0 + 新形状哈希"，新构建之后打不开（134504）。降级不可逆。
- **下一次改 schema**：按 `StoreSchema.swift` 文件头的四步流程（加 V3 → 补 stage → 挪 `CurrentStoreSchema` → 不改 V1/V2 形状），DEBUG 守卫会拦截漏项。

---

## 6. 验证结果

### 6.1 全局类型检查（PROMPT.md 配方）

- **131 个 Swift 文件，0 error**；**17 条 warning，与基线（128 文件时 17 条）完全一致**——P0-4 新增/修改文件零新增 warning。
- 逐条 warning 清单与基线同源（ReadingBackground / GitHubAboutService / ImportedFontStore / AboutViewModel / PaginationCache / 存储管理 / ExperimentalFeatures / ReadingStats），均非本阶段引入。

### 6.2 迁移与降级 harness（`record-evidence/p04/HarnessMain.swift`）

编译配方：全部源码排除 `MiniReadApp.swift` + harness 主入口，`-D DEBUG -default-isolation MainActor`，装入模拟器进程运行（与 App 同一 target 环境）。**三个阶段全部 PASS**：

**Phase「migrate」（旧库升级实测）**：
1. `StoreSchemaGuard` 自检通过（版本递增 / stage 齐全 / CurrentStoreSchema 指向最新）；
2. 直接以 V1 形状播种 store：1 书 + 1 书签（characterOffset=123）+ 1 标注（quote/note）+ 1 进度（pageIndex=3）+ 设置 fontSize=22；
3. `StoreBootstrap.openCurrent(at:)` 打开 → V1→V2 迁移完成、进程未崩溃；
4. 数据齐全：书目 / 书签 / 标注 / 进度 / 设置值逐项比对通过；
5. 迁移后 store 可继续写入（新增书签）；
6. 重新打开：2 条书签齐全（新旧数据都保留）。

**Phase「readonly」（只读兜底，`MINIREAD_STORE_OPEN=1`）**：
1. 正常路径按预期失败（模拟）；
2. `openReadOnly()` 兜底成功（V1 形状、不迁移、`allowsSave=false`）；
3. 只读模式下书目可读；
4. 只读模式写入被系统拒绝（`NSCocoaErrorDomain 513`，store options 含 `NSReadOnlyPersistentStoreOption=1`）——零写入语义有系统级证据。

**Phase「terminal」（终态，`MINIREAD_STORE_OPEN=2`）**：
1. `openCurrent` 与 `openReadOnly` 都失败（终态消息「连只读方式也无法打开书库…」正确）；
2. `diagnosticReport()` 可生成（818 字符），进程不崩溃。

### 6.3 UI 端到端（iPad mini A17 Pro 模拟器，iOS 26.5）

| 场景 | 结果 | 证据 |
|------|------|------|
| 正常启动（无人为失败） | 首页正常渲染（统计卡 / Recent / Collections），无崩溃 | `record-evidence/p04/normal-launch.png` |
| `MINIREAD_STORE_OPEN=2` 启动 | 进入「书库暂时打不开」错误页，三按钮 + 技术详情完整、无裁切，进程存活 | `record-evidence/p04/fail-page-final.png`、`fail-both-paths.png` |

### 6.4 隐私清单

- `plutil -lint` 通过；手工嵌入 `.app` 根目录后签名装机运行正常（清单格式与落位验证）。
- 工程用 `PBXFileSystemSynchronizedRootGroup`（无 membershipExceptions）：`Mini Read/` 目录内 `.xcprivacy` 由 Xcode 自动处理进 bundle root，无需手动 target membership。

### 6.5 未验证项（如实列出）

1. **一次干净的 xcodebuild 构建产物中 PrivacyInfo.xcprivacy 的最终确认**——本机 `xcodebuild` 因 SwiftPM `sandbox_apply: Operation not permitted` 不可用（PROMPT.md 已知限制），DerivedData 里的 .app 停在 11/23（早于清单创建）。当前以「同步组结构推定 + 手工嵌入验证落位」双重佐证，xcodebuild 恢复后应补一次真构建确认。
2. **VoiceOver 运行时朗读**——错误页全部控件的 `accessibilityLabel`/`Hint` 已在代码中逐一配置（见源码），但未开 VoiceOver 实测朗读。
3. **真机旧库升级**——迁移语义已由 harness 覆盖；带真实旧库的真机升级未做。
4. **错误页按钮的 UI 自动化点击流**——只读/终态逻辑经 harness 进程内验证，UI 布局经截图验证；未做 UI 自动化点击「重试/只读/导出」三按钮。

---

## 7. 遇到的问题及解决方案

| 问题 | 解决 |
|------|------|
| harness 首编译报 `mainContext 无法从 nonisolated 上下文引用` | 编译命令补 `-default-isolation MainActor`，与 Xcode 工程 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` 对齐 |
| harness `guard`/`do-catch` 控制流报「fall through / 未初始化」 | `fail()` 返回类型改为 `Never`（内部 `exit`），编译器恢复控制流可达性分析 |
| link 阶段 clang 报 `using sysroot for 'MacOSX' but targeting 'iPhone'` | 无害警告（`-sdk` 传的是 iphonesimulator，链接走 swiftc 转发 clang 的提示），产物正常 |
| `simctl launch --console` 验证只读写入时系统打印 `NSCocoaErrorDomain 513` | 这正是期望行为（`allowsSave=false` 拒绝写入），harness 据此判定 PASS |

---

## 8. 遗留事项与下一步计划

> ⚠️ 本节写于 P0-4 完成时，其中第 1、2 条已被 P0-3 的处理方式取代，保留原文以记录当时的判断。

1. ~~**下一步：P0-3**——消费 `StoreSchema.swift` 预留的 V3 流程：新增 `StoreSchemaV3` + 一条 stage。~~
   **实际做法（P0-3）**：不新增 V3。V1/V2 形状相同 + 两条 stage 会触发 Core Data 的 `Duplicate version checksums` 硬崩溃，因此删掉了"空版本戳"，改为 V1 冻结历史 `PageProgress` 形状、2.0.0 直接承载带 `characterOffset` 的形状。详见文首 P0-3 第 3.4 节。
2. ~~**`openReadOnly()` 的 V1 硬编码**：改成「从新到旧逐版本试」。~~
   **实际做法（P0-3）**：改为「只用当前版本」。V1 的冻结类型与当前 `PageProgress` 是两个类，用 V1 打开后 App 一取进度就 `Failed to cast model` fatal。详见 P0-3 第 3.5 节。
3. **xcodebuild 恢复后**：补一次干净构建，确认构建产物含 `PrivacyInfo.xcprivacy`（6.5-1）。
4. **VoiceOver 实测 + 真机旧库升级实测**（6.5-2/3），建议并入 P1-4 测试 target 落地时一并固化成回归用例。
5. **降级回退旧构建**：P0-3 阶段已实测——11/23 的旧二进制能打开迁移后的 V2 store，但会把元数据改写成"1.0.0 + 新形状哈希"，之后新构建再打开会报 134504。降级是单向下坡，详见 P0-3 第 3.6 节。

---

## 9. 剩余风险

- **降级回退**：V1/V2 形状一致故理论兼容，但 SwiftData 对「store 版本戳比代码新」的判定行为未实测；若用户设备上出现 `backwardMigration`，错误页提示已覆盖该含义（`StoreBootstrap.hint`）。
  > P0-3 实测：旧构建能打开 V2 store，但会把元数据改写成 1.0.0 + 新形状哈希，新构建之后报 134504。降级不可逆，详见 3.6。
- **只读兜底的版本假设**：当前只有 V1/V2 且形状相同，`openReadOnly` 用 V1 打开零迁移；一旦 store 可能是更新形状（V3 后），该假设失效，需按 8-2 演进。
  > P0-3 已按 3.5 的结论改为「只用当前版本」：形状更旧的 store 不再支持只读打开。
- **诊断报告导出**依赖系统分享面板（`UIActivityViewController`），iPad 上 popover 锚点行为未专项测试。
- 模拟器测试数据中 `coverImageURLs` 需 `NSSecureUnarchiveFromData` 归档（前次会话已知坑，JSON 数组会抛 `NSInvalidUnarchiveOperationException`），harness 已传空数组规避。
