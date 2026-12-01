//
//  视图与组织.swift
//  vellium1218
//
//  Created by Max Piednes on 2026/2/16.
//
import SwiftUI
import SwiftData

// MARK: - 书库管理

// 视图与组织
struct LibraryViewSettingsView: View {
    @Bindable var settings: AppSettings
    
    var body: some View {
        List {
            // 排序方式
            //
            // 原先这里还有一个「显示方式」（网格 / 封面墙）——书架从来没有
            // 封面墙实现，`libraryViewMode` 也没有任何读取方。P1-1 已下线该字段，
            // 入口一并移除；书架始终是 `BookCardFlow` 的自适应网格。
            Section {
                Picker("排序方式", selection: $settings.sortBy) {
                    Text("最近阅读").tag("recentlyRead")
                    Text("添加时间 (最新)").tag("dateAddedNew")
                    Text("添加时间 (最早)").tag("dateAddedOld")
                    Text("书名 (A-Z)").tag("titleAZ")
                    Text("书名 (拼音)").tag("titlePinyin")
                    Text("作者").tag("author")
                    Text("进度 (未读优先)").tag("progressUnread")
                    Text("进度 (已完成优先)").tag("progressCompleted")
                }
            } header: {
                Text("排序方式")
            }
            
        }
        .modifier(CustomListModifier(title: "视图与组织"))
    }
}
