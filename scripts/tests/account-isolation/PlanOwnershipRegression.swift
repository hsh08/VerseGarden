import Foundation
import SwiftData

enum WritingContext {
    case plan(planId: UUID, assignmentId: UUID, verses: [LocalBibleVerse], currentIndex: Int)
}

@main
struct PlanOwnershipRegression {
    @MainActor static func main() throws {
        let container = try ModelContainer(for: ScriptureWritingPlan.self, PlanDayAssignment.self, WritingRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let db = container.mainContext
        let plan = ScriptureWritingPlan(ownerUserId: "A", title: "fixture", book: "창세기", startChapter: 1,
            endChapter: 1, startDate: Date(), endDate: Date(), totalDays: 1, totalVerses: 1)
        let day = PlanDayAssignment(planLocalId: plan.id, ownerUserId: "A", dayIndex: 1, date: Date(), book: plan.book,
            startChapter: 1, startVerse: 1, endChapter: 1, endVerse: 1, verseCount: 1)
        let unowned = PlanDayAssignment(planLocalId: plan.id, dayIndex: 2, date: Date(), book: plan.book,
            startChapter: 1, startVerse: 2, endChapter: 1, endVerse: 2, verseCount: 1)
        db.insert(plan)
        db.insert(day)
        db.insert(unowned)
        try db.save()
        let id = UUID()
        try ScriptureWritingPlanService.recordSavedVerse(owner: "B", planID: plan.id, assignmentID: day.id,
            recordID: id, isFinalVerse: true, modelContext: db)
        precondition(day.completionRecordIds.isEmpty && plan.completedDays == 0)
        try ScriptureWritingPlanService.recordSavedVerse(owner: "A", planID: plan.id, assignmentID: unowned.id,
            recordID: id, isFinalVerse: true, modelContext: db)
        precondition(unowned.ownerUserId.isEmpty && unowned.completionRecordIds.isEmpty)
        for _ in 0..<2 {
            try ScriptureWritingPlanService.recordSavedVerse(owner: "A", planID: plan.id, assignmentID: day.id,
                recordID: id, isFinalVerse: true, modelContext: db)
        }
        precondition(day.completionRecordIds == [id.uuidString] && plan.completedDays == 1 && plan.status == .completed)
        precondition(unowned.ownerUserId.isEmpty && unowned.state == .pending)
        print("PASS plan ownership rejects foreign and unowned writes, normal completion remains idempotent")
    }
}
