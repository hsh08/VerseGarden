import Combine
import Foundation

@MainActor
final class QTRecordSyncCoordinator: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published var errorMessage: String?

    private let service = FirestoreQTRecordService()
    private var syncingSession: QTStore.Session?

    func syncForAuthenticatedUser(userID: String?, store: QTStore) async {
        guard let session = store.session, session.userID == userID,
              store.isCurrent(session), !Task.isCancelled, syncingSession != session else { return }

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
            let remoteRecords = try await service.fetchRecords(for: session.userID)
            guard store.isCurrent(session), !Task.isCancelled else { return }
            guard store.mergeRecordsFromSync(remoteRecords, session: session) else {
                if store.isCurrent(session) { errorMessage = "QT 기록을 기기에 저장하지 못했습니다." }
                return
            }

            for record in store.records {
                guard store.isCurrent(session), !Task.isCancelled else { return }
                try await service.upsert(record, for: session.userID)
            }
        } catch {
            guard store.isCurrent(session), !Task.isCancelled else { return }
            errorMessage = "QT 기록 동기화에 실패했습니다."
        }
    }

    func uploadRecord(_ record: QTRecord, session: QTStore.Session, store: QTStore) async {
        guard store.isCurrent(session), !Task.isCancelled else { return }
        do {
            try await service.upsert(record, for: session.userID)
        } catch {
            guard store.isCurrent(session), !Task.isCancelled else { return }
            errorMessage = "QT 기록을 동기화하지 못했습니다."
        }
    }
}
