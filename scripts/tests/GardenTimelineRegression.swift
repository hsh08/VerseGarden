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
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12))!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let before = calendar.date(byAdding: .day, value: -2, to: now)!
        func event(_ type: GardenActivityType, _ date: Date) -> GardenActivity {
            GardenActivity(type: type, title: "fixture", sourceId: type == .verseRead ? "confirmed-read:fixture" : nil, createdAt: date)
        }
        let trio: [GardenActivityType] = [.scriptureCopy, .prayer, .qtCompleted]
        for order in [[0,1,2], [0,2,1], [1,0,2], [1,2,0], [2,0,1], [2,1,0]] {
            var events = [GardenActivity]()
            for index in order {
                let wasComplete = GardenAchievement(activities: events, calendar: calendar, now: now).isComplete(on: now)
                events.append(event(trio[index], now))
                let state = GardenAchievement(activities: events, calendar: calendar, now: now)
                precondition(!wasComplete)
                precondition(state.isComplete(on: now) == (events.count == 3))
            }
            events.append(event(.prayer, now))
            let state = GardenAchievement(activities: events, calendar: calendar, now: now)
            precondition(state.counts(on: now)[.prayer] == 2 && state.streak(complete: true) == 1)
        }
        let history = trio.map { event($0, yesterday) } + trio.map { event($0, before) }
        let state = GardenAchievement(activities: history + [event(.verseRead, now)], calendar: calendar, now: now)
        precondition(state.streak() == 2 && state.streak(complete: true) == 2)
        precondition(state.week(containing: now).count == 7)
        precondition(calendar.component(.weekday, from: state.week(containing: now)[0]) == 2)
        let removedPrayer = history.filter { $0.type != .prayer }
        precondition(GardenAchievement(activities: removedPrayer, calendar: calendar, now: now).streak(complete: true) == 0)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        let future = GardenAchievement(activities: trio.map { event($0, tomorrow) }, calendar: calendar, now: now)
        precondition(!future.isComplete(on: tomorrow) && future.streak() == 0)
        let visit = GardenActivity(type: .verseRead, title: "legacy visit", createdAt: now)
        precondition(GardenAchievement(activities: [visit], calendar: calendar, now: now).streak() == 0)
        precondition(GardenActivityTimelineBuilder.currentStreak(from: [GardenActivity(type: .verseRead, title: "visit")]) == 0)
        let explicitRead = GardenActivity(type: .verseRead, title: "old confirmed read", sourceId: "confirmed-read:legacy", createdAt: now)
        precondition(GardenAchievement(activities: [explicitRead], calendar: calendar, now: now).streak() == 0)
        for type in [GardenActivityType.verseLiked, .scriptureCopy, .prayer, .qtCompleted] {
            precondition(GardenAchievement(activities: [event(type, now)], calendar: calendar, now: now).streak() == 1)
        }
        let gap = GardenAchievement(activities: trio.map { event($0, before) }, calendar: calendar, now: now)
        precondition(gap.streak() == 0 && gap.streak(complete: true) == 0)
        for zone in ["Asia/Seoul", "America/Los_Angeles", "UTC"] {
            var local = Calendar(identifier: .gregorian)
            local.timeZone = TimeZone(identifier: zone)!
            for parts in [DateComponents(year: 2026, month: 3, day: 9), DateComponents(year: 2026, month: 12, day: 1), DateComponents(year: 2027, month: 1, day: 1)] {
                let midnight = local.date(from: parts)!
                let yesterday = local.date(byAdding: .day, value: -1, to: midnight)!
                let events = trio.map { event($0, yesterday.addingTimeInterval(60)) }
                let state = GardenAchievement(activities: events, calendar: local, now: midnight)
                precondition(state.streak() == 1 && state.streak(complete: true) == 1)
                let next = local.date(byAdding: .day, value: 1, to: midnight)!
                precondition(GardenAchievement(activities: events, calendar: local, now: next).streak() == 0)
            }
        }
        for source in ["direct", "theme", "customList", "plan"] {
            let saved = WritingRecord(ownerUserId: "reader", date: now, verseId: "different-from-todays-verse",
                book: "창세기", chapter: 1, verse: 2, originalText: "test", userText: "test", completedAt: now, sourceType: source)
            db.insert(saved)
            try db.save()
            let owned = try db.fetch(FetchDescriptor<WritingRecord>()).filter { $0.ownerUserId == "reader" && !$0.pendingDeletion }
            let merged = GardenActivityTimelineBuilder.mergedActivities(writingRecords: owned, prayerRecords: [], activityLog: [])
            let prayerAndQT = [event(.prayer, now), event(.qtCompleted, now)]
            let achievement = GardenAchievement(activities: merged + prayerAndQT, calendar: calendar, now: now)
            precondition(achievement.counts(on: now)[.scriptureCopy] == 1 && achievement.isComplete(on: now))
            saved.pendingDeletion = true
            try db.save()
            let remaining = try db.fetch(FetchDescriptor<WritingRecord>()).filter { $0.ownerUserId == "reader" && !$0.pendingDeletion }
            let removed = GardenActivityTimelineBuilder.mergedActivities(writingRecords: remaining, prayerRecords: [], activityLog: [])
            precondition(removed.isEmpty)
        }
        print("PASS arbitrary verse and all writing source types count, deleted records excluded")
        print("PASS Seoul/Los Angeles/UTC midnight, DST, month and year boundaries")
        let suite = "garden-bloom-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let readingStore = GardenActivityStore(defaults: defaults, calendar: calendar)
        readingStore.setActiveUserID("A")
        readingStore.addActivity(GardenActivity(type: .verseRead, title: "visit", verseId: "verse", createdAt: now))
        let confirmed = GardenActivity(type: .verseRead, title: "read", verseId: "verse", sourceId: "confirmed-read:verse:day", createdAt: now)
        readingStore.addActivity(confirmed)
        readingStore.addActivity(confirmed)
        precondition(readingStore.activities.count == 2)
        precondition(GardenAchievement(activities: readingStore.activities, calendar: calendar, now: now).counts(on: now)[.verseRead] == nil)
        print("PASS legacy and explicit read logs remain stored and are excluded from new streaks")
        let ledger = GardenBloomLedger(defaults: defaults)
        precondition(ledger.claim(owner: "A", date: now, calendar: calendar))
        precondition(!ledger.claim(owner: "A", date: now, calendar: calendar))
        precondition(GardenBloomLedger(defaults: UserDefaults(suiteName: suite)!).claim(owner: "B", date: now, calendar: calendar))
        precondition(!GardenBloomLedger(defaults: UserDefaults(suiteName: suite)!).claim(owner: "A", date: now, calendar: calendar))
        precondition(ledger.claim(owner: "A", date: tomorrow, calendar: calendar))
        // A deleted prayer changes achievement; the durable presentation ledger
        // intentionally survives. A newly completed prayer emits an event again.
        let first = GardenAchievement(activities: trio.map { event($0, now) }, calendar: calendar, now: now)
        let deleted = GardenAchievement(activities: [event(.scriptureCopy, now), event(.qtCompleted, now)], calendar: calendar, now: now)
        let rewritten = GardenAchievement(activities: deleted.activities + [event(.prayer, now)], calendar: calendar, now: now)
        precondition(first.isComplete(on: now) && first.streak() == 1 && first.streak(complete: true) == 1)
        precondition(!deleted.isComplete(on: now) && deleted.streak() == 1 && deleted.streak(complete: true) == 0)
        precondition(rewritten.isComplete(on: now) && rewritten.streak() == 1 && rewritten.streak(complete: true) == 1)
        precondition(ledger.claim(owner: "delete-rewrite", date: now, calendar: calendar))
        var received: GardenLocalCompletion?
        let observer = NotificationCenter.default.addObserver(forName: GardenLocalCompletion.notification, object: nil, queue: nil) { received = $0.object as? GardenLocalCompletion }
        GardenLocalCompletion.post(owner: "delete-rewrite", date: now, wasComplete: deleted.isComplete(on: now))
        precondition(received?.owner == "delete-rewrite" && received?.wasComplete == false)
        NotificationCenter.default.removeObserver(observer)
        precondition(!GardenBloomLedger(defaults: UserDefaults(suiteName: suite)!).claim(owner: "delete-rewrite", date: now, calendar: calendar))
        precondition(ledger.claim(owner: "never-presented", date: now, calendar: calendar))
        print("PASS delete/rewrite: 3→2→3 activities, complete streak 1→0→1, event delivered, same-day ledger blocks repeat, unseen owner allowed")
        print("PASS bloom account isolation, repeated save, persistence reopen, next day")
        print("PASS achievement six orders, repetitions, historical records, deletion, yesterday grace, year boundary, future dates, Monday week")
        print("PASS Garden 3 → 2, reopen, repeated copies and QT, distinct days, removal of each source")
    }
}
