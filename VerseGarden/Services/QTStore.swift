import Combine
import Foundation

@MainActor
final class QTStore: ObservableObject {
    typealias Session = AccountSession

    @Published private(set) var session: Session?
    @Published private(set) var records: [QTRecord] = []
    var onRecordChanged: ((QTRecord, Session) -> Void)?

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let baseStorageKey = "versegarden_qt_records"

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    func setActiveUserID(_ userID: String?) {
        guard session?.userID != userID else { return }
        records = []
        session = userID.flatMap { $0.isEmpty ? nil : Session(userID: $0) }
        if let session, isCurrent(session) { loadRecords(for: session) }
    }

    func isCurrent(_ expected: Session) -> Bool {
        expected.isCurrent(in: session)
    }

    func record(on date: Date = Date()) -> QTRecord? {
        let dateKey = QTRecord.dateKey(for: date, calendar: calendar)
        return record(dateKey: dateKey)
    }

    func record(dateKey: String) -> QTRecord? {
        return records.first { $0.dateKey == dateKey }
    }

    func record(id: String) -> QTRecord? {
        records.first { $0.id == id }
    }

    func record(for content: QTContent, session: Session) -> QTRecord? {
        guard isCurrent(session) else { return nil }
        let dateKey = content.contentDateKey ?? content.id
        if let existing = record(dateKey: dateKey) {
            guard shouldRefresh(existing, with: content) else {
                return existing
            }

            let refreshedRecord = refreshed(existing, with: content)
            return upsert(refreshedRecord, session: session) ? refreshedRecord : nil
        }

        let newRecord = QTRecord(content: content, calendar: calendar)
        return persist([newRecord] + records, for: session) ? newRecord : nil
    }

    func isCompleted(on date: Date = Date()) -> Bool {
        record(on: date)?.isCompleted == true
    }

    func isCompleted(dateKey: String) -> Bool {
        record(dateKey: dateKey)?.isCompleted == true
    }

    func hasDraft(on date: Date = Date()) -> Bool {
        guard let record = record(on: date) else { return false }
        return record.hasDraft && !record.isCompleted
    }

    func hasDraft(dateKey: String) -> Bool {
        guard let record = record(dateKey: dateKey) else { return false }
        return record.hasDraft && !record.isCompleted
    }

    @discardableResult
    func saveDraft(
        for content: QTContent,
        reflectionAnswer: String,
        applicationText: String,
        prayerText: String,
        session: Session
    ) -> QTRecord? {
        guard var record = self.record(for: content, session: session) else { return nil }
        record.reflectionAnswer = reflectionAnswer
        record.applicationText = applicationText
        record.prayerText = prayerText
        record.updatedAt = Date()
        return upsert(record, session: session) ? record : nil
    }

    @discardableResult
    func complete(
        content: QTContent,
        reflectionAnswer: String,
        applicationText: String,
        prayerText: String,
        session: Session
    ) -> QTRecord? {
        guard var record = saveDraft(
            for: content,
            reflectionAnswer: reflectionAnswer,
            applicationText: applicationText,
            prayerText: prayerText,
            session: session
        ) else { return nil }

        if record.completedAt == nil {
            record.completedAt = Date()
        }
        record.updatedAt = Date()
        return upsert(record, session: session) ? record : nil
    }

    @discardableResult
    func mergeRecordsFromSync(_ remoteRecords: [QTRecord], session: Session) -> Bool {
        guard isCurrent(session) else { return false }

        var recordsById = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        for remoteRecord in remoteRecords {
            if let localRecord = recordsById[remoteRecord.id] {
                recordsById[remoteRecord.id] = newestRecord(localRecord, remoteRecord)
            } else if let sameDateCompleted = recordsById.values.first(where: { local in
                local.dateKey == remoteRecord.dateKey
                    && local.isCompleted
                    && remoteRecord.isCompleted
            }) {
                recordsById[sameDateCompleted.id] = newestRecord(sameDateCompleted, remoteRecord)
            } else {
                recordsById[remoteRecord.id] = remoteRecord
            }
        }

        return persist(recordsById.values.sorted { $0.date > $1.date }, for: session)
    }

    private func upsert(_ record: QTRecord, session: Session) -> Bool {
        var updated = records
        if let index = updated.firstIndex(where: { $0.id == record.id }) {
            updated[index] = record
        } else {
            updated.append(record)
        }
        updated.sort { $0.date > $1.date }
        guard persist(updated, for: session) else { return false }
        onRecordChanged?(record, session)
        return true
    }

    private func shouldRefresh(_ record: QTRecord, with content: QTContent) -> Bool {
        guard !record.isCompleted else { return false }
        return record.verseId != content.verseId
            || record.startVerseId != content.startVerseId
            || record.endVerseId != content.endVerseId
            || record.reference != content.reference
            || record.verseText != content.verseText
            || record.contentId != content.contentId
            || record.contentDateKey != content.contentDateKey
            || record.contentVersion != content.contentVersion
            || record.contentSource != content.source
            || record.communityId != content.communityId
    }

    private func refreshed(_ record: QTRecord, with content: QTContent) -> QTRecord {
        QTRecord(
            id: record.id,
            dateKey: record.dateKey,
            date: record.date,
            verseId: content.verseId,
            startVerseId: content.startVerseId,
            endVerseId: content.endVerseId,
            reference: content.reference,
            verseText: content.verseText,
            contentId: content.contentId,
            contentDateKey: content.contentDateKey,
            contentVersion: content.contentVersion,
            contentSource: content.source,
            communityId: content.communityId,
            reflectionAnswer: record.reflectionAnswer,
            applicationText: record.applicationText,
            prayerText: record.prayerText,
            completedAt: record.completedAt,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt
        )
    }

    private func newestRecord(_ lhs: QTRecord, _ rhs: QTRecord) -> QTRecord {
        let selected = lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
        let fallback = selected.id == lhs.id ? rhs : lhs

        return QTRecord(
            id: selected.id,
            dateKey: selected.dateKey,
            date: selected.date,
            verseId: selected.verseId ?? fallback.verseId,
            startVerseId: selected.startVerseId ?? fallback.startVerseId,
            endVerseId: selected.endVerseId ?? fallback.endVerseId,
            reference: selected.reference.isEmpty ? fallback.reference : selected.reference,
            verseText: selected.verseText.isEmpty ? fallback.verseText : selected.verseText,
            contentId: selected.contentId ?? fallback.contentId,
            contentDateKey: selected.contentDateKey ?? fallback.contentDateKey,
            contentVersion: selected.contentVersion ?? fallback.contentVersion,
            contentSource: selected.contentSource ?? fallback.contentSource,
            communityId: selected.communityId ?? fallback.communityId,
            reflectionAnswer: selected.reflectionAnswer,
            applicationText: selected.applicationText,
            prayerText: selected.prayerText,
            completedAt: selected.completedAt ?? fallback.completedAt,
            createdAt: min(selected.createdAt, fallback.createdAt),
            updatedAt: selected.updatedAt
        )
    }

    private func loadRecords(for session: Session) {
        guard let data = defaults.data(forKey: storageKey(for: session)),
              let decoded = try? JSONDecoder().decode([QTRecord].self, from: data) else {
            records = []
            return
        }

        records = decoded.sorted { $0.date > $1.date }
    }

    private func persist(_ updated: [QTRecord], for session: Session) -> Bool {
        guard let data = try? JSONEncoder().encode(updated), isCurrent(session) else { return false }
        defaults.set(data, forKey: storageKey(for: session))
        records = updated
        return true
    }

    private func storageKey(for session: Session) -> String {
        "\(baseStorageKey)_\(session.userID)"
    }
}
