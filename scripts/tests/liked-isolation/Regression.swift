import FirebaseAuth
import Foundation

@MainActor
final class FirestoreLikedVerseService {
    static var reads: [CheckedContinuation<[LikedVerseRecord], Error>] = []
    static var writes: [(String, String, Bool)] = []
    static var holdWrites = false
    static var pendingWrite: CheckedContinuation<Void, Error>?

    func fetchLikedVerses(for userID: String) async throws -> [LikedVerseRecord] {
        try await withCheckedThrowingContinuation { Self.reads.append($0) }
    }

    func like(verseId: String, createdAt: Date, for userID: String) async throws {
        try await write(verseId, for: userID, liked: true)
    }

    func unlike(verseId: String, for userID: String) async throws {
        try await write(verseId, for: userID, liked: false)
    }

    private func write(_ id: String, for uid: String, liked: Bool) async throws {
        Self.writes.append((uid, id, liked))
        if Self.holdWrites {
            try await withCheckedThrowingContinuation { Self.pendingWrite = $0 }
        }
    }
}

@MainActor
struct LikeCheck {
    let defaults: UserDefaults
    let store: LikedVerseStore
    let sync = LikedVerseSyncCoordinator()
    let a = "창세기-1-1"
    let b = "요한복음-1-1"
    let privateA = "누가복음-24-1"
    let edited = LocalBibleVerse(book: "fixture", chapter: 1, verse: 1, testament: "old", text: "")

    init(suite: String) {
        defaults = UserDefaults(suiteName: suite)!
        store = LikedVerseStore(defaults: defaults)
    }

    @discardableResult
    func select(_ uid: String?) -> AccountSession? {
        Auth.auth().currentUser = uid.map(User.init)
        let session = uid.map(AccountSession.init)
        store.setSession(session)
        sync.sessionChanged()
        return session
    }

    func record(_ id: String) -> LikedVerseRecord { LikedVerseRecord(verseId: id, createdAt: Date()) }

    func checkB() throws {
        precondition(store.likedVerseIds == [b])
        let bytes = defaults.data(forKey: "likedVerseIds_B")!
        let disk = try JSONDecoder().decode([LikedVerseRecord].self, from: bytes)
        precondition(disk.map(\.verseId) == [b])
    }

    func startRead() async -> Task<Void, Never> {
        let count = FirestoreLikedVerseService.reads.count
        let session = store.session!
        let task = Task { await sync.syncForAuthenticatedUser(session: session, store: store) }
        await wait { FirestoreLikedVerseService.reads.count > count }
        return task
    }

    private func wait(for condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            precondition(ContinuousClock.now < deadline, "Fixture transport was never reached")
            await Task.yield()
        }
    }

    func exercise() async throws {
        let legacy = try JSONEncoder().encode(["unowned"])
        defaults.set(legacy, forKey: "likedVerseIds")
        defaults.set(try JSONEncoder().encode([a]), forKey: "likedVerseIds_A")
        defaults.set(try JSONEncoder().encode([record(b)]), forKey: "likedVerseIds_B")
        let old = select("A")!
        let slow = await startRead()
        await sync.syncForAuthenticatedUser(session: old, store: store)
        precondition(FirestoreLikedVerseService.reads.count == 1)
        // Firebase changes before the auth publisher switches local stores.
        Auth.auth().currentUser = User("B")
        precondition(!store.replaceLikedVerseRecordsFromSync([record(privateA)], session: old))
        select("B")
        let bRead = await startRead()
        FirestoreLikedVerseService.reads[0].resume(returning: [record(privateA)])
        await slow.value
        precondition(sync.isSyncing)
        // B also likes this ID, so the current value alone cannot reject a queued A write.
        await sync.syncChange(record(b), isLiked: true, session: old, store: store)
        precondition(FirestoreLikedVerseService.writes.isEmpty)
        try checkB()
        select("A")
        let olderA = await startRead()
        select(nil)
        precondition(store.likedVerseIds.isEmpty)
        let fresh = select("A")!
        let newerA = await startRead()
        FirestoreLikedVerseService.reads[3].resume(returning: [record(privateA)])
        await newerA.value
        FirestoreLikedVerseService.reads[2].resume(returning: [record("expired")])
        FirestoreLikedVerseService.reads[1].resume(throwing: URLError(.networkConnectionLost))
        await olderA.value
        await bRead.value
        precondition(Set(store.likedVerseIds) == [a, privateA] && sync.errorMessage == nil)

        let offline = await startRead()
        FirestoreLikedVerseService.reads[4].resume(throwing: URLError(.notConnectedToInternet))
        await offline.value
        precondition(sync.errorMessage != nil && store.isLiked(verseId: a))
        var change: (LikedVerseRecord, Bool, AccountSession)?
        store.onLikeChanged = { change = ($0, $1, $2) }
        store.toggleLike(edited)
        precondition(change?.2 == fresh && change?.1 == true)
        let addition = change!.0
        FirestoreLikedVerseService.holdWrites = true
        let failedLike = Task { await sync.syncChange(addition, isLiked: true, session: fresh, store: store) }
        await wait { FirestoreLikedVerseService.pendingWrite != nil }
        FirestoreLikedVerseService.pendingWrite!.resume(throwing: URLError(.networkConnectionLost))
        await failedLike.value
        precondition(sync.errorMessage == "말씀 저장 상태를 동기화하지 못했습니다." && store.isLiked(verseId: edited.id))
        FirestoreLikedVerseService.pendingWrite = nil
        FirestoreLikedVerseService.holdWrites = false
        await sync.syncChange(addition, isLiked: true, session: fresh, store: store)
        store.toggleLike(edited)
        precondition(change?.1 == false && store.pendingRemovals[edited.id] != nil)
        FirestoreLikedVerseService.holdWrites = true
        let removal = change!.0
        let delayed = Task { await sync.syncChange(removal, isLiked: false, session: fresh, store: store) }
        await wait { FirestoreLikedVerseService.pendingWrite != nil }
        select("B")
        FirestoreLikedVerseService.pendingWrite!.resume(throwing: URLError(.networkConnectionLost))
        await delayed.value
        precondition(sync.errorMessage == nil)
        try checkB()
        FirestoreLikedVerseService.holdWrites = false
        select("A")
        precondition(store.pendingRemovals[edited.id] != nil)
        let retry = await startRead()
        FirestoreLikedVerseService.reads[5].resume(returning: [record(edited.id), record(a), record(privateA)])
        await retry.value
        precondition(store.pendingRemovals.isEmpty && !store.isLiked(verseId: edited.id))
        precondition(FirestoreLikedVerseService.writes.last!.2 == false)
        precondition(FirestoreLikedVerseService.writes.allSatisfy { $0.0 == "A" })
        select("B")
        try checkB()
        precondition(defaults.data(forKey: "likedVerseIds") == legacy)
        precondition(defaults.synchronize())
    }

    func reopen() throws {
        precondition(store.likedVerseIds.isEmpty)
        select("B")
        try checkB()
        select("A")
        precondition(Set(store.likedVerseIds) == [a, privateA])
        select("B")
        try checkB()
    }
}

#if os(macOS)
@main struct LikeRegression {
    @MainActor static func main() async throws {
        let suite = CommandLine.arguments[1]
        let check = LikeCheck(suite: suite)
        if CommandLine.arguments[2] == "exercise" { try await check.exercise() }
        else {
            try check.reopen()
            check.defaults.removePersistentDomain(forName: suite)
        }
        print("PASS liked verses " + CommandLine.arguments[2])
    }
}
#endif
