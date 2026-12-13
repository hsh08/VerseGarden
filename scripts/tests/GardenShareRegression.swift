import Foundation

// Same headless QT suggestion fixture used by GardenTimelineRegression.
struct TodayVerseContent {
    let verse: LocalBibleVerse?
    let referenceText: String
    let displayText: String
}

@main struct GardenShareRegression {
    static func main() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        calendar.firstWeekday = 1 // The card must still start on Monday.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        func activity(_ type: GardenActivityType, _ date: Date = now) -> GardenActivity {
            GardenActivity(type: type, title: "PRIVATE_PRAYER_TITLE", contentPreview: "PRIVATE_QT_BODY",
                           sourceId: "PRIVATE_RECORD_ID", createdAt: date)
        }
        let partial = GardenAchievement(activities: [activity(.scriptureCopy), activity(.scriptureCopy), activity(.prayer), activity(.verseRead)], calendar: calendar, now: now)
        let content = GardenCardContent(achievement: partial, date: now, month: now)
        precondition(content.writingCount == 2 && content.prayerCount == 1 && content.qtCount == 0)
        precondition(content.completedCount == 2 && !content.isComplete && !content.templates.contains(.bloom))
        let achievement = GardenAchievement(activities: partial.activities + [activity(.qtCompleted), activity(.verseLiked)], calendar: calendar, now: now)
        let complete = GardenCardContent(achievement: achievement, date: now, month: now)
        precondition(complete.isComplete && complete.completedCount == 3 && complete.templates.count == 6)
        precondition(complete.week.days.count == 7 && calendar.component(.weekday, from: complete.week.days.first!.date) == 2)
        precondition(complete.week.days.filter(\.isFuture).count == 4)
        precondition(complete.week.state == .ongoing && complete.week.activeDays == 1 && complete.week.completeDays == 1)
        let past = calendar.date(byAdding: .day, value: -7, to: now)!
        let future = calendar.date(byAdding: .day, value: 7, to: now)!
        precondition(GardenCardContent(achievement: achievement, date: past, month: past).week.state == .complete)
        precondition(GardenCardContent(achievement: achievement, date: future, month: future).week.state == .upcoming)
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: now)!
        precondition(GardenCardContent(achievement: achievement, date: nextMonth, month: nextMonth).month.state == .upcoming)
        let futureActivity = GardenAchievement(activities: [activity(.prayer, future), activity(.scriptureCopy, future), activity(.qtCompleted, future)], calendar: calendar, now: now)
        let futureContent = GardenCardContent(achievement: futureActivity, date: future, month: now)
        precondition(futureContent.completedCount == 0 && futureContent.week.days.allSatisfy { !$0.isComplete && $0.activityCount == 0 })
        for day in complete.month.days {
            let count = GardenActivityTimelineBuilder.gardenGrowthActivities(achievement.activities, on: day.date, calendar: calendar).count
            precondition(day.activityCount == count && day.isComplete == achievement.isComplete(on: day.date))
        }
        let yearBoundary = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31))!
        let crossYear = GardenCardContent(achievement: achievement, date: yearBoundary, month: yearBoundary).week.rangeLabel
        precondition(crossYear.contains("2026") && crossYear.contains("2027"))
        let march = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        let sixRows = GardenCardContent(achievement: achievement, date: march, month: march).month
        precondition(sixRows.leadingDays == 6 && sixRows.days.count == 31)
        precondition((sixRows.leadingDays + sixRows.days.count + 6) / 7 == 6)
        for length in [1, 7, 30, 100, 1000] {
            let events = (0..<length).map { activity(.scriptureCopy, calendar.date(byAdding: .day, value: -$0, to: now)!) }
            let streak = GardenCardContent(achievement: GardenAchievement(activities: events, calendar: calendar, now: now), date: now, month: now)
            precondition(streak.activityStreak == length && streak.completeStreak == 0)
        }
        let owner = "PRIVATE_FIREBASE_UID_A"
        let email = "private-account@example.invalid"
        var profile = UserProfile(id: owner, email: email, nickname: "@@verse5arden", createdAt: now, updatedAt: now)
        func handle(_ active: String? = owner, _ loaded: String? = owner, _ candidate: UserProfile? = nil) -> String? {
            GardenSharePrivacy.publicHandle(ownerID: owner, activeOwnerID: active, loadedProfileOwnerID: loaded, profile: candidate ?? profile)
        }
        precondition(handle() == "@verse5arden")
        precondition(handle("PRIVATE_FIREBASE_UID_B") == nil && handle(owner, nil) == nil)
        var foreign = profile
        foreign = UserProfile(id: "PRIVATE_FIREBASE_UID_B", email: email, nickname: "Other gardener", createdAt: now, updatedAt: now)
        precondition(handle(owner, owner, foreign) == nil)
        for name in ["", " @@@ ", email, owner, "nickname " + owner, "name@example.invalid", "\u{202E}hidden"] {
            profile.nickname = name
            precondition(handle() == nil, "Private or missing nickname must be omitted")
        }
        profile.nickname = " @말씀과 함께 자라는 정원 "
        precondition(handle() == "@말씀과 함께 자라는 정원")
        profile.nickname = String(repeating: "긴닉네임", count: 25)
        precondition(handle()?.hasPrefix("@긴닉네임") == true)
        let brandOnly = GardenCardBranding(publicHandle: handle(), showsPublicHandle: false)
        precondition(brandOnly.displayedHandle == nil)
        let snapshot = GardenShareData(ownerID: owner, achievement: achievement, date: now, month: now)
        precondition(snapshot.isOwned(by: owner) && !snapshot.isOwned(by: nil) && !snapshot.isOwned(by: "PRIVATE_FIREBASE_UID_B"))
        let json = String(decoding: try JSONEncoder().encode(complete), as: UTF8.self)
        for secret in [owner, email, "PRIVATE_PRAYER_TITLE", "PRIVATE_QT_BODY", "PRIVATE_RECORD_ID"] { precondition(!json.contains(secret)) }
        print("PASS daily counts/status/Bloom eligibility; Monday week, ongoing/completed/upcoming periods; future days excluded")
        print("PASS monthly cells reuse Garden growth/full-completion calculations; six-row month; streaks 1/7/30/100/1000")
        print("PASS owner/profile fences, Korean/English/long nickname, @ normalization, hidden/missing/private identity omission")
        print("PASS renderer aggregate payload contains no UID, email, record ID, prayer title or QT body")
    }
}
