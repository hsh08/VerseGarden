import Foundation
import SwiftData

nonisolated struct PrayerEntry: Codable, Equatable {
    var id = UUID()
    var title = ""
    var body = ""
    var original = ""
    var templateID: UUID?
    var templateRemoteID: String?
    var source = PrayerSourceType.freeformPrayer.rawValue
    var context = PrayerContext()
}

@Model
final class PrayerDraft {
    @Attribute(.unique) var id: UUID
    var owner: String
    var payload: Data
    var updatedAt: Date
    var recordID: UUID?

    init(entry: PrayerEntry, owner: String, recordID: UUID?) throws {
        id = entry.id
        self.owner = owner
        self.recordID = recordID
        updatedAt = Date()
        payload = try JSONEncoder().encode(entry)
    }

    var entry: PrayerEntry? { try? JSONDecoder().decode(PrayerEntry.self, from: payload) }
}
