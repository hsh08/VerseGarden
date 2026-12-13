import Foundation

struct GardenAchievement {
    let activities: [GardenActivity]
    let calendar: Calendar
    let now: Date

    init(activities: [GardenActivity], calendar: Calendar = .current, now: Date = Date()) {
        self.activities = activities.filter { $0.createdAt <= now && $0.isValidForStreak }
        self.calendar = calendar
        self.now = now
    }

    func counts(on date: Date) -> [GardenActivityType: Int] {
        Dictionary(grouping: activities.filter { calendar.isDate($0.createdAt, inSameDayAs: date) }, by: \.type)
            .mapValues(\.count)
    }

    func isComplete(on date: Date) -> Bool {
        let counts = counts(on: date)
        return [.scriptureCopy, .prayer, .qtCompleted].allSatisfy { counts[$0, default: 0] > 0 }
    }

    func streak(complete: Bool = false, through date: Date? = nil) -> Int {
        let anchor = min(date ?? now, now)
        let days = Set(activities.map { calendar.startOfDay(for: $0.createdAt) })
        let validDays = complete ? days.filter { isComplete(on: $0) } : days
        var cursor = calendar.startOfDay(for: anchor)
        if !validDays.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        var count = 0
        while validDays.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    func week(containing date: Date) -> [Date] {
        var mondayCalendar = calendar
        mondayCalendar.firstWeekday = 2
        guard let interval = mondayCalendar.dateInterval(of: .weekOfYear, for: date) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }
}

// Only successful foreground saves emit this event. Sync and startup never emit it.
struct GardenLocalCompletion {
    static let notification = Notification.Name("GardenLocalCompletion")
    let owner: String
    let date: Date
    let wasComplete: Bool

    static func post(owner: String, date: Date, wasComplete: Bool) {
        NotificationCenter.default.post(name: notification, object: Self(owner: owner, date: date, wasComplete: wasComplete))
    }
}

struct GardenBloomLedger {
    let defaults: UserDefaults

    func claim(owner: String, date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        let key = "versegarden_bloom_shown_" + owner
        var shown = defaults.stringArray(forKey: key) ?? []
        guard !shown.contains(day) else { return false }
        shown.append(day)
        defaults.set(shown, forKey: key)
        return true
    }
}
