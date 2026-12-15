# Mini Read 6

一款为 iPad mini 设计开发的本地 EPUB 电子书阅读器，同时适配 iPhone 与 iPad。

> 贡献模型：DeepSeek v4pro / v4.1flash、Claude 3.5 / 5.5、Hy4

[![Platform](https://img.shields.io/badge/Platform-iOS%2018.5%2B-blue.svg)](#技术栈)
[![Xcode](https://img.shields.io/badge/Xcode-26%2B-blue.svg)](#构建与运行)
[![License](https://img.shields.io/badge/License-Apache%202.0-green.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/piedness/Mini-Read-6)](https://github.com/piedness/Mini-Read-6/releases)

## 功能特性

### 书库
- EPUB 导入：多选导入、按文件内容（SHA-256）去重（跳过 / 保留两者）、失败原因可读
- 导入加固：ZIP 预检（条目数、单文件与总解压体积、压缩比上限）、拒绝路径穿越与符号链接、XML 编码嗅探（UTF-8 / UTF-16LE / UTF-16BE）、DRM / 加密检测
- 自适应书架：封面按原始开本呈现，列宽自适应（iPhone 约 2 列 / iPad 约 5 列），空书库提供可点按的添加入口
- 8 种排序（最近阅读、添加时间新/旧、书名 A-Z、书名拼音、作者、进度未读/已完成优先）与书名 / 作者 / 出版社搜索
- 元数据编辑：书名、作者、出版社、封面，可从原书一键还原
- 书单：创建、重命名、删除、换封面、加书，内置不可删的默认书单（My Favorite）
- 存储管理：六类占用明细（书籍 / 解压目录 / 分页缓存 / 字体 / 媒体 / 数据库）、按书统计、缓存上限与封面画质、清理分页缓存与孤儿残留、修复重复设置记录

### 阅读
- 两种翻页：仿真卷曲 / 连续滑动；iPad 双页跨页；音量键翻页
- 排版可调：字体（系统 / 宋体 / 黑体 / 霞鹜文楷，可导入 TTF/OTF）、字号、行距、段距、字距、四边页边距、对齐方式、首行缩进
- 纸面主题：6 种纯色 + 自定义取色 + 8 种纸纹（经典纸纹、羊皮纸与 6 款扫描纸纹），墨色按纸面亮度自动适配
- 页眉章节标题与页脚页码，位置与格式独立可选；支持沉浸模式自动隐藏工具栏
- 扉页与版权页自动排版；首屏渲染完成后才显示阅读器，空白或损坏章节有兜底
- 改字号 / 转屏后按字符锚点还原阅读位置，不丢页（进度同时保存页码与章节内字符偏移）
- 启动时回到上次阅读：可在「阅读体验 → 辅助功能 → 启动恢复」开启（默认关闭）
- 目录面板：目录 / 书签 / 笔记三页签，章节树、已读标记、父章进度，支持锚点（fragment）精确跳转
- 全书搜索：整本索引，结果显示章节 / 页码 / 上下文摘要并高亮命中词，支持上一处 / 下一处，点击跳转并临时高亮（不写入标注）

### 标注与笔记
- 4 种标注样式（高亮 / 下划线 / 波浪线 / 删除线）× 5 种颜色
- 底色透明度可调；线条另设「细 / 标准 / 粗」三档，与底色深浅互不牵连
- 长按按**整句**选中：以中文句号为界，不跨段落；无句号的段落回退到标点之间的短语
- 拖柄调整、跨页选区
- 选区菜单：添加标注（一键套用默认样式与颜色）、样式、颜色、添加/编辑笔记、复制、分享、移除标注
- 右侧留白笔记指示器：竖条 / 圆点两种样式，**点按直接打开该处笔记**，可整体关闭
- 笔记列表一键跳转并聚焦对应正文
- 标注与笔记一键分享为 Markdown 文本
- 书签：当前页开关式增删、按阅读顺序排列、精确跳转

### 阅读数据
- 自动记录阅读会话（跨午夜按日切分，短于 5 秒的误触不计）
- 今日时长、连续天数、总时长、预计读完所需时间；首页、个人页与统计页统一由同一统计引擎计算
- 阅读趋势（近 7 天 / 30 天 / 12 周 / 12 月）、时段热力图、单次时长分布、本期书籍、常读作者、阅读洞察
- 首页简报卡与最近 84 天阅读活跃度

### 外观与系统
- App 外观三态（跟随系统 / 浅色 / 深色），强调色、背景（纯色 / 渐变 / 图片）
- 适配 Liquid Glass（iOS 26）与材质退化（iOS 18）
- 设置配置文件：保存 / 套用 / 重命名 / 删除；设置配置导出 / 导入（JSON）；恢复默认设置不影响书籍与阅读数据
- Dynamic Type、降低动态效果、VoiceOver 全量支持（含统计图表 `AXChartDescriptor`）
- 关于与帮助：版本、最新发布、检查更新、更新日志、开源许可、GitHub 仓库与反馈入口从 GitHub 拉取并本地缓存 15 分钟

### 数据与隐私
- 纯本地阅读器：书籍、进度、书签、标注、统计全部保存在本机 SwiftData 与 App 容器，不提供账号与云同步
- 显式 `SchemaVersion` / `MigrationPlan`；数据库打不开时进入可恢复错误页（重试 / 只读打开 / 导出诊断日志），不再崩溃
- 隐私清单 `PrivacyInfo.xcprivacy`：不跟踪、不收集数据；唯一网络请求用于「关于」页读取 GitHub 公开信息

## 技术栈

- SwiftUI 为主，排版与翻页用 UIKit：`UIPageViewController` + TextKit
  （一章共享一份 `NSTextStorage` / `NSLayoutManager`，按页切 `NSTextContainer` 分页）
- 数据层 SwiftData；EPUB 解析支持 EPUB 2（NCX）与 EPUB 3（nav）
- 搜索：`ChapterHTMLParser` 结构化文本 → 章节内匹配 → 全书后台逐章索引（可取消、代次校验）
- 最低 iOS 18.5，Xcode 26 构建（使用 iOS 26 SDK 的 Liquid Glass 与 Icon Composer 图标）；Swift 5，默认 MainActor 隔离
- SPM 依赖：ZipArchive 2.6.0、SWXMLHash 8.1.1、Kanna 6.1.0

## 项目结构

```text
Mini Read/
├── Mini Read/                  # 源码与资源
│   ├── App/                    # 入口、SwiftData 容器启动与失败降级
│   ├── Models/                 # SwiftData 模型、设置模型、阅读统计
│   ├── Services/               # EPUB 解析、导入加固、分页排版、搜索、标注、存储、GitHub
│   ├── Views/                  # 首页、书库、阅读器、统计、设置
│   ├── Components/             # 通用控件
│   ├── Helpers/                # 翻页转场等
│   ├── Utils/                  # 颜色、触觉、玻璃材质降级
│   ├── Resources/              # 内置字体、miniread.icon
│   └── Assets.xcassets/        # App 背景与纸纹素材
├── Mini Read.xcodeproj/        # Xcode 工程（含 SwiftPM 依赖）
├── Mini-Read-Info.plist        # 场景清单与 UIAppFonts
└── PROMPT.md                   # 开发任务提示词
.github/workflows/main.yml      # Tag 触发的未签名 IPA 构建与 Release
```

## 构建与运行

- 环境：macOS + Xcode 26（需支持 `.icon` 图标与 iOS 26 SDK），最低部署目标 iOS 18.5
- 用 Xcode 打开 `Mini Read/Mini Read.xcodeproj`，选择 `Mini Read` scheme 与运行设备（模拟器 / 真机）
- 真机运行需在 Signing & Capabilities 中选择自己的 Team；首次打开会自动解析 SwiftPM 依赖

```bash
xcodebuild -project "Mini Read/Mini Read.xcodeproj" \
  -scheme "Mini Read" \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  build
```

## 发布流程

- 推送 `vX.Y.Z` 格式的 tag 会触发 `.github/workflows/main.yml`：在 `macos-26` 运行器上选用 Xcode 26，构建 Release 未签名包并打包 `Mini-Read.ipa` 与 `INSTALL.txt`，发布到 GitHub Release
- 安装：使用 AltStore 或 Sideloadly 以自己的 Apple ID 签名（免费账号签名有效期约 7 天）

## 开源许可

- 本项目基于 Apache License 2.0 开源，详见 [LICENSE](LICENSE)
- 第三方依赖（ZipArchive、SWXMLHash、Kanna 等）许可见 App 内「关于与帮助 → 开源许可」
