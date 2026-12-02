import Foundation
import SwiftData
import FirebaseAuth

@MainActor
struct FirestoreWritingPlanService {
    static var pending: [CheckedContinuation<[ScriptureWritingPlan], Error>] = []
    func fetchPlans(for userID: String) async throws -> [ScriptureWritingPlan] {
        try await withCheckedThrowingContinuation { Self.pending.append($0) }
    }
    func fetchAssignments(for userID: String, planRemoteId: String, planLocalId: UUID) async throws -> [PlanDayAssignment] { [] }
    func createPlan(from plan: ScriptureWritingPlan, for userID: String) async throws -> String { "fixture" }
    func updatePlan(_ plan: ScriptureWritingPlan, for userID: String, metadataOnly: Bool = false) async throws {}
    func deletePlan(remoteDocumentId: String, for userID: String) async throws {}
    func createAssignment(_ assignment: PlanDayAssignment, for userID: String, planRemoteId: String) async throws -> String { "fixture" }
    func updateAssignment(_ assignment: PlanDayAssignment, for userID: String, planRemoteId: String) async throws {}
    func deleteAssignment(remoteDocumentId: String, for userID: String, planRemoteId: String) async throws {}
}

struct ScriptureWritingPlanService {
    static func hasWritingHistory(for plan: ScriptureWritingPlan, assignments: [PlanDayAssignment], userID: String) -> Bool { false }
}

@main
struct PlanCallbackRegression {
    @MainActor static func main() async throws {
        let schema = Schema([ScriptureWritingPlan.self, PlanDayAssignment.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let coordinator = WritingPlanSyncCoordinator()
        func fetch(_ owner: String) async -> Task<Void, Never> {
            Auth.auth().currentUser = User(owner)
            let count = FirestoreWritingPlanService.pending.count
            let task = Task { await coordinator.syncForAuthenticatedUser(userID: owner, modelContext: container.mainContext) }
            let deadline = ContinuousClock.now + .seconds(5)
            while FirestoreWritingPlanService.pending.count == count {
                precondition(ContinuousClock.now < deadline)
                await Task.yield()
            }
            return task
        }
        let oldA = await fetch("A")
        let b = await fetch("B")
        FirestoreWritingPlanService.pending[0].resume(returning: [])
        await oldA.value
        precondition(coordinator.isSyncing, "A callback must preserve pending B state")
        FirestoreWritingPlanService.pending[1].resume(returning: [])
        await b.value

        let firstLogin = await fetch("A")
        Auth.auth().currentUser = nil
        coordinator.stopSync()
        let secondLogin = await fetch("A")
        let plan = ScriptureWritingPlan(ownerUserId: "A", remoteDocumentId: "fresh", title: "fresh",
            book: "fixture", startChapter: 1, endChapter: 1, startDate: Date(), endDate: Date(), totalDays: 1, totalVerses: 1)
        FirestoreWritingPlanService.pending[3].resume(returning: [plan])
        await secondLogin.value
        FirestoreWritingPlanService.pending[2].resume(returning: [])
        await firstLogin.value
        let rows = try container.mainContext.fetch(FetchDescriptor<ScriptureWritingPlan>())
        precondition(rows.count == 1 && rows[0].remoteDocumentId == "fresh", "Expired empty response must preserve newer plan")
        print("PASS plan callbacks preserve B state and same-UID relogin data")
    }
}
