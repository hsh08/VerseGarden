import Foundation
import SwiftData

// QTModels also accepts daily verse suggestions. The headless fixture never constructs one.
struct TodayVerseContent {
    let verse: LocalBibleVerse?
    let referenceText: String
    let displayText: String
}

@main
struct GardenTimelineRegression {
    @MainActor static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema([WritingRecord.self, PrayerWritingRecord.self])
        let configuration = ModelConfiguration(schema: schema, url: folder.appending(path: "Garden.store"))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let verse = "창세기-1-1"
        func copy(on day: Date) -> WritingRecord {
            WritingRecord(ownerUserId: "reader", date: day, verseId: verse, book: "창세기", chapter: 1,
                          verse: 1, originalText: "원문", userText: "원문", completedAt: day)
        }
        let prayer = PrayerWritingRecord(ownerUserId: "reader", date: date, completedAt: date,
                                        sourceType: "freeformPrayer", titleSnapshot: "기도", originalText: "", userText: "")
        let writing = copy(on: date)
        let liked = LikedVerseRecord(verseId: verse, createdAt: date)
        let mirrors = [
            GardenActivity(type: .prayer, title: "기도", sourceId: prayer.id.uuidString, createdAt: date),
            GardenActivity(type: .scriptureCopy, title: "필사", sourceId: writing.id.uuidString, createdAt: date),
            GardenActivity(type: .verseLiked, title: "저장", verseId: verse, createdAt: date)
        ]
        func activities(_ db: ModelContext, likes: [LikedVerseRecord]? = nil,
                        qt: [QTRecord] = []) throws -> [GardenActivity] {
            let copies = try db.fetch(FetchDescriptor<WritingRecord>()).filter { !$0.pendingDeletion }
            let prayers = try db.fetch(FetchDescriptor<PrayerWritingRecord>()).records(for: "reader")
            return GardenActivityTimelineBuilder.mergedActivities(writingRecords: copies, prayerRecords: prayers,
                qtRecords: qt, likedVerseRecords: likes ?? [liked], activityLog: mirrors)
        }
        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            let db = container.mainContext
            db.insert(writing)
            db.insert(prayer)
            try db.save()
            let before = try activities(db)
            precondition(before.count == 3)
            prayer.pendingDeletion = true
            try db.save()
            let after = try activities(db)
            precondition(after.count == 2 && !after.contains { $0.type == .prayer })
        }
        let reopened = try ModelContainer(for: schema, configurations: configuration)
        let db = reopened.mainContext
        let restored = try activities(db)
        precondition(restored.count == 2)
        db.insert(copy(on: date))
        let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: date)!
        db.insert(copy(on: nextDay))
        try db.save()
        let repeated = try activities(db)
        let days = GardenActivityTimelineBuilder.daySummaries(from: repeated)
        precondition(days.count == 2 && days[Calendar.current.startOfDay(for: date)]?.totalCount == 3)
        for item in try db.fetch(FetchDescriptor<WritingRecord>()) { item.pendingDeletion = true }
        let qt = ["a", "b"].map { QTRecord(id: $0, dateKey: "test-day", date: date,
            verseId: verse, reference: "창세기 1:1", verseText: "원문", completedAt: date) }
        let qtOnly = try activities(db, likes: [], qt: qt)
        precondition(qtOnly.count == 2)
        let removed = try activities(db, likes: [])
        precondition(removed.isEmpty)
        print("PASS Garden 3 → 2, reopen, repeated copies and QT, distinct days, removal of each source")
    }
}
