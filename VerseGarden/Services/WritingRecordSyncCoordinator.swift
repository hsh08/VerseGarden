import Combine
import FirebaseAuth
import SwiftData
import SwiftUI

@MainActor
final class WritingRecordSyncCoordinator: ObservableObject {
    @Published private(set) var isSyncing = false

    weak var garden: GardenActivityStore?
    private var retryOwners = Set<String>()
    private let service = FirestoreWritingRecordService()
    private var activeUserId: String?
    private var syncingOwners = Set<String>()
    private var inFlightRecordUploads = Set<UUID>()

    func syncForAuthenticatedUser(userID: String?, modelContext: ModelContext) async {
        guard let userID, !userID.isEmpty else {
            return
        }

        guard let userID = validatedCurrentUserID(for: userID) else {
            stopSync()
            return
        }

        guard syncingOwners.insert(userID).inserted else { retryOwners.insert(userID); return }

        activeUserId = userID
        isSyncing = true
        defer {
            syncingOwners.remove(userID)
            isSyncing = !syncingOwners.isEmpty
            if retryOwners.remove(userID) != nil {
                Task { await self.syncForAuthenticatedUser(userID: userID, modelContext: modelContext) }
            }
        }

        do {
            try assignLegacyRecords(to: userID, modelContext: modelContext)
            let remoteRecords: [WritingRecord] = try await service.fetchRecords(for: userID)
            guard validatedCurrentUserID(for: userID) != nil else { return }
            try reconcile(remoteRecords: remoteRecords, userID: userID, modelContext: modelContext)
            let fetchedIDs = Set(remoteRecords.compactMap(\.remoteDocumentId))
            let local = try fetchAllRecords(modelContext: modelContext).filter { $0.ownerUserId == userID }
            for record in local where !record.pendingDeletion {
                guard let key = record.remoteDocumentId, !fetchedIDs.contains(key) else { continue }
                guard try await service.confirmMissing(key, owner: userID) else { continue }
                guard validatedCurrentUserID(for: userID) != nil else { return }
                if !record.pendingDeletion && record.remoteDocumentId == key {
                    modelContext.delete(record)
                    try modelContext.save()
                }
            }
            let pending = try fetchAllRecords(modelContext: modelContext).filter { $0.ownerUserId == userID && $0.pendingDeletion }
            for record in pending where !inFlightRecordUploads.contains(record.id) {
                let key = remoteRecords.first { $0.id == record.id }?.remoteDocumentId ?? record.remoteDocumentId
                if let key { try await service.deleteRecord(recordId: key, localID: record.id, for: userID) }
                guard validatedCurrentUserID(for: userID) != nil else { return }
                modelContext.delete(record)
                try modelContext.save()
            }
            try await uploadPendingRecords(for: userID, modelContext: modelContext)
        } catch {}
    }

    func uploadRecordIfNeeded(localRecordID: UUID, userID: String?, modelContext: ModelContext) async {
        guard let userID = validatedCurrentUserID(for: userID) else { return }
        guard activeUserId == userID else { return }
        guard !inFlightRecordUploads.contains(localRecordID) else { return }

        do {
            guard let record = try fetchAllRecords(modelContext: modelContext).first(where: { $0.id == localRecordID }) else {
                return
            }
            guard !record.pendingDeletion, record.ownerUserId == userID, record.remoteDocumentId == nil else { return }
            try await upload(record: record, userID: userID, modelContext: modelContext)
        } catch {}
    }

    func updateRecordIfNeeded(localRecordID: UUID, userID: String?, modelContext: ModelContext) async {
        guard let userID = validatedCurrentUserID(for: userID) else { return }
        guard activeUserId == userID else { return }

        do {
            guard let record = try fetchAllRecords(modelContext: modelContext).first(where: { $0.id == localRecordID }) else {
                return
            }
            guard !record.pendingDeletion, record.ownerUserId == userID, record.remoteDocumentId != nil else { return }
            try await service.updateRecord(record, for: userID)
            record.lastSyncedAt = Date()
            try modelContext.save()
        } catch {}
    }

    @discardableResult
    func remove(_ record: WritingRecord, owner: String?, context: ModelContext) -> Bool {
        guard let owner = validatedCurrentUserID(for: owner), record.ownerUserId == owner else { return false }
        record.pendingDeletion = true
        do { try context.save() } catch { context.rollback(); return false }
        garden?.removeMirror(type: .scriptureCopy, id: record.id, owner: owner)
        Task { await syncForAuthenticatedUser(userID: owner, modelContext: context) }
        return true
    }

    func stopSync() {
        activeUserId = nil
        isSyncing = false
        retryOwners.removeAll()
    }

    private func validatedCurrentUserID(for userID: String?) -> String? {
        guard let currentUID = Auth.auth().currentUser?.uid,
              let userID,
              !userID.isEmpty,
              currentUID == userID else {
            return nil
        }

        return userID
    }

    private func assignLegacyRecords(to userID: String, modelContext: ModelContext) throws {
        let records = try fetchAllRecords(modelContext: modelContext)
        let legacyRecords = records.filter { $0.ownerUserId.isEmpty }

        guard !legacyRecords.isEmpty else { return }

        for record in legacyRecords {
            record.ownerUserId = userID
        }

        try modelContext.save()
    }

    private func reconcile(
        remoteRecords: [WritingRecord],
        userID: String,
        modelContext: ModelContext
    ) throws {
        let localRecords = try fetchAllRecords(modelContext: modelContext).filter { $0.ownerUserId == userID }
        var localByRemoteDocumentId: [String: WritingRecord] = [:]
        var localByDuplicateKey: [String: WritingRecord] = [:]

        for record in localRecords {
            if let remoteDocumentId = record.remoteDocumentId {
                localByRemoteDocumentId[remoteDocumentId] = record
            }
            localByDuplicateKey[duplicateKey(for: record)] = record
        }

        var didChange = false

        for remoteRecord in remoteRecords {
            guard let remoteDocumentID = remoteRecord.remoteDocumentId else { continue }

            if localRecords.contains(where: { $0.pendingDeletion && $0.id == remoteRecord.id }) { continue }
            if let existing = localByRemoteDocumentId[remoteDocumentID] {
                if existing.lastSyncedAt == nil {
                    existing.lastSyncedAt = Date()
                    didChange = true
                }
                continue
            }

            let remoteKey = duplicateKey(for: remoteRecord)
            if let matchingLocal = localByDuplicateKey[remoteKey] {
                if matchingLocal.remoteDocumentId == nil {
                    matchingLocal.remoteDocumentId = remoteDocumentID
                    matchingLocal.lastSyncedAt = Date()
                    didChange = true
                }
                continue
            }

            let newRecord = WritingRecord(
                id: remoteRecord.id,
                ownerUserId: userID,
                remoteDocumentId: remoteDocumentID,
                lastSyncedAt: Date(),
                date: remoteRecord.date,
                verseId: remoteRecord.verseId,
                book: remoteRecord.book,
                chapter: remoteRecord.chapter,
                verse: remoteRecord.verse,
                originalText: remoteRecord.originalText,
                userText: remoteRecord.userText,
                completedAt: remoteRecord.completedAt,
                sourceType: remoteRecord.sourceType,
                planId: remoteRecord.planId,
                assignmentId: remoteRecord.assignmentId,
                planDayIndex: remoteRecord.planDayIndex
            )
            modelContext.insert(newRecord)
            localByRemoteDocumentId[remoteDocumentID] = newRecord
            localByDuplicateKey[remoteKey] = newRecord
            didChange = true
        }

        if didChange {
            try modelContext.save()
        }
    }

    private func uploadPendingRecords(for userID: String, modelContext: ModelContext) async throws {
        let pendingRecords = try fetchAllRecords(modelContext: modelContext).filter {
            $0.ownerUserId == userID && !$0.pendingDeletion && $0.remoteDocumentId == nil && !inFlightRecordUploads.contains($0.id)
        }

        for record in pendingRecords {
            try await upload(record: record, userID: userID, modelContext: modelContext)
        }
    }

    private func upload(record: WritingRecord, userID: String, modelContext: ModelContext) async throws {
        guard !record.pendingDeletion, record.remoteDocumentId == nil else { return }
        guard !inFlightRecordUploads.contains(record.id) else { return }

        inFlightRecordUploads.insert(record.id)
        defer { inFlightRecordUploads.remove(record.id) }

        let remoteDocumentId = try await service.createRecord(from: record, for: userID)
        record.remoteDocumentId = remoteDocumentId
        if record.pendingDeletion { Task { await syncForAuthenticatedUser(userID: userID, modelContext: modelContext) } }
        record.lastSyncedAt = Date()
        try modelContext.save()
    }

    private func fetchAllRecords(modelContext: ModelContext) throws -> [WritingRecord] {
        try modelContext.fetch(FetchDescriptor<WritingRecord>())
    }

    private func duplicateKey(for record: WritingRecord) -> String {
        if record.sourceType == WritingSourceType.plan.rawValue,
           let planId = record.planId,
           let assignmentId = record.assignmentId {
            return "\(record.ownerUserId)|plan|\(planId)|\(assignmentId)|\(record.verseId)"
        }
        return "\(record.ownerUserId)|\(record.book)|\(record.chapter)|\(record.verse)|\(record.completedAt.timeIntervalSince1970)|\(record.sourceType ?? "")"
    }
}

extension Array where Element == WritingRecord {
    func records(for userID: String?) -> [WritingRecord] {
        guard let userID, !userID.isEmpty else { return [] }
        return filter { $0.ownerUserId == userID && !$0.pendingDeletion }
    }
}
