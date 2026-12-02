import Combine
import Foundation

@MainActor
final class WritingPlanSelectionStore: ObservableObject {
    @Published private(set) var selectedPlanId: String?
    var onSelectionChanged: ((String?) -> Void)?

    private let defaults: UserDefaults
    private let baseStorageKey = "versegarden_selected_writing_plan_id"
    private(set) var session: AccountSession?
    private var isApplyingSync = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func setSession(_ next: AccountSession?) {
        guard next != session else { return }
        session = next
        selectedPlanId = next.flatMap { defaults.string(forKey: storageKey($0.userID)) }
    }

    func selectPlan(_ plan: ScriptureWritingPlan?) {
        guard let session, plan == nil || plan?.ownerUserId == session.userID else { return }
        setSelection(plan?.id.uuidString)
    }

    func applyRemoteSelection(_ planId: String?, session: AccountSession) {
        guard session.isCurrent(in: self.session) else { return }
        isApplyingSync = true
        setSelection(planId)
        isApplyingSync = false
    }

    private func setSelection(_ planId: String?) {
        guard let session, session.isCurrent(in: self.session) else { return }
        let normalizedPlanId = planId?.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedPlanId = normalizedPlanId?.isEmpty == true ? nil : normalizedPlanId
        persistSelection(for: session.userID)
        notifySelectionChanged()
    }

    private func persistSelection(for userID: String) {
        if let selectedPlanId {
            defaults.set(selectedPlanId, forKey: storageKey(userID))
        } else {
            defaults.removeObject(forKey: storageKey(userID))
        }
    }

    private func notifySelectionChanged() {
        guard !isApplyingSync else { return }
        onSelectionChanged?(selectedPlanId)
    }

    private func storageKey(_ userID: String) -> String { "\(baseStorageKey)_\(userID)" }
}
