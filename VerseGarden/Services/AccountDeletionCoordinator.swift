import Combine
import FirebaseAuth
import FirebaseFirestore
import Foundation
import SwiftData

@MainActor
final class AccountDeletionCoordinator: ObservableObject {
    @Published private(set) var tickets: [AccountDeletionTicket] = []
    @Published private(set) var states: [String: String] = [:]
    @Published private(set) var messages: [String: String] = [:]
    @Published private(set) var restorationError: String?
    var message: String? {
        if let uid = Auth.auth().currentUser?.uid { return messages[uid] ?? restorationError }
        return tickets.first.flatMap { messages[$0.uid] } ?? restorationError
    }
    @Published private(set) var busy = false
    @Published private(set) var blockedUIDs = Set<String>()
    private var context: ModelContext?
    private var polling: Task<Void, Never>?
    private var fenceListener: ListenerRegistration?
    private let service = AccountDeletionService()
    private var vault: AccountDeletionVault { AccountDeletionVault(project: AccountDeletionService.projectID) }

    func restore(context: ModelContext) {
        self.context = context
        guard AccountDeletionService.isAvailable else { return }
        do {
            tickets = try vault.load()
            for ticket in tickets { block(ticket.uid) }
            startPolling()
        } catch { restorationError = AccountDeletionError.secureStorage.localizedDescription }
    }
    func presentation(for uid: String?) -> AccountDeletionTicket? {
        if let uid { return tickets.first { $0.uid == uid } }
        return tickets.first
    }
    func begin(password: String) async {
        guard !Task.isCancelled, !busy, let user = Auth.auth().currentUser, AccountDeletionService.isAvailable else { return }
        let uid = user.uid
        busy = true; defer { busy = false }
        do {
            let blockers = try await service.preflight()
            try Task.checkCancellation()
            guard Auth.auth().currentUser === user else { throw AccountDeletionError.identity }
            guard blockers.isEmpty else { states[uid] = "preflight_policy"; messages[uid] = AccountDeletionError.policy.localizedDescription; return }
            try await service.reauthenticate(uid: uid, password: password)
            try Task.checkCancellation()
            guard Auth.auth().currentUser === user else { throw AccountDeletionError.identity }
            let ticket = try AccountDeletionTicket.make(uid: uid, project: AccountDeletionService.projectID)
            try vault.save(ticket) // Durable BEFORE dispatch. requestID is already the recoverable job ID.
            tickets.append(ticket); block(uid); states[uid] = "queued"
            startPolling()
            _ = try await service.request(ticket)
            await refresh(ticket)
        } catch {
            if error is CancellationError && !tickets.contains(where: { $0.uid == uid }) { messages.removeValue(forKey: uid) }
            else { messages[uid] = safeMessage(error) }
        }
    }
    func retry(_ ticket: AccountDeletionTicket, password: String) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do {
            // Status recovery works after Auth deletion and does not need a password.
            let current = try? await service.status(ticket)
            if let current, current.state == "completed" { await refresh(ticket); return }
            guard Auth.auth().currentUser?.uid == ticket.uid else { throw AccountDeletionError.identity }
            try await service.reauthenticate(uid: ticket.uid, password: password)
            _ = try await service.request(ticket)
            await refresh(ticket)
        } catch { messages[ticket.uid] = safeMessage(error) }
    }
    private func block(_ uid: String) {
        AccountDataAccess.block(uid)
        blockedUIDs.insert(uid)
    }
    private func startPolling() {
        guard polling == nil, !tickets.isEmpty else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                for ticket in self.tickets where !ticket.completed { await self.refresh(ticket) }
                if self.tickets.allSatisfy(\.completed) { self.polling = nil; return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }
    func refresh(_ ticket: AccountDeletionTicket) async {
        // Retain A's receipt/data while B is active. Resume recovery on A/nil;
        // never silently use the anonymous recovery app around a foreign login.
        if let uid = Auth.auth().currentUser?.uid, uid != ticket.uid { return }
        guard tickets.contains(where: { $0.requestID == ticket.requestID }) else { return }
        do {
            let status = try await service.status(ticket)
            guard tickets.contains(where: { $0.requestID == ticket.requestID }) else { return }
            states[ticket.uid] = status.state
            if status.state == "completed" {
                guard status.step == "complete", let context else { throw AccountDeletionError.response }
                try AccountDeletionLocalCleanup.run(uid: ticket.uid, context: context)
                var completed = ticket; completed.completed = true
                try vault.save(completed)
                if let i = tickets.firstIndex(where: { $0.requestID == ticket.requestID }) { tickets[i] = completed }
                if Auth.auth().currentUser?.uid == ticket.uid { try Auth.auth().signOut() }
                messages.removeValue(forKey: ticket.uid)
            } else if status.state == "blocked_policy" {
                messages[ticket.uid] = "공동체 운영 또는 콘텐츠 확인이 필요해 처리를 보류했습니다. 계정은 아직 삭제되지 않았습니다. 진행 정보와 남은 기록은 보존됩니다."
            } else { messages.removeValue(forKey: ticket.uid) }
        } catch { messages[ticket.uid] = safeMessage(error) }
    }
    func acknowledge(_ ticket: AccountDeletionTicket) {
        guard ticket.completed else { return }
        do {
            if Auth.auth().currentUser?.uid == ticket.uid { try Auth.auth().signOut() }
            try vault.remove(ticket)
            tickets.removeAll { $0.requestID == ticket.requestID }
            states.removeValue(forKey: ticket.uid)
            // Keep deleted UID blocked in memory. A fresh registration has a different UID.
        } catch { messages[ticket.uid] = safeMessage(error) }
    }
    func observeRemoteDeletion(uid: String?) {
        fenceListener?.remove(); fenceListener = nil
        guard let uid, AccountDeletionService.isAvailable else { return }
        fenceListener = Firestore.firestore().collection("accountDeletionFences").document(uid).addSnapshotListener { [weak self] snapshot, _ in
            guard let snapshot, snapshot.exists, !snapshot.metadata.isFromCache else { return }
            Task { @MainActor in
                guard let self, Auth.auth().currentUser?.uid == uid else { return }
                self.block(uid)
                if snapshot.data()?["state"] as? String == "deleted", self.tickets.allSatisfy({ $0.uid != uid }), let context = self.context {
                    do {
                        try AccountDeletionLocalCleanup.run(uid: uid, context: context)
                        if Auth.auth().currentUser?.uid == uid { try Auth.auth().signOut() }
                    } catch { self.messages[uid] = "이 기기의 기록 정리를 완료하지 못했습니다. 다시 연결해 주세요." }
                }
            }
        }
    }
    private func safeMessage(_ error: Error) -> String {
        if let own = error as? AccountDeletionError { return own.localizedDescription }
        // Never display/log raw callable payloads, receipts, credentials or server paths.
        return "연결 또는 처리 상태를 확인하지 못했습니다. 삭제 완료로 표시하지 않았으며 다시 확인할 수 있습니다."
    }
}

@MainActor
enum AccountDeletionLocalCleanup {
    static func run(uid: String, context: ModelContext, defaults: UserDefaults = .standard) throws {
        guard !uid.isEmpty else { throw AccountDeletionError.identity }
        // Preserve unsaved B changes; never rollback the shared UI context.
        try context.save()
        let cleanup = ModelContext(context.container); cleanup.autosaveEnabled = false
        for item in try cleanup.fetch(FetchDescriptor<WritingRecord>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<MyVerseListItem>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<MyVerseList>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<PlanDayAssignment>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<ScriptureWritingPlan>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<PrayerTopic>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<PrayerWritingRecord>()) where item.ownerUserId == uid { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<PrayerTemplate>()) where item.ownerUserId == uid && !item.isDefaultTemplate { cleanup.delete(item) }
        for item in try cleanup.fetch(FetchDescriptor<PrayerDraft>()) where item.owner == uid { cleanup.delete(item) }
        try cleanup.save()
        for prefix in ["versegarden_bloom_shown_", "versegarden_qt_records_", "likedVerseIds_", "likedVersePendingRemovals_", "versegarden_garden_activities_", "favoriteVerseId_", "versegarden_selected_writing_plan_id_", "versegarden_selected_community_", "hasCompletedOnboarding_", "versegarden_pending_community_qt_submissions_"] {
            defaults.removeObject(forKey: prefix + uid)
        }
        // The shared payload has no owner field. Rebuild from the CURRENT user's saved items;
        // a late A completion must not erase B's widget or sign B out.
        let active = Auth.auth().currentUser?.uid
        let widgetUID = active == uid ? nil : active
        let items = try cleanup.fetch(FetchDescriptor<MyVerseListItem>())
        WidgetPayloadWriter.refresh(userID: widgetUID, savedVerseItems: items)
        // No clearPersistence/removePersistentDomain: they would destroy B's pending data.
    }
}
