import Combine
import FirebaseAuth
import Foundation

@MainActor
final class LikedVerseSyncCoordinator: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published var errorMessage: String?

    private let service = FirestoreLikedVerseService()
    private var syncingSession: AccountSession?

    func sessionChanged() {
        syncingSession = nil
        isSyncing = false
        errorMessage = nil
    }

    func syncForAuthenticatedUser(session: AccountSession, store: LikedVerseStore) async {
        guard session.isCurrent(in: store.session), !Task.isCancelled, syncingSession != session else { return }
        syncingSession = session
        isSyncing = true
        errorMessage = nil
        defer {
            if syncingSession == session {
                syncingSession = nil
                isSyncing = false
            }
        }

        do {
            let initialIDs = Set(store.likedVerseIds).union(store.pendingRemovals.keys)
            let remote = try await service.fetchLikedVerses(for: session.userID)
            guard session.isCurrent(in: store.session), !Task.isCancelled else { return }
            let local = store.likedVerseRecords
            let removedDuringFetch = initialIDs.subtracting(store.likedVerseIds)
            let merged = merge(localRecords: local, remoteRecords: remote.filter { !removedDuringFetch.contains($0.verseId) })
            guard store.replaceLikedVerseRecordsFromSync(merged, session: session) else { return }
            let remoteIDs = Set(remote.map(\.verseId))
            for record in local where !remoteIDs.contains(record.verseId) {
                guard session.isCurrent(in: store.session), !Task.isCancelled else { return }
                if store.isLiked(verseId: record.verseId) {
                    try await service.like(verseId: record.verseId, createdAt: record.createdAt, for: session.userID)
                }
            }
            for (id, token) in store.pendingRemovals {
                guard session.isCurrent(in: store.session), !Task.isCancelled else { return }
                if store.pendingRemovals[id] == token {
                    try await service.unlike(verseId: id, for: session.userID)
                    store.acknowledgeRemoval(id, token: token, session: session)
                }
            }
        } catch {
            guard session.isCurrent(in: store.session), !Task.isCancelled else { return }
            errorMessage = "저장한 말씀 동기화에 실패했습니다."
        }
    }

    func syncChange(_ record: LikedVerseRecord, isLiked: Bool, session: AccountSession, store: LikedVerseStore) async {
        guard session.isCurrent(in: store.session), !Task.isCancelled,
              store.isLiked(verseId: record.verseId) == isLiked else { return }
        do {
            if isLiked {
                try await service.like(verseId: record.verseId, createdAt: record.createdAt, for: session.userID)
            } else if let token = store.pendingRemovals[record.verseId] {
                try await service.unlike(verseId: record.verseId, for: session.userID)
                store.acknowledgeRemoval(record.verseId, token: token, session: session)
            }
        } catch {
            guard session.isCurrent(in: store.session), !Task.isCancelled else { return }
            errorMessage = "말씀 저장 상태를 동기화하지 못했습니다."
        }
    }

    private func merge(localRecords: [LikedVerseRecord], remoteRecords: [LikedVerseRecord]) -> [LikedVerseRecord] {
        var merged: [LikedVerseRecord] = []

        for record in localRecords + remoteRecords {
            let trimmed = record.verseId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if let index = merged.firstIndex(where: { $0.verseId == trimmed }) {
                if record.createdAt < merged[index].createdAt {
                    merged[index] = LikedVerseRecord(verseId: trimmed, createdAt: record.createdAt)
                }
            } else {
                merged.append(LikedVerseRecord(verseId: trimmed, createdAt: record.createdAt))
            }
        }

        return merged
    }
}
