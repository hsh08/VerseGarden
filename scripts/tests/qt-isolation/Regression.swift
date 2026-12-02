import Foundation
import FirebaseAuth

struct TodayVerseContent {
    let verse: LocalBibleVerse?
    let referenceText: String
    let displayText: String
}

@MainActor
struct FirestoreQTRecordService {
    static var requests: [CheckedContinuation<[QTRecord], Error>] = []
    static var writes: [(String, String)] = []
    static var failWrite = false

    func fetchRecords(for userID: String) async throws -> [QTRecord] {
        try await withCheckedThrowingContinuation { Self.requests.append($0) }
    }

    func upsert(_ record: QTRecord, for userID: String) async throws {
        if Self.failWrite { throw URLError(.networkConnectionLost) }
        Self.writes.append((userID, record.prayerText))
    }
}

@MainActor
struct IsolationCheck {
    let suite: String
    let defaults: UserDefaults
    let store: QTStore
    let sync = QTRecordSyncCoordinator()
    let content = QTContent(date: Date(timeIntervalSince1970: 1_700_000_000), todayVerse: nil)
    let base = "versegarden_qt_records"

    init(suite: String) {
        self.suite = suite
        defaults = UserDefaults(suiteName: suite)!
        store = QTStore(defaults: defaults)
    }

    func select(_ uid: String?) {
        Auth.auth().currentUser = uid.map(User.init)
        store.setActiveUserID(uid)
    }

    func fetch(_ uid: String) async -> Task<Void, Never> {
        let count = FirestoreQTRecordService.requests.count
        let task = Task { await sync.syncForAuthenticatedUser(userID: uid, store: store) }
        while FirestoreQTRecordService.requests.count == count { await Task.yield() }
        return task
    }

    func verifyB() throws {
        precondition(store.records.map(\.prayerText) == ["B-local"])
        let bytes = try requiredData(defaults.data(forKey: base + "_B"))
        let rows = try JSONDecoder().decode([QTRecord].self, from: bytes)
        precondition(rows.map(\.prayerText) == ["B-local"])
    }

    func exercise() async throws {
        let foreign = QTRecord(id: "A-remote", dateKey: "fixture", date: Date(), verseId: nil,
                               reference: "", verseText: "", prayerText: "A-private")
        let legacy = try JSONEncoder().encode([foreign])
        defaults.set(legacy, forKey: base)
        precondition(QTStore(defaults: defaults).records.isEmpty)
        select("B")
        store.saveDraft(for: content, reflectionAnswer: "", applicationText: "", prayerText: "B-local", session: store.session!)
        select("A")
        let first = store.session!
        let completed = store.complete(content: content, reflectionAnswer: "answer", applicationText: "", prayerText: "A-normal", session: first)
        precondition(completed?.isCompleted == true)
        let slowA = await fetch("A")
        await sync.syncForAuthenticatedUser(userID: "A", store: store)
        precondition(FirestoreQTRecordService.requests.count == 1)
        // Auth changed before SwiftUI observed it.
        Auth.auth().currentUser = User("B")
        store.mergeRecordsFromSync([foreign], session: first)
        precondition(store.record(id: foreign.id) == nil)
        select("B")
        let slowB = await fetch("B")
        FirestoreQTRecordService.requests[0].resume(returning: [foreign, completed!])
        await slowA.value
        precondition(sync.isSyncing)
        store.mergeRecordsFromSync([foreign], session: first)
        precondition(store.saveDraft(for: content, reflectionAnswer: "", applicationText: "", prayerText: "stale", session: first) == nil)
        await sync.uploadRecord(foreign, session: first, store: store)
        precondition(FirestoreQTRecordService.writes.isEmpty)
        try verifyB()

        select("A")
        let oldA = await fetch("A")
        select(nil)
        precondition(store.records.isEmpty)
        select("A")
        precondition(first != store.session)
        let newA = await fetch("A")
        FirestoreQTRecordService.requests[3].resume(returning: [foreign])
        await newA.value
        let stale = QTRecord(id: "stale", dateKey: "old", date: Date(), verseId: nil,
                             reference: "", verseText: "", prayerText: "stale")
        FirestoreQTRecordService.requests[2].resume(returning: [stale])
        FirestoreQTRecordService.requests[1].resume(throwing: URLError(.notConnectedToInternet))
        await oldA.value
        await slowB.value
        precondition(store.record(id: stale.id) == nil && sync.errorMessage == nil)
        precondition(store.records.count == 2 && store.record(id: foreign.id) != nil)
        precondition(FirestoreQTRecordService.writes.count == 2)
        precondition(FirestoreQTRecordService.writes.allSatisfy { $0.0 == "A" })

        let offline = await fetch("A")
        FirestoreQTRecordService.requests[4].resume(throwing: URLError(.notConnectedToInternet))
        await offline.value
        precondition(sync.errorMessage != nil && store.records.count == 2)
        FirestoreQTRecordService.failWrite = true
        let failedUpload = await fetch("A")
        FirestoreQTRecordService.requests[5].resume(returning: [])
        await failedUpload.value
        precondition(sync.errorMessage != nil && !sync.isSyncing)
        let beforeFailure = defaults.data(forKey: base + "_A")
        let invalid = QTRecord(id: "invalid", dateKey: "bad", date: Date(timeIntervalSince1970: .nan),
                               verseId: nil, reference: "", verseText: "")
        let failedLocalSave = await fetch("A")
        FirestoreQTRecordService.requests[6].resume(returning: [invalid])
        await failedLocalSave.value
        precondition(sync.errorMessage != nil && store.record(id: "invalid") == nil)
        precondition(defaults.data(forKey: base + "_A") == beforeFailure)
        let signedOutRequest = await fetch("A")
        select(nil)
        FirestoreQTRecordService.requests[7].resume(returning: [foreign])
        await signedOutRequest.value
        precondition(store.records.isEmpty)
        select("B")
        try verifyB()
        precondition(defaults.data(forKey: base) == legacy)
        precondition(defaults.synchronize())
    }

    func reopen() throws {
        precondition(store.records.isEmpty)
        select("B")
        try verifyB()
        select("A")
        precondition(store.records.count == 2)
        precondition(store.records.contains { $0.isCompleted && $0.prayerText == "A-normal" })
        precondition(store.record(id: "A-remote")?.prayerText == "A-private")
        select("B")
        try verifyB()
    }

    private func requiredData(_ value: Data?) throws -> Data {
        guard let value else { throw CocoaError(.fileReadNoSuchFile) }
        return value
    }
}

#if os(macOS)
@main
struct Regression {
    @MainActor static func main() async throws {
        let check = IsolationCheck(suite: CommandLine.arguments[1])
        if CommandLine.arguments[2] == "exercise" {
            try await check.exercise()
        } else {
            try check.reopen()
            check.defaults.removePersistentDomain(forName: check.suite)
        }
        print("PASS " + CommandLine.arguments[2])
    }
}
#endif
