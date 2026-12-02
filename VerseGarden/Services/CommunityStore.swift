import Combine
import Foundation

@MainActor
final class CommunityStore: ObservableObject {
    @Published private(set) var memberships: [CommunityMembership] = []
    @Published private(set) var currentMembership: CommunityMembership?
    @Published private(set) var currentCommunity: Community?
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var errorMessage: String?

    private let callableService: CommunityCallableService
    private let firestoreService: CommunityFirestoreService
    private let defaults: UserDefaults
    private var session: AccountSession?

    init(
        callableService: CommunityCallableService? = nil,
        firestoreService: CommunityFirestoreService? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.callableService = callableService ?? CommunityCallableService()
        self.firestoreService = firestoreService ?? CommunityFirestoreService()
        self.defaults = defaults
    }

    func load(for userID: String, force: Bool = false) async {
        guard let session, session.userID == userID, session.isCurrent(in: self.session) else { return }
        guard force || !hasLoaded else { return }

        isLoading = true
        errorMessage = nil
        defer {
            if session.isCurrent(in: self.session) {
                isLoading = false
                hasLoaded = true
            }
        }

        do {
            let fetched = try await callableService.fetchMyCommunities()
            guard session.isCurrent(in: self.session) else { return }
            memberships = fetched
            let operational = fetched.filter(\.isOperational)
            let preferredId = defaults.string(forKey: selectionKey(userID: userID))
            let selected = operational.first { $0.communityId == preferredId }
                ?? operational.first
            currentMembership = selected

            if let selected {
                defaults.set(selected.communityId, forKey: selectionKey(userID: userID))
                let community = try await firestoreService.fetchCommunity(id: selected.communityId)
                guard session.isCurrent(in: self.session) else { return }
                currentCommunity = community
            } else {
                currentCommunity = nil
            }
        } catch {
            guard session.isCurrent(in: self.session) else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "공동체 정보를 불러오지 못했습니다."
        }
    }

    func refresh() async {
        guard let activeUserID = session?.userID else { return }
        await load(for: activeUserID, force: true)
    }

    func redeemInvite(code: String) async throws -> CommunityJoinResult {
        guard let session, session.isCurrent(in: self.session) else { throw CommunityError.notAuthenticated }
        let result = try await callableService.redeemInvite(code: code)
        guard session.isCurrent(in: self.session) else {
            throw CommunityError.notAuthenticated
        }
        let activeUserID = session.userID
        defaults.set(result.communityId, forKey: selectionKey(userID: activeUserID))
        await load(for: activeUserID, force: true)
        guard session.isCurrent(in: self.session) else { throw CommunityError.notAuthenticated }
        return result
    }

    func retry() async {
        await refresh()
    }

    func setSession(_ next: AccountSession?) {
        guard next != session else { return }
        session = next
        memberships = []
        currentMembership = nil
        currentCommunity = nil
        isLoading = false
        hasLoaded = false
        errorMessage = nil
    }

    private func selectionKey(userID: String) -> String {
        "versegarden_selected_community_\(userID)"
    }
}
