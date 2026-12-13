import Foundation

enum GardenCardTemplate: String, CaseIterable, Identifiable {
    case daily = "하루의 기록", streak = "연속 활동", bloom = "피어난 하루"
    case statistics = "일일 통계", weekly = "주간 정원", monthly = "월간 정원"
    var id: String { rawValue }
}

struct GardenShareData {
    let ownerID: String
    let achievement: GardenAchievement
    let date: Date
    let month: Date
    let content: GardenCardContent

    init(ownerID: String, achievement: GardenAchievement, date: Date, month: Date) {
        self.ownerID = ownerID
        self.achievement = achievement
        self.date = date
        self.month = month
        content = GardenCardContent(achievement: achievement, date: date, month: month)
    }

    func isOwned(by activeOwnerID: String?) -> Bool {
        !ownerID.isEmpty && activeOwnerID == ownerID
    }

}

/// Only this aggregate projection reaches the image renderer. It contains no
/// account identifiers, record IDs, prayer titles or reflection/body text.
struct GardenCardContent: Codable, Equatable {
    let dateLabel: String
    let writingCount: Int
    let prayerCount: Int
    let qtCount: Int
    let activityStreak: Int
    let completeStreak: Int
    let week: GardenCardPeriod
    let month: GardenCardPeriod
    var completedCount: Int { [writingCount, prayerCount, qtCount].filter { $0 > 0 }.count }
    var isComplete: Bool { completedCount == 3 }
    var templates: [GardenCardTemplate] {
        GardenCardTemplate.allCases.filter { $0 != .bloom || isComplete }
    }

    init(achievement: GardenAchievement, date: Date, month: Date) {
        let counts = achievement.counts(on: date)
        dateLabel = Self.label(date, format: "yyyy.MM.dd", calendar: achievement.calendar)
        writingCount = counts[.scriptureCopy, default: 0]
        prayerCount = counts[.prayer, default: 0]
        qtCount = counts[.qtCompleted, default: 0]
        activityStreak = achievement.streak(through: date)
        completeStreak = achievement.streak(complete: true, through: date)
        week = GardenCardPeriod(days: achievement.week(containing: date), achievement: achievement,
            title: "주간 정원", month: false)
        let calendar = achievement.calendar
        let interval = calendar.dateInterval(of: .month, for: month)
        let days = calendar.range(of: .day, in: .month, for: month)?.compactMap { day in
            interval.flatMap { calendar.date(byAdding: .day, value: day - 1, to: $0.start) }
        } ?? []
        self.month = GardenCardPeriod(days: days, achievement: achievement,
            title: Self.label(month, format: "yyyy년 M월", calendar: calendar), month: true)
    }

    static func label(_ date: Date, format: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

struct GardenCardPeriod: Codable, Equatable {
    enum State: String, Codable { case upcoming = "예정", ongoing = "진행 중", complete = "지난 기록" }
    let title: String
    let rangeLabel: String
    let state: State
    let leadingDays: Int
    let days: [GardenCardDay]
    var activeDays: Int { days.filter { $0.activityCount > 0 }.count }
    var completeDays: Int { days.filter(\.isComplete).count }

    init(days dates: [Date], achievement: GardenAchievement, title: String, month: Bool) {
        let calendar = achievement.calendar
        let today = calendar.startOfDay(for: achievement.now)
        self.title = title
        days = dates.map { date in
            let future = calendar.startOfDay(for: date) > today
            // Reuse Garden's actual growth count and full-achievement calculation.
            let count = future ? 0 : GardenActivityTimelineBuilder.gardenGrowthActivities(
                achievement.activities, on: date, calendar: calendar).count
            return GardenCardDay(date: date, day: calendar.component(.day, from: date),
                weekday: GardenCardContent.label(date, format: "EEEEE", calendar: calendar),
                activityCount: count, isComplete: !future && achievement.isComplete(on: date), isFuture: future)
        }
        if let first = dates.first, let last = dates.last {
            let crossesYear = calendar.component(.year, from: first) != calendar.component(.year, from: last)
            rangeLabel = GardenCardContent.label(first, format: month ? "M.d" : "yyyy.MM.dd", calendar: calendar)
                + " — " + GardenCardContent.label(last, format: month ? "M.d" : (crossesYear ? "yyyy.MM.dd" : "MM.dd"), calendar: calendar)
            state = calendar.startOfDay(for: first) > today ? .upcoming
                : (calendar.startOfDay(for: last) >= today ? .ongoing : .complete)
            leadingDays = month ? (calendar.component(.weekday, from: first) + 5) % 7 : 0
        } else {
            rangeLabel = ""
            state = .upcoming
            leadingDays = 0
        }
    }
}

struct GardenCardDay: Codable, Equatable, Identifiable {
    let date: Date
    let day: Int
    let weekday: String
    let activityCount: Int
    let isComplete: Bool
    let isFuture: Bool
    var id: Date { date }
}

struct GardenCardBranding: Codable, Equatable {
    let publicHandle: String?
    let showsPublicHandle: Bool
    var displayedHandle: String? { showsPublicHandle ? publicHandle : nil }
}

enum GardenSharePrivacy {
    static func publicHandle(ownerID: String, activeOwnerID: String?, loadedProfileOwnerID: String?, profile: UserProfile?) -> String? {
        guard !ownerID.isEmpty, activeOwnerID == ownerID, loadedProfileOwnerID == ownerID,
              let profile, profile.id == ownerID else { return nil }
        var name = profile.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.first == "@" { name.removeFirst(); name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
        name = name.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        let email = profile.email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("@"),
              name.range(of: ownerID, options: .caseInsensitive) == nil,
              email.isEmpty || name.range(of: email, options: .caseInsensitive) == nil,
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.illegalCharacters.contains($0) }) else { return nil }
        return "@" + name
    }
}
