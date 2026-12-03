import FirebaseAuth
import FirebaseFirestore
import Foundation
import SwiftData

// Existing documents retain their field names and auto-generated remote IDs.
protocol PrayerSyncItem: PersistentModel {
    static var collectionName: String { get }
    var id: UUID { get }
    var ownerUserId: String { get }
    var createdAt: Date { get set }
    var updatedAt: Date { get set }
    var lastSyncedAt: Date? { get set }
    var remoteDocumentId: String? { get set }
    var needsUpload: Bool { get set }
    var pendingDeletion: Bool { get set }
    func fields() throws -> [String: Any]
    static func decode(_ data: [String: Any], id: UUID, owner: String) throws -> Self
    func copyContent(from other: Self)
}

private extension Dictionary where Key == String, Value == Any {
    func required<T>(_ key: String) throws -> T {
        guard let value = self[key] as? T else { throw FirestoreSyncError.invalidSnapshot }
        return value
    }
    func date(_ key: String) throws -> Date {
        let timestamp: Timestamp = try required(key)
        return timestamp.dateValue()
    }
}

extension PrayerTemplate: PrayerSyncItem {
    static var collectionName: String { "prayers" }
    func fields() -> [String: Any] {
        ["title": title, "bodyText": bodyText, "category": category as Any, "isArchived": isArchived]
    }
    static func decode(_ d: [String: Any], id: UUID, owner: String) throws -> PrayerTemplate {
        try PrayerTemplate(id: id, ownerUserId: owner, title: d.required("title"), bodyText: d.required("bodyText"),
                           category: d["category"] as? String, isArchived: d["isArchived"] as? Bool ?? false)
    }
    func copyContent(from other: PrayerTemplate) {
        title = other.title
        bodyText = other.bodyText
        category = other.category
        isArchived = other.isArchived
    }
}

extension PrayerWritingRecord: PrayerSyncItem {
    static var collectionName: String { "prayerWritingRecords" }
    func fields() throws -> [String: Any] {
        var data: [String: Any] = ["sourceType": sourceType, "titleSnapshot": titleSnapshot, "originalText": originalText,
            "userText": userText, "date": Timestamp(date: date), "completedAt": Timestamp(date: completedAt),
            "templateLocalId": templateLocalId?.uuidString as Any, "templateRemoteId": templateRemoteId as Any]
        if let contextData {
            let context = try JSONDecoder().decode(PrayerContext.self, from: contextData)
            data["prayerContext"] = try Firestore.Encoder().encode(context)
        }
        return data
    }
    static func decode(_ d: [String: Any], id: UUID, owner: String) throws -> PrayerWritingRecord {
        let item = try PrayerWritingRecord(id: id, ownerUserId: owner, date: d.date("date"), completedAt: d.date("completedAt"),
            sourceType: d.required("sourceType"), templateLocalId: (d["templateLocalId"] as? String).flatMap(UUID.init),
            templateRemoteId: d["templateRemoteId"] as? String, titleSnapshot: d.required("titleSnapshot"),
            originalText: d.required("originalText"), userText: d.required("userText"))
        if let context = d["prayerContext"] {
            let value = try Firestore.Decoder().decode(PrayerContext.self, from: context)
            item.contextData = try JSONEncoder().encode(value)
        }
        return item
    }
    func copyContent(from other: PrayerWritingRecord) {
        sourceType = other.sourceType
        titleSnapshot = other.titleSnapshot
        originalText = other.originalText
        userText = other.userText
        templateLocalId = other.templateLocalId
        templateRemoteId = other.templateRemoteId
        date = other.date
        completedAt = other.completedAt
        contextData = other.contextData
    }
}

extension PrayerTopic: PrayerSyncItem {
    static var collectionName: String { "prayerTopics" }
    func fields() -> [String: Any] { ["title": title, "note": note, "status": status] }
    static func decode(_ d: [String: Any], id: UUID, owner: String) throws -> PrayerTopic {
        let topic = try PrayerTopic(id: id, owner: owner, title: d.required("title"), note: d["note"] as? String ?? "")
        topic.status = try d.required("status")
        return topic
    }
    func copyContent(from other: PrayerTopic) {
        title = other.title
        note = other.note
        status = other.status
    }
}

struct FirestorePrayerService {
    private func collection(_ name: String, owner: String) throws -> CollectionReference {
        guard !owner.isEmpty, Auth.auth().currentUser?.uid == owner && AccountDataAccess.isAllowed(owner) else { throw FirestoreSyncError.notAuthenticated }
        return Firestore.firestore().collection("users").document(owner).collection(name)
    }

    func documents(_ name: String, owner: String) async throws -> [QueryDocumentSnapshot] {
        let snapshot = try await collection(name, owner: owner).getDocuments(source: .server)
        guard !snapshot.metadata.isFromCache, !snapshot.metadata.hasPendingWrites else { throw FirestoreSyncError.invalidSnapshot }
        return snapshot.documents
    }

    // Transactions prevent a delayed upload from recreating a deleted record or replacing a newer edit.
    func write<T: PrayerSyncItem>(_ item: T, owner: String) async throws -> Bool {
        let key = item.remoteDocumentId ?? item.id.uuidString
        let ref = try collection(T.collectionName, owner: owner).document(key)
        let deleting = item.pendingDeletion
        let updated = item.updatedAt
        let existed = item.remoteDocumentId != nil
        var data = deleting ? ["deleted": true] : try item.fields()
        data["localId"] = item.id.uuidString
        data["ownerUserId"] = owner
        data["remoteId"] = key
        data["createdAt"] = Timestamp(date: item.createdAt)
        data["updatedAt"] = Timestamp(date: updated)
        data["lastSyncedAt"] = FieldValue.serverTimestamp()
        let payload = data
        let result = try await Firestore.firestore().runTransaction { transaction, errorPointer -> Any? in
            do {
                let doc = try transaction.getDocument(ref)
                if !deleting {
                    if existed && !doc.exists { return false }
                    if doc.data()?["deleted"] as? Bool == true { return false }
                    if let time = doc.data()?["updatedAt"] as? Timestamp, time.dateValue() > updated { return false }
                }
                if deleting {
                    transaction.setData(payload, forDocument: ref)
                } else {
                    transaction.setData(payload, forDocument: ref, mergeFields: Array(payload.keys))
                }
                return true
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        return result as? Bool == true
    }
}
