import SwiftUI
import SwiftData
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions

struct AccountDeletionNativeQAView: View {
    @Environment(\.modelContext) private var db
    @State private var result = "RUNNING native account deletion QA"
    var body: some View {
        Text(result).padding().task {
            do { try await AccountDeletionNativeQA.run(db); result = ProcessInfo.processInfo.environment["VG_DELETION_QA_STAGE"] == "resume" ? "PASS native deletion recovery and B preservation" : "READY_RELAUNCH" }
            catch { result = "FAIL native QA: \(error)" }
            try? result.write(to: URL.documentsDirectory.appending(path: "qa-result.txt"), atomically: true, encoding: .utf8)
            print(result)
        }
    }
}

@MainActor enum AccountDeletionNativeQA {
    static let password = "Emulator-only-12345"
    static let prefixes = ["versegarden_qt_records_", "likedVerseIds_", "likedVersePendingRemovals_", "versegarden_garden_activities_", "favoriteVerseId_", "versegarden_selected_writing_plan_id_", "versegarden_selected_community_", "hasCompletedOnboarding_", "versegarden_pending_community_qt_submissions_"]
    static func require(_ condition: Bool, _ label: String) throws {
        guard condition else { throw NSError(domain: label, code: 1) }
        print("PASS " + label)
    }
    static func local(_ uid: String, _ db: ModelContext) throws {
        let plan = ScriptureWritingPlan(ownerUserId: uid, title: "synthetic", book: "요한복음", startChapter: 1, endChapter: 1, startDate: Date(), endDate: Date(), totalDays: 1, totalVerses: 1)
        db.insert(plan)
        db.insert(PlanDayAssignment(planLocalId: plan.id, ownerUserId: uid, dayIndex: 1, date: Date(), book: "요한복음", startChapter: 1, startVerse: 1, endChapter: 1, endVerse: 1, verseCount: 1))
        let list = MyVerseList(title: "synthetic", memo: "", ownerUserId: uid)
        db.insert(list)
        db.insert(MyVerseListItem(listId: list.id, book: "요한복음", chapter: 1, verse: 1, ownerUserId: uid))
        db.insert(PrayerTemplate(ownerUserId: uid, title: "synthetic", bodyText: "synthetic"))
        db.insert(PrayerTopic(owner: uid, title: "synthetic"))
        db.insert(PrayerWritingRecord(ownerUserId: uid, date: Date(), completedAt: Date(), sourceType: "freeformPrayer", titleSnapshot: "synthetic", originalText: "", userText: "synthetic"))
        var entry = PrayerEntry(); entry.body = "synthetic-draft"
        db.insert(try PrayerDraft(entry: entry, owner: uid, recordID: nil))
        db.insert(WritingRecord(ownerUserId: uid, date: Date(), verseId: "요한복음-1-1", book: "요한복음", chapter: 1, verse: 1, originalText: "synthetic", userText: "local-unsynced", completedAt: Date()))
        for prefix in prefixes { UserDefaults.standard.set("synthetic-" + uid, forKey: prefix + uid) }
        try db.save()
    }
    static func check(_ uid: String, count: Int, _ db: ModelContext) throws {
        let c = ModelContext(db.container)
        try require(try c.fetch(FetchDescriptor<WritingRecord>()).filter { $0.ownerUserId == uid }.count == count, "writing disk owner isolation")
        try require(try c.fetch(FetchDescriptor<PrayerDraft>()).filter { $0.owner == uid }.count == count, "draft disk owner isolation")
        try require(try c.fetch(FetchDescriptor<PrayerTopic>()).filter { $0.ownerUserId == uid }.count == count, "topic disk owner isolation")
        try require(try c.fetch(FetchDescriptor<PrayerTemplate>()).filter { $0.ownerUserId == uid && !$0.isDefaultTemplate }.count == count, "template disk owner isolation")
        try require(try c.fetch(FetchDescriptor<PrayerWritingRecord>()).filter { $0.ownerUserId == uid }.count == count, "prayer disk owner isolation")
        try require(try c.fetch(FetchDescriptor<ScriptureWritingPlan>()).filter { $0.ownerUserId == uid }.count == count, "plan disk owner isolation")
        try require(try c.fetch(FetchDescriptor<PlanDayAssignment>()).filter { $0.ownerUserId == uid }.count == count, "plan assignment disk owner isolation")
        try require(try c.fetch(FetchDescriptor<MyVerseList>()).filter { $0.ownerUserId == uid }.count == count, "list disk owner isolation")
        try require(try c.fetch(FetchDescriptor<MyVerseListItem>()).filter { $0.ownerUserId == uid }.count == count, "list item disk owner isolation")
    }
    static func run(_ db: ModelContext) async throws {
        try require(AccountDeletionService.isAvailable && FirebaseApp.app()?.options.projectID == "demo-versegarden-deletion-phase1", "emulator-only configuration")
        let service = AccountDeletionService(), vault = AccountDeletionVault(project: AccountDeletionService.projectID)
        let fs = Firestore.firestore()
        if ProcessInfo.processInfo.environment["VG_DELETION_QA_STAGE"] == "resume" {
            let a = UserDefaults.standard.string(forKey: "qa.a")!, b = UserDefaults.standard.string(forKey: "qa.b")!
            try require(Auth.auth().currentUser?.uid == b, "Firebase Auth Keychain restored B after process restart")
            try require(try vault.load().contains { $0.uid == a }, "receipt restored from Keychain after process restart")
            let saved = try vault.load().first { $0.uid == a }!
            do { _ = try await service.status(saved); throw NSError(domain:"foreign receipt accepted",code:1) }
            catch AccountDeletionError.identity { print("PASS B primary session cannot use anonymous receipt transport") }
            do {
                _ = try await Functions.functions(region:"us-central1").httpsCallable("getAccountDeletionStatus").call(["jobId":saved.requestID,"receiptToken":saved.receiptToken])
                throw NSError(domain:"foreign callable receipt accepted",code:1)
            } catch {
                try require((error as NSError).domain == FunctionsErrorDomain && (error as NSError).code == FunctionsErrorCode.permissionDenied.rawValue,"actual authenticated B callable denied with valid A receipt")
            }
            try await fs.disableNetwork()
            let pending = Task { try await fs.collection("users").document(b).collection("qtRecords").document("pending-after-A").setData(["synthetic": "B-pending"]) }
            try await Task.sleep(for: .milliseconds(250))
            let coordinator = AccountDeletionCoordinator()
            coordinator.restore(context: db)
            await coordinator.refresh(saved)
            try require(coordinator.tickets.first(where: { $0.uid == a })?.completed == false, "B session defers A cleanup")
            try check(a,count:1,db); try check(b,count:1,db)
            try require(Auth.auth().currentUser?.uid == b && AccountDataAccess.isAllowed(b),"B remains usable while A recovery deferred")
            try Auth.auth().signOut()
            for _ in 0..<150 {
                if coordinator.tickets.first(where: { $0.uid == a })?.completed == true { break }
                try await Task.sleep(for: .milliseconds(200))
            }
            try require(coordinator.tickets.first(where: { $0.uid == a })?.completed == true, "server receipt completion recovered without initial acknowledgement")
            try check(a, count: 0, db); try check(b, count: 1, db)
            let c = ModelContext(db.container)
            try require(try c.fetch(FetchDescriptor<WritingRecord>()).contains { $0.ownerUserId.isEmpty }, "unowned legacy record preserved")
            for prefix in prefixes {
                try require(UserDefaults.standard.object(forKey: prefix + a) == nil, "A UserDefaults removed")
                try require(UserDefaults.standard.string(forKey: prefix + b) == "synthetic-" + b, "B UserDefaults preserved")
            }
            try require(Auth.auth().currentUser == nil && AccountDataAccess.isAllowed(b), "anonymous A cleanup did not fence B")
            try require(SharedVerseProvider.currentWidgetData().source != .saved, "signed-out cleanup does not expose A saved widget")
            _ = try await Auth.auth().signIn(withEmail: UserDefaults.standard.string(forKey:"qa.b.email")!,password:password)
            try await fs.enableNetwork(); try await pending.value
            let pendingDoc = try await fs.collection("users").document(b).collection("qtRecords").document("pending-after-A").getDocument(source: .server)
            try require(pendingDoc.exists, "B Firestore pending write survived A cleanup")
            let ticket = coordinator.tickets.first { $0.uid == a }!
            try Auth.auth().signOut()
            let recovered = try await service.status(ticket)
            try require(recovered.state == "completed" && Auth.auth(app: FirebaseApp.app(name: "AccountDeletionReceiptRecovery")!).currentUser == nil, "receipt status uses unauthenticated native Firebase client after deliberate logout, without changing another user")
            try Auth.auth().signOut()
            try require(try await service.status(ticket).state == "completed", "native receipt recovery works with no Firebase Auth user")
            _ = try await Auth.auth().signIn(withEmail: UserDefaults.standard.string(forKey: "qa.b.email")!, password: password)
            coordinator.acknowledge(ticket); await coordinator.refresh(ticket)
            try require(Auth.auth().currentUser?.uid == b, "stale completion after acknowledgement remains B-safe")
            return
        }
        let suffix = UUID().uuidString.lowercased()
        // Backend test setup seeds this synthetic leader; no real account is used.
        _ = try await Auth.auth().signIn(withEmail: "native-policy@example.test", password: password)
        let policyUID = Auth.auth().currentUser!.uid
        let preview = try await service.preflight()
        try require(!preview.isEmpty, "native policy preflight reports hold")
        let held = AccountDeletionCoordinator(); held.restore(context: db)
        await held.begin(password: password)
        try require(held.tickets.isEmpty && AccountDataAccess.isAllowed(policyUID), "known policy hold creates no local write fence")
        let fence = try await fs.collection("accountDeletionFences").document(policyUID).getDocument(source: .server)
        try require(!fence.exists, "known policy hold creates no server write fence")
        try Auth.auth().signOut()
        let b = try await Auth.auth().createUser(withEmail: "native-B-\(suffix)@example.test", password: password).user.uid
        UserDefaults.standard.set(b, forKey: "qa.b"); UserDefaults.standard.set("native-B-\(suffix)@example.test", forKey: "qa.b.email")
        try local(b, db)
        try await fs.collection("users").document(b).collection("qtRecords").document("fixture").setData(["synthetic": "B-server-old"])
        try Auth.auth().signOut()
        let a = try await Auth.auth().createUser(withEmail: "native-A-\(suffix)@example.test", password: password).user.uid
        UserDefaults.standard.set(a, forKey: "qa.a"); try local(a, db)
        db.insert(WritingRecord(ownerUserId: "", date: Date(), verseId: "legacy", book: "요한복음", chapter: 1, verse: 1, originalText: "synthetic", userText: "unowned", completedAt: Date())); try db.save()
        do { try await service.reauthenticate(uid: a, password: "wrong-password"); throw NSError(domain: "wrong password accepted", code: 1) }
        catch AccountDeletionError.reauthentication { print("PASS native incorrect password refused") }
        let cancelled = AccountDeletionCoordinator(); cancelled.restore(context: db)
        let cancelledTask = Task { await cancelled.begin(password: password) }
        cancelledTask.cancel(); await cancelledTask.value
        try require(cancelled.tickets.isEmpty && AccountDataAccess.isAllowed(a), "cancelled reauthentication flow dispatches no deletion request")
        try await service.reauthenticate(uid: a, password: password)
        let ticket = try AccountDeletionTicket.make(uid: a, project: AccountDeletionService.projectID)
        try vault.save(ticket)
        let old = AccountSession(userID: a)
        AccountDataAccess.block(a)
        try require(!old.isCurrent(in: old), "old login generation invalidated while Auth kept for request")
        _ = try await service.request(ticket) // Deliberately discard acknowledgement; no jobID needs saving now.
        do { try await fs.collection("users").document(a).collection("qtRecords").document("late").setData(["stale": true]); throw NSError(domain: "stale write accepted", code: 1) }
        catch { try require((error as NSError).domain != "stale write accepted", "native stale server write denied") }
        try Auth.auth().signOut()
        _ = try await Auth.auth().signIn(withEmail: UserDefaults.standard.string(forKey: "qa.b.email")!, password: password)
        try require(Auth.auth().currentUser?.uid == b, "B login before late A cleanup")
        try db.save()
    }
}
