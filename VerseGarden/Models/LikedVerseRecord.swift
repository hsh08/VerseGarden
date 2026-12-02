import Foundation

struct LikedVerseRecord: Codable, Identifiable, Hashable {
    let verseId: String
    let createdAt: Date

    var id: String { verseId }
}
