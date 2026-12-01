//
//  ReadingStatsInput+Models.swift
//  Mini Read
//
//  模型 → 统计输入快照的唯一映射。
//
//  ## 为什么单独抽出来
//  首页的「今日 / 本周」卡、个人页的四张卡、统计详情页，三处都要把
//  SwiftData 模型转成 `ReadingStatsInput`。这段映射一旦各写一份，
//  「今日分钟」迟早会因为某处漏了一条 session 而对不上——正是 P1-2 要修的问题。
//
//  因此：**字段口径只有这一处**。视图只负责把 `@Query` 结果传进来，
//  聚合仍然在 `ReadingStatsEngine`（纯函数、可后台跑）。
//
//  ## 为什么是 @MainActor
//  `ReadingSession` / `bookItem` 都是 SwiftData 模型，读取必须在模型上下文
//  所在的 actor 上完成。转换完就只剩值类型，后续聚合与线程无关。
//

import Foundation
import SwiftData

@MainActor
extension ReadingStatsInput {

    init(
        range: ReadingStatsRange,
        now: Date = Date(),
        calendar: Calendar = .current,
        sessions: [ReadingSession],
        books: [bookItem],
        progressRecords: [ReadingProgressRecord],
        bookmarks: [Bookmark]
    ) {
        self.init(
            now: now,
            calendar: calendar,
            range: range,
            sessions: sessions.map {
                ReadingStatsSession(
                    bookKey: $0.bookKey,
                    start: $0.startedAt,
                    end: $0.endedAt,
                    seconds: $0.durationSeconds
                )
            },
            books: books.map {
                ReadingStatsBook(
                    key: $0.bookExtrSubdir.lastPathComponent,
                    title: $0.bookTitle,
                    author: $0.bookAuthor,
                    coverURL: $0.coverImageURLs.first,
                    progress: $0.readingProgress
                )
            },
            chapterReadDates: progressRecords.compactMap { $0.isRead ? $0.readAt : nil },
            bookmarkDates: bookmarks.map(\.createdAt),
            lastOpenedDates: books.compactMap(\.lastOpenedAt)
        )
    }
}
