import Foundation
import FirebaseAuth
struct QTContent { let id: String }
enum OnboardingState {
    static func hasCompleted(userID: String) -> Bool { false }
    static func complete(userID: String) {}
}
struct ScriptureWritingPlan { let id: UUID; let ownerUserId: String }
@MainActor enum Stubs {
    static var profile: CheckedContinuation<UserProfile, Error>?
    static var join: CheckedContinuation<CommunityJoinResult, Never>?
    static var content: CheckedContinuation<QTContent, Never>?
}
@MainActor struct FirestoreUserProfileService {
    func ensureProfile(for user: User) async throws -> UserProfile { try await withCheckedThrowingContinuation { Stubs.profile = $0 } }
    func updateSelectedWritingPlanId(_ id: String?, for user: User) async throws -> UserProfile { fatalError() }
    func updateNickname(_ s: String, for user: User) async throws -> UserProfile { fatalError() }
    func updateFavoriteVerseId(_ id: String?, for user: User) async throws -> UserProfile { fatalError() }
    func completeOnboarding(selectedTopics: [String], favoriteVerse: String, for user: User) async throws -> UserProfile { fatalError() }
}
@MainActor struct CommunityCallableService {
    func fetchMyCommunities() async throws -> [CommunityMembership] { [] }
    func redeemInvite(code: String) async throws -> CommunityJoinResult { await withCheckedContinuation { Stubs.join = $0 } }
}
struct CommunityFirestoreService {
    func fetchCommunity(id: String) async throws -> Community { fatalError() }
}
@MainActor struct DailyQuietTimeContentService {
    func fetchContent(for date: Date, community: Community?) async throws -> QTContent? {
        await withCheckedContinuation { Stubs.content = $0 }
    }
}
@main struct Shared {
    @MainActor static func main() async {
        let suite = "test.shared." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let profile = UserProfileStore(), community = CommunityStore(defaults: defaults), daily = TodayQuietTimeContentStore()
        let selection = WritingPlanSelectionStore(defaults: defaults)
        func select(_ uid: String) async {
            Auth.auth().currentUser = User(uid)
            let session = AccountSession(userID: uid)
            profile.setSession(session)
            community.setSession(session)
            daily.setSession(session)
            selection.setSession(session)
            await community.load(for: uid)
        }
        await select("fixture-A")
        let a = selection.session!
        let profileRead = Task { await profile.syncProfile(for: User("fixture-A")) }
        let invite = Task { try? await community.redeemInvite(code: "fake") }
        let contentRead = Task { await daily.loadTodayIfNeeded() }
        let deadline = ContinuousClock.now + .seconds(5)
        while Stubs.profile == nil || Stubs.join == nil || Stubs.content == nil {
            precondition(ContinuousClock.now < deadline)
            await Task.yield()
        }
        await select("fixture-B")
        selection.applyRemoteSelection("A-plan", session: a)
        precondition(selection.selectedPlanId == nil)
        Stubs.profile!.resume(returning: .init(id: "fixture-A", email: "", nickname: "A", createdAt: Date(), updatedAt: Date()))
        Stubs.join!.resume(returning: .init(communityId: "A-community", communityName: "A", alreadyMember: false))
        Stubs.content!.resume(returning: .init(id: "A-content"))
        await profileRead.value
        _ = await invite.value
        await contentRead.value
        let selected = defaults.string(forKey: "versegarden_selected_community_fixture-B")
        precondition(profile.profile == nil && daily.resolvedContent == nil && selected == nil)
        print("PASS stale profile, QT content, persisted invite selection")

        Stubs.profile = nil
        let initial = Task { await profile.syncProfile(for: User("fixture-B")) }
        while Stubs.profile == nil { await Task.yield() }
        let resolved = UserProfile(id: "fixture-B", email: "", nickname: "B", onboardingCompleted: true, createdAt: Date(), updatedAt: Date())
        Stubs.profile!.resume(returning: resolved)
        await initial.value
        precondition(profile.hasResolvedProfile(for: "fixture-B"))

        Stubs.profile = nil
        let refresh = Task { await profile.syncProfile(for: User("fixture-B")) }
        while Stubs.profile == nil { await Task.yield() }
        // Permission alert -> scene active -> profile refresh must keep RootTabView mounted.
        precondition(profile.isLoadingProfile && profile.hasResolvedProfile(for: "fixture-B"))
        precondition(profile.profile == resolved)
        Stubs.profile!.resume(throwing: URLError(.notConnectedToInternet))
        await refresh.value
        precondition(profile.hasResolvedProfile(for: "fixture-B") && profile.profile == resolved && !profile.isLoadingProfile)

        Stubs.profile = nil
        let staleRefresh = Task { await profile.syncProfile(for: User("fixture-B")) }
        while Stubs.profile == nil { await Task.yield() }
        profile.setSession(AccountSession(userID: "fixture-B")) // Same UID, new login generation.
        precondition(profile.profile == nil && !profile.hasResolvedProfile(for: "fixture-B"))
        Stubs.profile!.resume(returning: resolved)
        await staleRefresh.value
        precondition(profile.profile == nil && !profile.hasResolvedProfile(for: "fixture-B"))
        print("PASS resolved profile survives foreground refresh/failure; new login generation clears it and rejects old callback")
    }
}
