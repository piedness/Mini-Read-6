# Mini Read 6

一款为 iPad mini 设计的本地 EPUB 电子书阅读器。

> 贡献模型：DeepSeek v4pro / v4.1flash、Claude 3.5 / 5.5、Hy4、MiniMax M4

![Platform](https://img.shields.io/badge/Platform-iOS%2018.6%2B-blue.svg)

![Xcode](https://img.shields.io/badge/Xcode-26%2B-blue.svg)

![License](https://img.shields.io/badge/License-Apache%202.0-green.svg)

![Release](https://img.shields.io/github/v/release/piedness/Mini-Read-6)

## 安装方式

> 系统要求：iOS / iPadOS 18.6 及以上（含 iOS 26；iOS 27 兼容性以各工具官方说明为准）。本项目**未上架 App Store**，Release 只提供未签名的 `Mini-Read.ipa`，需由用户自行签名安装。

### 支持情况总览

| 方式                          | 需要电脑             | 签名 / 有效期                     | 当前状态（2027-01）                   |
| --------------------------- | ---------------- | ---------------------------- | ------------------------------- |
| App Store / TestFlight      | —                | 官方分发                         | 不支持（未上架，无 TestFlight）           |
| Xcode 自己编译                  | 需要 Mac           | 自己的 Apple ID：免费 7 天 / 付费 1 年 | 可用（Xcode 26，macOS 15.6+）        |
| AltStore Classic            | 需要（AltServer 常驻） | 自己的 Apple ID：7 天，自动刷新        | 可用（确认支持到 iOS 26）                |
| SideStore                   | 仅首次安装            | 自己的 Apple ID：7 天，设备上刷新       | 可用（需配对文件 + LocalDevVPN）         |
| Sideloadly                  | 需要（一次性）          | 自己的 Apple ID：7 天 / 付费 1 年    | 可用（官方称支持 iOS 7–27+）             |
| 爱思助手等                       | 需要（电脑）           | 自己的 Apple ID 或证书             | 可用                              |
| Scarlet / ESign 等           | 不需要              | 共享企业证书，随时可能被吊销               | 可用但不稳定、有风险                      |
| TrollStore（巨魔）              | 不需要              | 漏洞永久签名                       | **当前不可用**（仅支持到 iOS 17.0）        |
| LiveContainer               | 取决于宿主            | 复用宿主证书                       | 可用（需先装 AltStore / SideStore 宿主） |
| 越狱商店（Sileo / Zebra / Cydia） | 取决于越狱方式          | —                            | 不适用（iOS 18.6+ 无公开越狱）            |

### （建议方式）TrollStore（巨魔）

- 利用 CoreTrust 漏洞实现永久签名（不过期、无 3 App 限制），但正式支持仅限 **iOS 14.0 beta 2–16.6.1、16.7 RC 与 17.0**；iOS 17.0.1 及以上（含 iOS 18 / 26）没有可用版本。
- 2026-12-30 有联合开发者在 iOS 26 上演示运行巨魔，但尚未发布，也不覆盖 iOS 18.6。**本 App 最低要求 iOS 18.6，因此当前无法用巨魔安装**；若日后发布支持 iOS 26+ 的正式版，可直接把 `Mini-Read.ipa` 导入巨魔安装。

### 选择建议

- 有 Mac、想完全可控：Xcode 自己编译。
- 有电脑、想长期自动续签：AltStore Classic；偶尔安装可用 Sideloadly。
- 不想长期开电脑：SideStore（首次需电脑）或 LiveContainer + SideStore。
- 只装这一个 App：Sideloadly / 爱思助手 + 小号 Apple ID。
- 不建议：第三方共享证书（随时失效）、任何收费「巨魔安装」服务。
- 使用同一 Apple ID 刷新 / 重签不会丢失书库与阅读数据；更换 Apple ID 或卸载 App 会清空数据。

## 项目简介与目标

- **定位**：纯本地、无账号的 EPUB 阅读器，优先为 iPad mini 的单手握持与双页阅读优化，同时适配 iPhone 与 iPad。
- **体验目标**：在翻页手感、中文排版、标注笔记、书库组织与阅读数据上接近 Apple Books，并保持「打开即读、已读章节秒开」的响应速度。
- **设计取向**：
  - 排版与翻页交给 UIKit（TextKit + `UIPageViewController`）承载纸面质感与手势稳定，其余界面用 SwiftUI。
  - 设置、统计、标注各自只有一处真相源（`AppSettings` / `ReadingStatsEngine` / `AnnotationResolver`），视图只取数与渲染。
  - 数据完全留在本机（SwiftData + App 容器），不提供账号与云同步。
- **当前版本**：v1.3.5（2026-12-27）

## 当前开发状态与完成度

核心阅读闭环（导入 → 排版阅读 → 标注笔记 → 统计）已完整，处于 v1.3.x 稳定迭代阶段。

| 模块    | 状态  | 说明                                          |
| ----- | --- | ------------------------------------------- |
| 书库与导入 | 稳定  | 导入加固、去重、元数据、书单、存储管理均已完成                     |
| 阅读与排版 | 稳定  | 分页缓存、翻页、纸面主题、目录、全书搜索、位置恢复已完成                |
| 标注与笔记 | 稳定  | 整句选择、4×5 样式、笔记编辑与分享已完成                      |
| 阅读统计  | 稳定  | v1.3 起收敛为「固定窗口首屏 + 本期详细统计」                  |
| 外观与设置 | 迭代中 | 设置界面 v1.3 已刷新；设置页头像入口暂时隐藏                   |
| 关于与帮助 | 稳定  | v1.3.5 降低 GitHub API 依赖，许可清单静态化             |
| 本地化   | 未开始 | 仅简体中文；缺口清单见 `Mini Read/LOCALIZATION_GAP.md` |

## 已实现的功能模块

### 书库

- EPUB 导入：多选导入、按文件内容（SHA-256）去重（跳过 / 保留两者）、失败原因可读
- 导入加固：ZIP 预检（条目数、单文件与总解压体积、压缩比上限）、拒绝路径穿越与符号链接、XML 编码嗅探（UTF-8 / UTF-16LE / UTF-16BE）、DRM / 加密检测
- 自适应书架：封面按原始开本呈现，列宽自适应（iPhone 约 2 列 / iPad 约 5 列），空书库提供可点按的添加入口
- 8 种排序（最近阅读、添加时间新/旧、书名 A-Z、书名拼音、作者、进度未读/已完成优先）与书名 / 作者 / 出版社搜索
- 元数据编辑：书名、作者、出版社、封面，可从原书一键还原
- 书单：创建、重命名、删除、换封面、加书，内置不可删的默认书单（My Favorite）
- 存储管理：六类占用明细（原书文件 / 书籍内容 / 分页缓存 / 背景与头像 / 字体 / 数据库）、按书统计、缓存上限与封面画质、清理分页缓存与孤儿残留、修复重复设置记录

### 阅读

- 两种翻页：仿真卷曲 / 连续滑动；iPad 双页跨页（固定卷曲）；音量键翻页
- 排版可调：字体（系统 / 宋体 / 黑体 / 霞鹜文楷，可导入 TTF/OTF）、字号、行距、段距、字距、四边页边距、对齐方式、首行缩进
- 纸面主题：6 种纯色 + 自定义取色 + 8 种纸纹（经典纸纹、羊皮纸与 6 款扫描纸纹），墨色按纸面亮度自动适配
- 页眉章节标题与页脚页码，位置与格式独立可选；支持沉浸模式自动隐藏工具栏
- 扉页与版权页自动排版；首屏渲染完成后才显示阅读器，空白或损坏章节有兜底
- 改字号 / 转屏后按字符锚点还原阅读位置，不丢页（进度同时保存页码与章节内字符偏移）
- 启动时回到上次阅读：可在「阅读体验 → 辅助功能 → 启动恢复」开启（默认关闭）
- 目录面板：目录 / 书签 / 笔记三页签，章节树、已读标记、父章进度，支持锚点（fragment）精确跳转；iPhone 为系统 sheet，iPad 默认自绘浮层（可切换系统 sheet）
- 全书搜索：整本索引，结果显示章节 / 页码 / 上下文摘要并高亮命中词，支持上一处 / 下一处，点击跳转并临时高亮（不写入标注）

### 标注与笔记

- 4 种标注样式（高亮 / 下划线 / 波浪线 / 删除线）× 5 种颜色
- 底色透明度可调；线条另设「细 / 标准 / 粗」三档，与底色深浅互不牵连
- 长按按**整句**选中：以中文句号为界，不跨段落；无句号的段落回退到标点之间的短语
- 拖柄调整、跨页选区；选区仅以底色标示，边界由两端手柄表达
- 选区菜单：添加标注（一键套用默认样式与颜色）、样式、颜色、添加/编辑笔记、复制、分享、移除标注
- 笔记编辑器：原文块以标注色铺底；编辑已有笔记先停半屏，开始输入自动升到全屏；有未保存改动时取消需二次确认
- 右侧留白笔记指示器：竖条 / 圆点两种样式，**点按直接打开该处笔记**，可整体关闭
- 笔记列表一键跳转并聚焦对应正文；标注与笔记可一键分享为 Markdown 文本
- 书签：当前页开关式增删、按阅读顺序排列、精确跳转

### 阅读数据

- 自动记录阅读会话（跨午夜按日切分，短于 5 秒的误触不计，相邻会话自动合并）
- 统计页首屏（固定窗口，不随范围变化）：今日时长、连续天数、本周 / 累计时长、已读完本数、近 14 天柱状图，以及「最近 84 天阅读活跃度」日历热力图（按自然周对齐，大字号降级为数字）
- 范围选择（近 7 天 / 30 天 / 12 周 / 12 月）下的详细统计：阅读趋势、阅读时段（周几 × 小时热力图 / 按阅读时长）、单次阅读分布、常读作者、阅读洞察（章节节奏、深夜阅读、书签、有阅读的天数）
- 首页：简报卡、今日 / 本周概览、最近阅读；与统计页共用同一统计引擎，数字一致
- 所有统计仅在本机计算

### 外观与系统

- App 外观三态（跟随系统 / 浅色 / 深色），强调色、背景（纯色 / 渐变 / 图片）
- 适配 Liquid Glass（iOS 26）与材质退化（iOS 18）
- 设置界面：iPad 分组侧栏 / iPhone 列表，统一墨色 SF Symbol 图标
- 设置配置文件：保存 / 套用 / 重命名 / 删除；配置导出 / 导入（JSON）；恢复默认设置不影响书籍与阅读数据
- 个性化 → 强迫症选项：iPad 目录面板可切换为系统 sheet（默认保持自绘浮层）
- Dynamic Type、降低动态效果、VoiceOver 全量支持（含统计图表 `AXChartDescriptor`）
- 关于与帮助：应用图标、版本、检查更新、更新日志、开源许可、反馈与建议、GitHub 仓库
  - 版本与更新日志来自 GitHub：`releases.atom` 为主，`/releases/latest` 302 与 REST API 兜底；快照落盘缓存 15 分钟，检查更新结果缓存 5 分钟
  - 开源许可与第三方组件清单为内置静态数据（`AppLicenseCatalog`，版本与 `Package.resolved` 对齐）

### 数据与隐私

- 纯本地阅读器：书籍、进度、书签、标注、统计全部保存在本机 SwiftData 与 App 容器，不提供账号与云同步
- 显式 `SchemaVersion` / `MigrationPlan`（当前 V4 / 4.0.0）；数据库打不开时进入可恢复错误页（重试 / 只读打开 / 导出诊断日志），不再崩溃
- 隐私清单 `PrivacyInfo.xcprivacy`：不跟踪、不收集数据；唯一网络请求用于「关于」页读取 GitHub 公开信息

## 近期新增与调整

### v1.3.5（2026-12-27）关于页降低 GitHub API 依赖

- 发布列表与更新日志改由 GitHub `releases.atom` 读取，失败时才回退 REST API（带 `If-None-Match`，304 不占配额）
- 「检查更新」依次尝试 Atom → `/releases/latest` 302 → REST API，结果落盘并设 5 分钟冷却
- 开源许可与第三方组件清单静态化；关于页移除仓库星标与同步状态展示，仅失败时出现「重试」并说明原因

### v1.3.0（2026-12-26）阅读器面板收敛与统计整合

- iPad 目录面板新增「目录面板使用系统组件」偏好（设置 → 个性化 → 强迫症选项），开启后与 iPhone 一样走系统 sheet；默认保持 ZStack 自绘浮层
- 目录浮层退场改为「模糊 + 微缩 + 淡出」（`Animatable` 逐帧插值，降低动态效果下仅淡出）；点按纸面关闭面板补齐动画
- 阅读搜索面板重构为 `NavigationStack` + 分组底色骨架：胶囊式上一处 / 下一处（44pt 命中区）、选中项高亮、下滑收起键盘
- 笔记编辑器聚焦写作：原文块以标注色铺底，移除颜色 / 样式入口（由选区菜单或默认设置决定）；编辑已有笔记先停半屏，开始输入自动升全屏；未保存取消需二次确认
- 选区高亮去掉蓝色描边，只保留底色
- 删除与统计重复的「个人页」sheet：84 天活跃度热力图迁入统计页（修正自然周对齐），「读完 N 本」并入 Hero；设置页头像入口暂时隐藏
- 设置界面刷新：图标统一为墨色 SF Symbol、iPad 侧栏分组去卡片化、标题改为 Settings
- 空书单封面改为虚线描边占位
- SwiftData Schema 升级至 V4（4.0.0）：`AppSettings` 新增 `tocPanelUsesSystemSheet`（63 字段），保留 V1 → V2 → V3 → V4 迁移链与冻结模型副本
- 最低部署目标提升至 iOS 18.6
- 新增 `Mini Read/LOCALIZATION_GAP.md`：基于编译器 `.stringsdata` 的本地化缺口报告（523 个提取调用点、422 个去重 key、558 处未提取中文字面量）

### v1.2.0（2026-12-25）

- 更新应用图标（Icon Composer `miniread.icon` 与 `icon.imageset`），关于页读取新图标

### v1.1.3（2026-12-18）

- 阅读统计精简：移除书籍维度与书库进度卡片，仪表盘聚焦趋势、时段、单次、作者与洞察
- 纸纹与纯色阅读背景预设共用同一套自适应网格与卡片样式

## 已知限制与待办

### 已知限制

- **仅简体中文**：工程没有本地化资源，`appLanguage` 设置已下线；大量界面文案为硬编码中文（详见 `LOCALIZATION_GAP.md`）
- **仅本地 EPUB**：支持 EPUB 2（NCX）与 EPUB 3（nav）；不支持 DRM / 加密书籍（导入时明确拒绝并说明原因）、PDF、MOBI / AZW3；无账号、云同步与在线书源
- **翻页约束**：iPad 双页固定使用仿真卷曲（`.pageCurl`）；其余设备开启「降低动态效果」时强制连续滑动；连续滑动是跟手拖动 + 分页吸附，并非 Apple Books 的离散整页滑入
- **网络能力有限**：唯一出网是「关于」页访问 GitHub 公开信息；未登录 REST API 限额 60 次/小时（同出口 IP 共享），现已以 Atom / 302 为主降低依赖
- **分发方式**：未上架 App Store，仅提供未签名 IPA，需自行签名安装（详见[安装方式](#安装方式)）；构建依赖 Xcode 26（`.icon` 图标与 iOS 26 SDK）
- **数据仅在本机**：无跨设备同步；卸载或清除 App 数据会丢失书库、进度与统计

### 待办

- [ ] 本地化：先把 `title:` / `label:` / `name:` 等标签形参由 `String` 改为 `LocalizedStringKey`（可一次覆盖 111 处缺口），再逐条补 `String(localized:)` 与多语言资源；注意 `FontFamily`、`SettingsGroup` 等 rawValue 是持久化值或标识，不能直接翻译
- [ ] 恢复设置页头像入口（当前隐藏，代码中保留恢复入口）
- [ ] 清理遗留：`ContentProvider.swift` 测试夹具死代码；配置导出默认文件名仍为历史命名「Vellium 配置」；部分源文件头保留旧工程名 `TheNewVellium`
- [ ] 持续打磨阅读器面板转场与统计细节，向 Apple Books 体验对齐

## 技术栈

- SwiftUI 为主，排版与翻页用 UIKit：`UIPageViewController` + TextKit（一章共享一份 `NSTextStorage` / `NSLayoutManager`，按页切 `NSTextContainer` 分页）
- 数据层 SwiftData；EPUB 解析支持 EPUB 2（NCX）与 EPUB 3（nav）
- 搜索：`ChapterHTMLParser` 结构化文本 → 章节内匹配 → 全书后台逐章索引（可取消、代次校验）
- 关于页数据：GitHub `releases.atom`（SWXMLHash 解析）+ `/releases/latest` 302 + REST API 兜底，`HTMLMarkdown` 转换发布说明
- 最低 iOS 18.6，Xcode 26 构建（使用 iOS 26 SDK 的 Liquid Glass 与 Icon Composer 图标）；Swift 5，默认 MainActor 隔离
- SPM 依赖：ZipArchive 2.6.0、SWXMLHash 8.1.1、Kanna 6.1.0


## 项目结构

```text
Mini Read/
├── Mini Read/                  # 源码与资源
│   ├── App/                    # 入口、SwiftData 容器启动与失败降级
│   ├── Models/                 # SwiftData 模型与迁移（StoreSchema V1–V4）、设置模型、阅读统计引擎
│   ├── Services/               # EPUB 解析、导入加固、分页排版、搜索、标注、存储、GitHub
│   ├── Views/                  # 首页、书库、阅读器、统计、设置、关于
│   ├── View Model/             # AboutViewModel、ContentsPanelModel
│   ├── Components/             # 通用控件
│   ├── Helpers/                # 翻页转场等
│   ├── Utils/                  # 颜色、触觉、玻璃材质降级
│   ├── Resources/              # 内置字体、miniread.icon
│   └── Assets.xcassets/        # App 背景与纸纹素材
├── LOCALIZATION_GAP.md         # 本地化缺口报告（编译器提取结果）
├── Mini Read.xcodeproj/        # Xcode 工程（含 SwiftPM 依赖）
└── Mini-Read-Info.plist        # 场景清单与 UIAppFonts
.github/workflows/main.yml      # Tag 触发的未签名 IPA 构建与 Release
```

## 构建与运行

- 环境：macOS + Xcode 26（需支持 `.icon` 图标与 iOS 26 SDK），最低部署目标 iOS 18.6
- 用 Xcode 打开 `Mini Read/Mini Read.xcodeproj`，选择 `Mini Read` scheme 与运行设备（模拟器 / 真机）
- 真机运行需在 Signing & Capabilities 把 Team 改为自己的（工程内预置的是作者 Team）；首次打开会自动解析 SwiftPM 依赖

```bash
xcodebuild -project "Mini Read/Mini Read.xcodeproj" \
  -scheme "Mini Read" \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  build
```

## 发布流程

- 推送 `vX.Y.Z` 格式的 tag 会触发 `.github/workflows/main.yml`：在 `macos-26` 运行器上选用 Xcode 26，构建 Release 未签名包并打包 `Mini-Read.ipa` 与 `INSTALL.txt`，发布到 GitHub Release
- 安装：产物为未签名 IPA，用户侧安装方式见[安装方式](#安装方式)

## 开源许可

- 本项目基于 Apache License 2.0 开源，详见 [LICENSE](LICENSE)
- 第三方依赖（Kanna 6.1.0、SWXMLHash 8.1.1、ZipArchive 2.6.0，均为 MIT）的版本由 `Package.resolved` 固定，许可清单内置在 App 内「关于与帮助 → 开源许可」，正文跳转 GitHub 查看
