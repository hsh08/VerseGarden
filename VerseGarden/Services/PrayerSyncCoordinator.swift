import Combine
import FirebaseAuth
import FirebaseFirestore
import SwiftData

@MainActor
final class PrayerSyncCoordinator: ObservableObject {
    @Published private(set) var isSyncing = false

    private let service = FirestorePrayerService()
    @Published var notice: String?
    weak var garden: GardenActivityStore?
    private var syncing = Set<String>()
    private var repeatSync = Set<String>()

    func seedDefaultTemplatesIfNeeded(modelContext: ModelContext) {
        let seeds = DefaultPrayerLibrary.load()
        guard let existing = try? modelContext.fetch(FetchDescriptor<PrayerTemplate>()) else {
            notice = "기도 가이드를 불러오지 못했어요."
            return
        }

        var didChange = false
        for seed in seeds {
            if let template = existing.first(where: { $0.defaultTemplateID == seed.id }) {
                if template.title != seed.title || template.bodyText != seed.bodyText || template.category != seed.category || !template.isDefaultTemplate {
                    template.title = seed.title
                    template.bodyText = seed.bodyText
                    template.category = seed.category
                    template.isDefaultTemplate = true
                    template.ownerUserId = ""
                    template.updatedAt = Date()
                    didChange = true
                }
            } else {
                modelContext.insert(
                    PrayerTemplate(
                        ownerUserId: "",
                        title: seed.title,
                        bodyText: seed.bodyText,
                        category: seed.category,
                        isDefaultTemplate: true,
                        defaultTemplateID: seed.id
                    )
                )
                didChange = true
            }
        }

        if didChange {
            do { try modelContext.save() } catch { notice = "기도 가이드를 저장하지 못했어요." }
        }
    }

    func syncForAuthenticatedUser(userID: String?, modelContext: ModelContext) async {
        guard let uid = userID, Auth.auth().currentUser?.uid == uid && AccountDataAccess.isAllowed(uid) else { return }
        guard syncing.insert(uid).inserted else { repeatSync.insert(uid); return }
        isSyncing = true
        defer {
            syncing.remove(uid)
            isSyncing = !syncing.isEmpty
        }
        repeat {
            repeatSync.remove(uid)
            var failed = false
            do { try await sync(PrayerTemplate.self, uid, modelContext) } catch { failed = true }
            do { try await sync(PrayerWritingRecord.self, uid, modelContext) } catch { failed = true }
            do { try await sync(PrayerTopic.self, uid, modelContext) } catch { failed = true }
            guard Auth.auth().currentUser?.uid == uid && AccountDataAccess.isAllowed(uid) else { return }
            notice = failed ? "기기에 저장된 변경 사항이 있어요. 연결 후 다시 동기화해 주세요." : nil
        } while repeatSync.contains(uid)
    }

    func stopSync() { notice = nil }

    func schedule(_ uid: String, _ context: ModelContext) {
        Task { await syncForAuthenticatedUser(userID: uid, modelContext: context) }
    }

    private func sync<T: PrayerSyncItem>(_ type: T.Type, _ uid: String, _ context: ModelContext) async throws {
        let documents = try await service.documents(T.collectionName, owner: uid)
        guard Auth.auth().currentUser?.uid == uid && AccountDataAccess.isAllowed(uid) else { return }
        let all = try context.fetch(FetchDescriptor<T>())
        let foreignIDs = Set(all.filter { $0.ownerUserId != uid }.map(\.id))
        let local = all.filter { $0.ownerUserId == uid }
        var byRemote = [String: T]()
        var byID = [UUID: T]()
        for item in local {
            byID[item.id] = item
            if let key = item.remoteDocumentId { byRemote[key] = item }
        }
        // Absence is never a deletion. Only an explicit tombstone may remove a local copy.
        let ids = documents.compactMap { ($0.data()["localId"] as? String).flatMap(UUID.init) }
        let ambiguousIDs = Set(Dictionary(grouping: ids, by: { $0 }).filter { $0.value.count > 1 }.keys)
        var invalidDocuments = Set<String>()
        for doc in documents {
            let data = doc.data()
            guard data["ownerUserId"] as? String == uid || data["ownerUserId"] == nil else { continue }
            let remoteID = (data["localId"] as? String).flatMap(UUID.init)
            if let remoteID, ambiguousIDs.contains(remoteID) {
                invalidDocuments.insert(doc.documentID)
                continue
            }
            let existing = byRemote[doc.documentID] ?? remoteID.flatMap { byID[$0] }
            if data["deleted"] as? Bool == true {
                if T.collectionName == PrayerWritingRecord.collectionName, let id = existing?.id ?? remoteID {
                    try discardEditingDrafts(for: id, owner: uid, context: context)
                    garden?.removeMirror(type: .prayer, id: id, owner: uid)
                }
                if let existing { context.delete(existing) }
                continue
            }
            guard let created = data["createdAt"] as? Timestamp, let updated = data["updatedAt"] as? Timestamp else {
                invalidDocuments.insert(doc.documentID)
                continue
            }
            let id = existing?.id ?? remoteID ?? UUID()
            guard let incoming = try? T.decode(data, id: id, owner: uid) else { invalidDocuments.insert(doc.documentID); continue }
            if existing == nil, foreignIDs.contains(id) {
                invalidDocuments.insert(doc.documentID)
                continue
            }
            if let existing {
                existing.remoteDocumentId = doc.documentID
                // V1 did not have a dirty bit. Recover local edits made after its last successful sync.
                if let synced = existing.lastSyncedAt, existing.updatedAt > synced,
                   existing.updatedAt > updated.dateValue() { existing.needsUpload = true }
                if existing.pendingDeletion || (existing.needsUpload && existing.updatedAt >= updated.dateValue()) { continue }
            }
            let item = existing ?? incoming
            if existing == nil { context.insert(item) } else { item.copyContent(from: incoming) }
            item.createdAt = created.dateValue()
            item.updatedAt = updated.dateValue()
            item.remoteDocumentId = doc.documentID
            item.lastSyncedAt = Date()
            item.needsUpload = false
        }
        try context.save()
        for item in try context.fetch(FetchDescriptor<T>()) where item.ownerUserId == uid {
            guard Auth.auth().currentUser?.uid == uid && AccountDataAccess.isAllowed(uid) else { return }
            guard !ambiguousIDs.contains(item.id), !invalidDocuments.contains(item.remoteDocumentId ?? item.id.uuidString) else { continue }
            guard item.needsUpload || item.remoteDocumentId == nil || item.pendingDeletion else { continue }
            let revision = item.updatedAt
            let deletion = item.pendingDeletion
            let accepted = try await service.write(item, owner: uid)
            guard Auth.auth().currentUser?.uid == uid && AccountDataAccess.isAllowed(uid) else { return }
            guard accepted else { throw FirestoreSyncError.invalidSnapshot }
            guard item.updatedAt == revision, item.pendingDeletion == deletion else {
                repeatSync.insert(uid)
                continue
            }
            if deletion { context.delete(item) }
            else {
                item.remoteDocumentId = item.remoteDocumentId ?? item.id.uuidString
                item.lastSyncedAt = Date()
                item.needsUpload = false
            }
            try context.save()
        }
        if !invalidDocuments.isEmpty { throw FirestoreSyncError.invalidSnapshot }
    }

    private func discardEditingDrafts(for id: UUID, owner: String, context: ModelContext) throws {
        let drafts = try context.fetch(FetchDescriptor<PrayerDraft>(predicate: #Predicate {
            $0.recordID == id && $0.owner == owner
        }))
        for draft in drafts { context.delete(draft) }
    }

    @discardableResult
    func remove<T: PrayerSyncItem>(_ item: T, owner: String?, context: ModelContext) -> Bool {
        guard let owner, Auth.auth().currentUser?.uid == owner && AccountDataAccess.isAllowed(owner), item.ownerUserId == owner else { return false }
        item.pendingDeletion = true
        do {
            if item is PrayerWritingRecord { try discardEditingDrafts(for: item.id, owner: owner, context: context) }
            try context.save()
            if item is PrayerWritingRecord { garden?.removeMirror(type: .prayer, id: item.id, owner: owner) }
            schedule(owner, context)
            return true
        } catch {
            context.rollback()
            notice = "삭제하지 못했어요. 다시 시도해 주세요."
            return false
        }
    }
}
