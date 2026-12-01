//
//  阅读辅助.swift
//  vellium1218
//
//  Created by Max Piednes on 2026/2/16.
//
import SwiftUI
import SwiftData

// 阅读辅助
struct ReadingAssistView: View {
    @Bindable var settings: AppSettings
    @Environment(\.modelContext) private var modelContext

    // MARK: - 启动恢复

    /// 「启动时回到上次阅读」开关。
    ///
    /// 单独写 Binding 而不是直接绑定属性：这一项只在**下一个进程**里被读取
    /// （冷启动恢复），而读者改完很可能立刻上滑杀掉 App——不能等 SwiftData
    /// 的自动保存，那一次保存可能永远不来。
    private var restoreOnLaunchBinding: Binding<Bool> {
        Binding(
            get: { settings.restoreReaderOnLaunch },
            set: { newValue in
                settings.restoreReaderOnLaunch = newValue
                try? modelContext.save()
            }
        )
    }

    // MARK: - 页码

    /// 页码位置（底部偏左 / 中间 / 偏右）。历史值由 ReaderChrome 归一。
    private var pageNumberPositionBinding: Binding<String> {
        Binding(
            get: { ReaderChrome.pageNumberPositionTag(settings.pageNumberPosition) },
            set: { settings.pageNumberPosition = $0; notifyReader() }
        )
    }

    private var pageNumberFormatBinding: Binding<String> {
        Binding(
            get: { ReaderChrome.PageNumberFormat(rawValue: settings.pageNumberFormat)?.rawValue
                    ?? ReaderChrome.PageNumberFormat.book.rawValue },
            set: { settings.pageNumberFormat = $0; notifyReader() }
        )
    }

    // MARK: - 章节标题

    /// 标题位置（顶部偏左 / 中间 / 偏右）。历史值由 ReaderChrome 归一。
    private var chapterTitlePositionBinding: Binding<String> {
        Binding(
            get: { ReaderChrome.chapterTitlePositionTag(settings.chapterTitlePosition) },
            set: { settings.chapterTitlePosition = $0; notifyReader() }
        )
    }

    var body: some View {
        List {
            // 页码
            Section {
                Toggle("显示页码", isOn: $settings.showPageNumber)

                if settings.showPageNumber {
                    Picker("位置", selection: pageNumberPositionBinding) {
                        Text("底部偏左").tag("bottom left")
                        Text("底部中间").tag("bottom center")
                        Text("底部偏右").tag("bottom right")
                    }
                    Picker("格式", selection: pageNumberFormatBinding) {
                        Text("当前页码 / 整书页数").tag(ReaderChrome.PageNumberFormat.book.rawValue)
                        Text("本章页码 / 本章页数").tag(ReaderChrome.PageNumberFormat.chapter.rawValue)
                        Text("仅当前页码").tag(ReaderChrome.PageNumberFormat.current.rawValue)
                    }
                }
            } header: {
                Text("页码")
            }

            // 章节标题
            Section {
                Toggle("显示章节标题", isOn: $settings.showChapterTitle)

                if settings.showChapterTitle {
                    Picker("位置", selection: chapterTitlePositionBinding) {
                        Text("顶部偏左").tag("top left")
                        Text("顶部中间").tag("top center")
                        Text("顶部偏右").tag("top right")
                    }
                }
            } header: {
                Text("章节标题")
            }

            // 沉浸模式
            Section {
                Toggle("自动隐藏工具栏", isOn: $settings.autoHideToolbar)

                if settings.autoHideToolbar {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("延迟时间")
                            Spacer()
                            Text("\(Int(settings.toolbarHideDelay))秒")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.toolbarHideDelay, in: 1...10, step: 1)
                    }
                }
                Toggle("阅读时保持屏幕常亮", isOn: $settings.keepScreenOn)
            } header: {
                Text("沉浸模式")
            }

            // 启动恢复
            //
            // 这是稳定设置区（此前在「性能优化 → 实验性功能」）。它只管
            // 「进程被系统回收后再打开 App」这一条路径：记键照常发生，开关只决定
            // 要不要恢复，关掉后仍保留阅读进度（那是 lastReadSrc + PageProgress 的事）。
            Section {
                Toggle("启动时回到上次阅读", isOn: restoreOnLaunchBinding)
            } header: {
                Text("启动恢复")
            } footer: {
                Text("重新打开 App 时，直接回到上次正在读的那本书。关闭后每次启动都停在书库，阅读进度仍会保留。")
            }
        }
        .modifier(CustomListModifier(title: "辅助功能"))
    }
}

// MARK: - 通知 Helper

/// 页眉/页脚元素直接改变阅读页的布局与内容，改完必须让阅读器重排重绘。
/// （沉浸模式两项由 BookContent 的 @Query 自行观察，无需广播。）
fileprivate func notifyReader() {
    NotificationCenter.default.post(name: .appSettingsDidChange, object: nil)
}
