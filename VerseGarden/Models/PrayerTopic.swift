import Foundation
import SwiftData

enum PrayerTopicStatus: String, CaseIterable {
    case praying, grateful, archived
    var title: String {
        switch self {
        case .praying: "기도 중"
        case .grateful: "감사·응답 기록"
        case .archived: "보관"
        }
    }
}

@Model
final class PrayerTopic {
    @Attribute(.unique) var id: UUID
    var ownerUserId: String
    var title: String
    var note: String
    var status: String
    var createdAt: Date
    var updatedAt: Date
    var lastSyncedAt: Date?
    var remoteDocumentId: String?
    var needsUpload: Bool = true
    var pendingDeletion: Bool = false

    init(id: UUID = UUID(), owner: String, title: String, note: String = "") {
        self.id = id
        self.ownerUserId = owner
        self.title = title
        self.note = note
        self.status = PrayerTopicStatus.praying.rawValue
        let now = Date()
        self.createdAt = now
        self.updatedAt = now
    }
}

nonisolated struct PrayerScripture: Codable, Hashable, Identifiable {
    var id: String
    var book: String
    var chapter: Int
    var verse: Int
    var text: String
    var reference: String { "\(book) \(chapter):\(verse)" }

    init(_ passage: LocalBibleVerse) {
        id = passage.id
        book = passage.book
        chapter = passage.chapter
        verse = passage.verse
        text = passage.text
    }
}

nonisolated struct PrayerContext: Codable, Equatable {
    var scripture: PrayerScripture?
    var topicID: UUID?
    var topicTitle: String?
    var sermonTitle: String?
    var sermonDate: Date?
    var sermonNote: String?
}

extension PrayerWritingRecord {
    var prayerContext: PrayerContext {
        guard let contextData else { return PrayerContext() }
        return (try? JSONDecoder().decode(PrayerContext.self, from: contextData)) ?? PrayerContext()
    }
    var displayTitle: String { titleSnapshot.isEmpty ? "오늘의 기도" : titleSnapshot }
}
