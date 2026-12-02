import Foundation
import SwiftData

// The service returns this navigation payload to WriteView. The command-line
// regression compiles the domain services without the app's navigation stack.
enum WritingContext {
    case plan(planId: UUID, assignmentId: UUID, verses: [LocalBibleVerse], currentIndex: Int)
}

@main
enum WritingPlanRegression {
    @MainActor static func main() throws {
        let container = try ModelContainer(for: ScriptureWritingPlan.self, PlanDayAssignment.self, WritingRecord.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let calendar = Calendar.current
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }
        func preview(_ start: Date, _ days: Int) throws -> ScriptureWritingPlanPreview {
            try ScriptureWritingPlanBuilder.buildPreview(book: "창세기", startChapter: 1, endChapter: 3, startDate: start, totalDays: days)
        }
        for (start, days, end) in [(date(2026,11,15),34,date(2026,12,18)), (date(2026,12,31),2,date(2027,1,1)),
                                    (date(2028,2,28),3,date(2028,3,1)), (date(2026,1,1),1,date(2026,1,1))] {
            let schedule = try preview(start, days)
            precondition(schedule.endDate == end && schedule.verseSlices.count == days)
            precondition(schedule.dailyCounts.reduce(0,+) == schedule.totalVerses && schedule.dailyCounts.allSatisfy { $0 > 0 })
        }
        let schedule = try preview(date(2026,11,15),7)
        func create(_ name: String?) throws -> UUID {
            try ScriptureWritingPlanService.createPlan(preview: schedule, userID: "qa", existingPlans: [], modelContext: context, title: name)
        }
        for name in ["   ",String(repeating: "가", count: 51)] {
            precondition((try? create(name)) == nil)
        }
        let name50 = String(repeating: "가", count: 50)
        _ = try create("  " + name50 + "  ")
        let id = try create(nil)
        let plans = try context.fetch(FetchDescriptor<ScriptureWritingPlan>())
        precondition(plans.contains { $0.title == name50 })
        let plan = plans.first { $0.id == id }!
        precondition(plan.title == schedule.title)
        func days() throws -> [PlanDayAssignment] {
            try context.fetch(FetchDescriptor<PlanDayAssignment>()).filter { $0.planLocalId == id }.sorted { $0.dayIndex < $1.dayIndex }
        }
        func edit(_ name: String, _ start: Date, _ count: Int) throws {
            try ScriptureWritingPlanService.applyEdits(to: plan, userID: "qa", newTitle: name, newStartDate: start,
                newBook: plan.book, newStartChapter: plan.startChapter, newEndChapter: plan.endChapter,
                newTotalDays: count, newFolderColorRaw: nil, modelContext: context)
        }
        let ids = try days().map(\.id)
        try edit(" 겨울 ", date(2026,12,31), 8)
        let revised = try days()
        precondition(plan.title == "겨울" && plan.endDate == date(2027,1,7) && revised.prefix(7).map(\.id) == ids)
        try edit("겨울", plan.startDate, 3)
        let retained = try days()
        precondition(retained.map(\.id) == Array(ids.prefix(3)))
        let partial = retained[1]
        let record = WritingRecord(ownerUserId: "qa", date: partial.date, verseId: "qa-verse", book: partial.book,
                                   chapter: partial.startChapter, verse: partial.startVerse, originalText: "테스트",
                                   userText: "테스트", completedAt: Date(), planId: id.uuidString, assignmentId: partial.id.uuidString)
        context.insert(record)
        try context.save()
        precondition((try? edit("거절", plan.startDate, 4)) == nil)
        partial.completionRecordIds = [record.id.uuidString]
        try context.save()
        for count in [2,4] { precondition((try? edit("거절", plan.startDate, count)) == nil) }
        precondition((try? edit("거절", date(2027,1,2), 3)) == nil)
        precondition(plan.title == "겨울")
        plan.status = .completed
        plan.completedDays = 3
        try edit("완료한 플랜", plan.startDate, 3)
        let after = try days()
        precondition(plan.id == id && plan.completedDays == 3 && after.map(\.id) == retained.map(\.id))
        let records = try context.fetch(FetchDescriptor<WritingRecord>())
        precondition(records.count == 1 && records[0].assignmentId == after[1].id.uuidString)
        precondition(after[1].completionRecordIds == [records[0].id.uuidString])
        print("Writing plan regression passed")
    }
}
