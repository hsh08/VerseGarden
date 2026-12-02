import FirebaseAuth
import SwiftData
import Foundation
enum WritingSourceType: String { case plan }
@MainActor struct FirestoreWritingRecordService {
    static var remote: [WritingRecord] = []
    static var uploaded: [String] = []
    func fetchRecords(for userID: String) async throws -> [WritingRecord] { Self.remote }
    func createRecord(from record: WritingRecord, for userID: String) async throws -> String {
        Self.uploaded.append(record.userText)
        return record.id.uuidString
    }
    func updateRecord(_ record: WritingRecord, for userID: String) async throws {}
    func confirmMissing(_ key: String, owner: String) async throws -> Bool { false }
    func deleteRecord(recordId: String, localID: UUID, for userID: String) async throws {}
}
@main struct WritingCheck {
    @MainActor static func main() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let schema = Schema([WritingRecord.self])
        let config = ModelConfiguration(schema: schema, url: dir.appendingPathComponent("test.store"))
        func make(_ owner: String, _ text: String, id: UUID = UUID()) -> WritingRecord {
            WritingRecord(id: id, ownerUserId: owner, date: Date(), verseId: "fixture", book: "", chapter: 1, verse: 1,
                          originalText: "", userText: text, completedAt: Date())
        }
        do {
            let container = try ModelContainer(for: schema, configurations: config)
            let db = container.mainContext
            let legacy = make("", "legacy"), foreign = make("A","A-local"), local = make("B","B-local")
            db.insert(legacy)
            db.insert(foreign)
            db.insert(local)
            try db.save()
            let collision = make("B", "collision", id: legacy.id)
            collision.remoteDocumentId = "fixture"
            FirestoreWritingRecordService.remote = [collision]
            Auth.auth().currentUser = User("B")
            await WritingRecordSyncCoordinator().syncForAuthenticatedUser(userID: "B", modelContext: db)
            precondition(FirestoreWritingRecordService.uploaded == ["B-local"])
        }
        let reopened = try ModelContainer(for: schema, configurations: config)
        let rows = try reopened.mainContext.fetch(FetchDescriptor<WritingRecord>())
        precondition(rows.count == 3 && rows.records(for: "B").map(\.userText) == ["B-local"])
        precondition(rows.contains { $0.ownerUserId.isEmpty && $0.userText == "legacy" && $0.remoteDocumentId == nil })
        precondition(rows.records(for: "A").map(\.userText) == ["A-local"])
        print("PASS Writing upload, foreign and unowned UUID collisions, disk reopen")
    }
}
