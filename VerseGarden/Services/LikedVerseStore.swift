import Combine
import Foundation

@MainActor
final class LikedVerseStore: ObservableObject {
    @Published private(set) var likedVerseRecords: [LikedVerseRecord] = []
    @Published private(set) var session: AccountSession?
    var onLikeChanged: ((LikedVerseRecord, Bool, AccountSession) -> Void)?
    private(set) var pendingRemovals: [String: UUID] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var likedVerseIds: [String] {
        likedVerseRecords.map(\.verseId)
    }

    var likedCount: Int {
        likedVerseRecords.count
    }

    func setSession(_ next: AccountSession?) {
        guard next != session else { return }
        likedVerseRecords = []
        pendingRemovals = [:]
        session = next
        guard let next, next.isCurrent(in: session) else { return }
        for id in defaults.stringArray(forKey: removalKey(next)) ?? [] { pendingRemovals[id] = UUID() }
        loadLikedVerseIds(for: next)
    }

    func isLiked(verseId: String) -> Bool {
        likedVerseRecords.contains { $0.verseId == verseId }
    }

    func isLiked(_ verse: LocalBibleVerse) -> Bool {
        isLiked(verseId: verse.id)
    }

    func isLiked(_ verse: BibleVerse) -> Bool {
        isLiked(verseId: verse.id)
    }

    func toggleLike(_ verse: LocalBibleVerse) {
        isLiked(verse) ? unlike(verse) : like(verse)
    }

    func toggleLike(_ verse: BibleVerse) {
        isLiked(verse) ? unlike(verse) : like(verse)
    }

    func like(_ verse: LocalBibleVerse) {
        like(verseId: verse.id)
    }

    func like(_ verse: BibleVerse) {
        like(verseId: verse.id)
    }

    func unlike(_ verse: LocalBibleVerse) {
        unlike(verseId: verse.id)
    }

    func unlike(_ verse: BibleVerse) {
        unlike(verseId: verse.id)
    }

    func getLikedVerseIds() -> [String] {
        likedVerseIds
    }

    func getLikedVerseRecords() -> [LikedVerseRecord] {
        likedVerseRecords
    }

    func likedRecord(verseId: String) -> LikedVerseRecord? {
        likedVerseRecords.first { $0.verseId == verseId }
    }

    @discardableResult
    func replaceLikedVerseRecordsFromSync(_ records: [LikedVerseRecord], session: AccountSession) -> Bool {
        guard session.isCurrent(in: self.session) else { return false }
        return persist(uniqueRecords(records).filter { pendingRemovals[$0.verseId] == nil }, for: session)
    }

    private func like(verseId: String) {
        guard let session, session.isCurrent(in: self.session), !isLiked(verseId: verseId) else { return }
        let record = LikedVerseRecord(verseId: verseId, createdAt: Date())
        guard persist([record] + likedVerseRecords, for: session) else { return }
        if let removal = pendingRemovals[verseId] {
            acknowledgeRemoval(verseId, token: removal, session: session)
        }
        onLikeChanged?(record, true, session)
    }

    private func unlike(verseId: String) {
        guard let session, session.isCurrent(in: self.session),
              let record = likedRecord(verseId: verseId) else { return }
        pendingRemovals[verseId] = UUID()
        defaults.set(Array(pendingRemovals.keys), forKey: removalKey(session))
        guard persist(likedVerseRecords.filter { $0.verseId != verseId }, for: session) else { return }
        onLikeChanged?(record, false, session)
    }

    func acknowledgeRemoval(_ verseId: String, token: UUID, session: AccountSession) {
        guard session.isCurrent(in: self.session), pendingRemovals[verseId] == token else { return }
        pendingRemovals.removeValue(forKey: verseId)
        defaults.set(Array(pendingRemovals.keys), forKey: removalKey(session))
    }

    private func loadLikedVerseIds(for session: AccountSession) {
        guard let data = defaults.data(forKey: storageKey(session)) else { return }
        if let records = try? JSONDecoder().decode([LikedVerseRecord].self, from: data) {
            likedVerseRecords = uniqueRecords(records).filter { pendingRemovals[$0.verseId] == nil }
        } else if let ids = try? JSONDecoder().decode([String].self, from: data) {
            let records = ids.map { LikedVerseRecord(verseId: $0, createdAt: Date()) }
            replaceLikedVerseRecordsFromSync(records, session: session)
        }
    }

    private func uniqueRecords(_ records: [LikedVerseRecord]) -> [LikedVerseRecord] {
        records.reduce(into: [LikedVerseRecord]()) { result, record in
            let trimmed = record.verseId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !result.contains(where: { $0.verseId == trimmed }) else {
                return
            }
            result.append(LikedVerseRecord(verseId: trimmed, createdAt: record.createdAt))
        }
    }

    private func persist(_ records: [LikedVerseRecord], for session: AccountSession) -> Bool {
        guard let data = try? JSONEncoder().encode(records), session.isCurrent(in: self.session) else { return false }
        defaults.set(data, forKey: storageKey(session))
        likedVerseRecords = records
        return true
    }

    private func storageKey(_ session: AccountSession) -> String { "likedVerseIds_\(session.userID)" }
    private func removalKey(_ session: AccountSession) -> String { "likedVersePendingRemovals_\(session.userID)" }
}
