import Combine
import FirebaseAuth
import Foundation

@MainActor
final class UserProfileStore: ObservableObject {
    @Published private(set) var profile: UserProfile?
    @Published private(set) var isLoadingProfile = false
    @Published private(set) var isSaving = false
    @Published var errorMessage: String?
    @Published private(set) var loadedUserID: String?

    private(set) var session: AccountSession?

    private let service = FirestoreUserProfileService()
    private let defaults = UserDefaults.standard

    var requiresNicknameSetup: Bool {
        guard let profile else { return false }
        return profile.nickname.trimmingCharacters(in: .whitespacesAndNewlines).count < 2
    }

    func hasResolvedProfile(for userID: String?) -> Bool {
        guard let userID, !userID.isEmpty else { return false }
        return loadedUserID == userID
    }

    func syncProfile(for user: User?) async {
        guard let user, let session, session.userID == user.uid, session.isCurrent(in: self.session) else { return }

        // Keep the current account's resolved content mounted during refresh.
        // Clearing it here destroys RootTabView/navigation on permission reactivation.
        let hasResolvedCurrentProfile = loadedUserID == user.uid && profile?.id == user.uid
        if !hasResolvedCurrentProfile {
            profile = nil
            loadedUserID = nil
        }
        isLoadingProfile = true
        errorMessage = nil

        do {
            var resolvedProfile = try await service.ensureProfile(for: user)
            guard session.isCurrent(in: self.session) else { return }
            if !resolvedProfile.onboardingCompleted, OnboardingState.hasCompleted(userID: user.uid) {
                resolvedProfile = try await service.completeOnboarding(
                    selectedTopics: resolvedProfile.selectedTopics,
                    favoriteVerse: resolvedProfile.favoriteVerse,
                    for: user
                )
            }
            guard session.isCurrent(in: self.session) else { return }
            resolvedProfile = try await reconcileFavoriteVerseId(in: resolvedProfile, for: user, session: session)
            guard session.isCurrent(in: self.session) else { return }
            profile = resolvedProfile
        } catch {
            guard session.isCurrent(in: self.session) else { return }
            errorMessage = "프로필 정보를 불러오지 못했습니다."
            if !hasResolvedCurrentProfile {
                profile = UserProfile(
                    id: user.uid,
                    email: user.email ?? "",
                    nickname: "",
                    onboardingCompleted: OnboardingState.hasCompleted(userID: user.uid),
                    createdAt: Date(),
                    updatedAt: Date()
                )
            }
        }

        loadedUserID = user.uid
        isLoadingProfile = false
    }

    func updateNickname(_ nickname: String, for user: User?) async {
        guard let user, let session, session.userID == user.uid, session.isCurrent(in: self.session) else { return }

        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNickname.isEmpty else {
            errorMessage = "닉네임을 입력해주세요."
            return
        }

        guard trimmedNickname.count >= 2 else {
            errorMessage = "닉네임은 2자 이상이어야 합니다."
            return
        }

        isSaving = true
        errorMessage = nil

        do {
            let updatedProfile = try await service.updateNickname(trimmedNickname, for: user)
            guard session.isCurrent(in: self.session) else { return }
            profile = updatedProfile
        } catch {
            guard session.isCurrent(in: self.session) else { return }
            errorMessage = "닉네임을 저장하지 못했습니다."
        }

        isSaving = false
    }

    func completeOnboarding(selectedTopics: [String], favoriteVerse: String, for user: User?) async {
        guard let user, let session, session.userID == user.uid, session.isCurrent(in: self.session) else { return }

        isSaving = true
        errorMessage = nil

        do {
            let updatedProfile = try await service.completeOnboarding(
                selectedTopics: selectedTopics,
                favoriteVerse: favoriteVerse,
                for: user
            )
            guard session.isCurrent(in: self.session) else { return }
            profile = updatedProfile
            OnboardingState.complete(userID: user.uid)
        } catch {
            guard session.isCurrent(in: self.session) else { return }
            errorMessage = "온보딩 설정을 저장하지 못했습니다."
        }

        isSaving = false
    }

    func updateFavoriteVerseId(_ verseId: String?, for user: User?) async {
        guard let user, let session, session.userID == user.uid, session.isCurrent(in: self.session) else { return }

        let normalizedVerseId = normalizedOptionalString(verseId)
        persistFavoriteVerseId(normalizedVerseId, userID: user.uid)
        errorMessage = nil

        do {
            let updatedProfile = try await service.updateFavoriteVerseId(normalizedVerseId, for: user)
            guard session.isCurrent(in: self.session) else { return }
            profile = updatedProfile
        } catch {
            guard session.isCurrent(in: self.session) else { return }
            errorMessage = "대표 말씀을 동기화하지 못했습니다."
        }
    }

    func syncSelectedWritingPlanPreference(
        selectionStore: WritingPlanSelectionStore,
        for user: User?
    ) async {
        guard let user, let session, session.userID == user.uid, session.isCurrent(in: self.session) else { return }

        if let remotePlanId = normalizedOptionalString(profile?.selectedWritingPlanId) {
            selectionStore.applyRemoteSelection(remotePlanId, session: session)
            return
        }

        if let localPlanId = normalizedOptionalString(selectionStore.selectedPlanId) {
            await updateSelectedWritingPlanId(localPlanId, for: user)
        }
    }

    func updateSelectedWritingPlanId(_ planId: String?, for user: User?) async {
        guard let user, let session, session.userID == user.uid, session.isCurrent(in: self.session) else { return }

        let normalizedPlanId = normalizedOptionalString(planId)
        errorMessage = nil

        do {
            let updatedProfile = try await service.updateSelectedWritingPlanId(normalizedPlanId, for: user)
            guard session.isCurrent(in: self.session) else { return }
            profile = updatedProfile
        } catch {
            guard session.isCurrent(in: self.session) else { return }
            errorMessage = "선택한 필사 플랜을 동기화하지 못했습니다."
        }
    }

    func setSession(_ next: AccountSession?) {
        guard next != session else { return }
        session = next
        profile = nil
        isLoadingProfile = false
        isSaving = false
        errorMessage = nil
        loadedUserID = nil
    }

    private func reconcileFavoriteVerseId(in remoteProfile: UserProfile, for user: User, session: AccountSession) async throws -> UserProfile {
        let remoteVerseId = normalizedOptionalString(remoteProfile.favoriteVerseId)
        let localVerseId = defaults.string(forKey: favoriteVerseStorageKey(userID: user.uid))
            .flatMap(normalizedOptionalString)

        if let remoteVerseId {
            persistFavoriteVerseId(remoteVerseId, userID: user.uid)
            return remoteProfile
        }

        if let localVerseId {
            let updatedProfile = try await service.updateFavoriteVerseId(localVerseId, for: user)
            guard session.isCurrent(in: self.session) else { throw CancellationError() }
            persistFavoriteVerseId(localVerseId, userID: user.uid)
            return updatedProfile
        }

        return remoteProfile
    }

    private func persistFavoriteVerseId(_ verseId: String?, userID: String) {
        let key = favoriteVerseStorageKey(userID: userID)
        if let verseId = normalizedOptionalString(verseId) {
            defaults.set(verseId, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private func favoriteVerseStorageKey(userID: String) -> String {
        "favoriteVerseId_\(userID)"
    }

    private func normalizedOptionalString(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
