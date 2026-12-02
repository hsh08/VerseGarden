import Foundation
import SwiftData

@main
struct PrayerStoreRegression {
    @MainActor static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema([PrayerTemplate.self, PrayerWritingRecord.self, PrayerTopic.self, PrayerDraft.self])
        let config = ModelConfiguration(schema: schema, url: folder.appending(path: "prayer.store"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let container = try ModelContainer(for: schema, configurations: config)
            let context = container.mainContext
            for uid in ["A", "B"] {
                let record = PrayerWritingRecord(ownerUserId: uid, remoteDocumentId: uid + "-remote",
                    date: now, completedAt: now, sourceType: "freeformPrayer", titleSnapshot: uid,
                    originalText: "snapshot-" + uid, userText: "private-" + uid)
                context.insert(record)
                context.insert(PrayerTopic(owner: uid, title: "topic-" + uid))
                var entry = PrayerEntry()
                entry.body = "draft-" + uid
                context.insert(try PrayerDraft(entry: entry, owner: uid, recordID: record.id))
            }
            try context.save()
        }
        let reopened = try ModelContainer(for: schema, configurations: config)
        let context = reopened.mainContext
        let records = try context.fetch(FetchDescriptor<PrayerWritingRecord>())
        let topics = try context.fetch(FetchDescriptor<PrayerTopic>())
        let drafts = try context.fetch(FetchDescriptor<PrayerDraft>())
        for uid in ["B", "A"] {
            let owned = records.records(for: uid)
            precondition(owned.count == 1 && owned[0].userText == "private-" + uid)
            precondition(owned[0].originalText == "snapshot-" + uid && owned[0].completedAt == now)
            precondition(owned[0].remoteDocumentId == uid + "-remote")
            precondition(topics.filter { $0.ownerUserId == uid }.map(\.title) == ["topic-" + uid])
            let draft = drafts.filter { $0.owner == uid }
            precondition(draft.count == 1 && draft[0].recordID == owned[0].id && draft[0].entry?.body == "draft-" + uid)
        }
        print("PASS Prayer records, snapshots, remote IDs, completion dates, topics and drafts after disk reopen")
    }
}
