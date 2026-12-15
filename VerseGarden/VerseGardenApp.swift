import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import SwiftData
import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if DEBUG
        print("✅ AppDelegate didFinishLaunching")
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.environment["VG_ACCOUNT_DELETION_EMULATOR"] == "1" {
            let options = FirebaseOptions(googleAppID: "1:123456789:ios:123456789abcdef", gcmSenderID: "123456789")
            options.projectID = "demo-versegarden-deletion-phase1"
            options.apiKey = "fake-api-key-for-emulator-only"
            FirebaseApp.configure(options: options)
            Auth.auth().useEmulator(withHost: "127.0.0.1", port: 39099)
            Firestore.firestore().useEmulator(withHost: "127.0.0.1", port: 38080)
            let settings = Firestore.firestore().settings
            settings.isSSLEnabled = false // Loopback Emulator uses plaintext gRPC; production settings unchanged.
            settings.cacheSettings = MemoryCacheSettings()
            Firestore.firestore().settings = settings
            Functions.functions(region: "us-central1").useEmulator(withHost: "127.0.0.1", port: 35001)
        } else { FirebaseApp.configure() }
        #else
        FirebaseApp.configure()
        #endif
        #if DEBUG
        print("✅ Firebase configured")
        #endif
        return true
    }
}

@main
struct VerseGardenApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            AppSceneRootView()
        }
        .modelContainer(for: [
            BibleVerse.self,
            WritingRecord.self,
            MyVerseList.self,
            MyVerseListItem.self,
            ScriptureWritingPlan.self,
            PlanDayAssignment.self,
            PrayerTopic.self,
            PrayerDraft.self,
            PrayerTemplate.self,
            PrayerWritingRecord.self
        ])
    }
}

private struct AppSceneRootView: View {
    @StateObject private var deletion = AccountDeletionCoordinator()
    @Environment(\.modelContext) private var deletionContext
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var syncCoordinator = WritingRecordSyncCoordinator()
    @StateObject private var verseListSyncCoordinator = VerseListSyncCoordinator()
    @StateObject private var prayerSyncCoordinator = PrayerSyncCoordinator()
    @StateObject private var writingPlanSyncCoordinator = WritingPlanSyncCoordinator()
    @StateObject private var likedVerseSyncCoordinator = LikedVerseSyncCoordinator()
    @StateObject private var qtRecordSyncCoordinator = QTRecordSyncCoordinator()
    @StateObject private var userProfileStore = UserProfileStore()
    @StateObject private var reminderScheduler = ReminderScheduler()
    @StateObject private var likedVerseStore = LikedVerseStore()
    @StateObject private var gardenActivityStore = GardenActivityStore()
    @StateObject private var qtStore = QTStore()
    @StateObject private var todayQuietTimeContentStore = TodayQuietTimeContentStore()
    @StateObject private var writingPlanSelectionStore = WritingPlanSelectionStore()
    @StateObject private var communityStore = CommunityStore()
    @StateObject private var communityQTSubmissionCoordinator = CommunityQTSubmissionCoordinator()
    @StateObject private var deepLinkRouter = VerseGardenDeepLinkRouter()

    var body: some View {
        AppRootView()
            .environmentObject(deletion)
            .environmentObject(authViewModel)
            .environmentObject(syncCoordinator)
            .environmentObject(verseListSyncCoordinator)
            .environmentObject(prayerSyncCoordinator)
            .environmentObject(writingPlanSyncCoordinator)
            .environmentObject(likedVerseSyncCoordinator)
            .environmentObject(qtRecordSyncCoordinator)
            .environmentObject(userProfileStore)
            .environmentObject(reminderScheduler)
            .environmentObject(likedVerseStore)
            .environmentObject(gardenActivityStore)
            .environmentObject(qtStore)
            .environmentObject(todayQuietTimeContentStore)
            .environmentObject(writingPlanSelectionStore)
            .environmentObject(communityStore)
            .environmentObject(communityQTSubmissionCoordinator)
            .environmentObject(deepLinkRouter)
            .task {
                deletion.restore(context: deletionContext)
                configureStoreSyncCallbacks()
                authViewModel.startAuthStateListener()
                await reminderScheduler.refreshAuthorizationStatus()
            }
            // A new publisher subscription can replay the UID when stopSync publishes.
            .onChange(of: authViewModel.currentUser?.uid, initial: true) { _, userID in
                deletion.observeRemoteDeletion(uid: userID)
                let accessibleID = userID.flatMap { AccountDataAccess.isAllowed($0) ? $0 : nil }
                writingPlanSyncCoordinator.stopSync()
                verseListSyncCoordinator.stopSync()
                qtStore.setActiveUserID(accessibleID)
                communityQTSubmissionCoordinator.setActiveUserID(accessibleID)
                let session = qtStore.session
                if likedVerseStore.session != session { likedVerseSyncCoordinator.sessionChanged() }
                likedVerseStore.setSession(session)
                userProfileStore.setSession(session)
                communityStore.setSession(session)
                todayQuietTimeContentStore.setSession(session)
                gardenActivityStore.setActiveUserID(accessibleID)
                writingPlanSelectionStore.setSession(session)
            }
            .onChange(of: deletion.blockedUIDs) { _, blocked in
                guard let uid = authViewModel.currentUser?.uid, blocked.contains(uid) else { return }
                syncCoordinator.stopSync()
                verseListSyncCoordinator.stopSync()
                prayerSyncCoordinator.stopSync()
                writingPlanSyncCoordinator.stopSync()
                likedVerseSyncCoordinator.sessionChanged()
                qtStore.setActiveUserID(nil)
                likedVerseStore.setSession(nil)
                userProfileStore.setSession(nil)
                communityStore.setSession(nil)
                todayQuietTimeContentStore.setSession(nil)
                gardenActivityStore.setActiveUserID(nil)
                writingPlanSelectionStore.setSession(nil)
                communityQTSubmissionCoordinator.setActiveUserID(nil)
            }
            .onOpenURL { url in
                deepLinkRouter.handle(url)
            }
    }

    private func configureStoreSyncCallbacks() {
        syncCoordinator.garden = gardenActivityStore
        prayerSyncCoordinator.garden = gardenActivityStore
        likedVerseStore.onLikeChanged = { [weak store = likedVerseStore, coordinator = likedVerseSyncCoordinator] record, liked, session in
            Task { @MainActor in
                guard let store else { return }
                await coordinator.syncChange(record, isLiked: liked, session: session, store: store)
            }
        }

        qtStore.onRecordChanged = { record, session in
            Task { @MainActor in
                await qtRecordSyncCoordinator.uploadRecord(
                    record,
                    session: session,
                    store: qtStore
                )
            }
        }

        writingPlanSelectionStore.onSelectionChanged = { selectedPlanId in
            guard let session = userProfileStore.session, let user = authViewModel.currentUser,
                  session.userID == user.uid else { return }
            Task { @MainActor in
                guard session.isCurrent(in: userProfileStore.session) else { return }
                await userProfileStore.updateSelectedWritingPlanId(
                    selectedPlanId,
                    for: user
                )
            }
        }
    }
}

private struct AppRootView: View {
    @EnvironmentObject private var deletion: AccountDeletionCoordinator
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var syncCoordinator: WritingRecordSyncCoordinator
    @EnvironmentObject private var verseListSyncCoordinator: VerseListSyncCoordinator
    @EnvironmentObject private var prayerSyncCoordinator: PrayerSyncCoordinator
    @EnvironmentObject private var writingPlanSyncCoordinator: WritingPlanSyncCoordinator
    @EnvironmentObject private var likedVerseSyncCoordinator: LikedVerseSyncCoordinator
    @EnvironmentObject private var qtRecordSyncCoordinator: QTRecordSyncCoordinator
    @EnvironmentObject private var userProfileStore: UserProfileStore
    @EnvironmentObject private var likedVerseStore: LikedVerseStore
    @EnvironmentObject private var qtStore: QTStore
    @EnvironmentObject private var writingPlanSelectionStore: WritingPlanSelectionStore
    @EnvironmentObject private var communityStore: CommunityStore
    @EnvironmentObject private var todayQuietTimeContentStore: TodayQuietTimeContentStore
    @EnvironmentObject private var communityQTSubmissionCoordinator: CommunityQTSubmissionCoordinator
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \MyVerseListItem.updatedAt, order: .reverse) private var widgetVerseItems: [MyVerseListItem]
    @State private var lastForegroundSyncAt: Date?
    @State private var isRunningRootSync = false
    @State private var pendingLoginSync = false

    var body: some View {
        Group {
            if let ticket = deletion.presentation(for: authViewModel.currentUser?.uid) {
                NavigationStack { AccountDeletionView(ticket: ticket) }
            } else if let uid = authViewModel.currentUser?.uid, deletion.blockedUIDs.contains(uid) {
                RemoteAccountDeletionView()
            } else if authViewModel.isLoading && !authViewModel.isLoggedIn && authViewModel.isFirebaseConfigured {
                ProgressView("인증 상태를 확인하는 중...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            } else if authViewModel.isLoggedIn {
                authenticatedContent
            } else {
                AuthView()
            }
        }
        .task(id: likedVerseStore.session) {
            guard !Task.isCancelled else { return }
            if let currentUser = authViewModel.currentUser {
                await performUserDataSync(for: currentUser, force: true)
            } else {
                syncCoordinator.stopSync()
                verseListSyncCoordinator.stopSync()
                prayerSyncCoordinator.stopSync()
                writingPlanSyncCoordinator.stopSync()
                WidgetPayloadWriter.refresh(userID: nil, savedVerseItems: [])
            }
        }
        .task(id: likedVerseStore.session) {
            guard let session = likedVerseStore.session else { return }
            await likedVerseSyncCoordinator.syncForAuthenticatedUser(session: session, store: likedVerseStore)
        }
        .task(id: qtStore.session) {
            guard let session = qtStore.session else { return }
            await qtRecordSyncCoordinator.syncForAuthenticatedUser(userID: session.userID, store: qtStore)
            guard !Task.isCancelled, qtStore.isCurrent(session) else { return }
            await communityQTSubmissionCoordinator.flushPending(userID: session.userID, store: qtStore)
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, let currentUser = authViewModel.currentUser else { return }
            Task {
                await communityQTSubmissionCoordinator.flushPending(
                    userID: currentUser.uid,
                    store: qtStore
                )
                await performUserDataSync(for: currentUser, force: false)
            }
        }
    }

    private func performUserDataSync(for currentUser: User, force: Bool) async {
        guard !Task.isCancelled, Auth.auth().currentUser?.uid == currentUser.uid else { return }
        guard !isRunningRootSync else {
            if force { pendingLoginSync = true }
            return
        }

        if !force,
           let lastForegroundSyncAt,
           Date().timeIntervalSince(lastForegroundSyncAt) < 60 {
            return
        }

        isRunningRootSync = true
        defer {
            isRunningRootSync = false
            lastForegroundSyncAt = Date()
            if pendingLoginSync {
                pendingLoginSync = false
                if let latestUser = authViewModel.currentUser {
                    Task { await performUserDataSync(for: latestUser, force: true) }
                }
            }
        }

        guard let session = likedVerseStore.session, session.userID == currentUser.uid else { return }

        var isCurrentLogin: Bool {
            !Task.isCancelled && session.isCurrent(in: likedVerseStore.session)
        }
        await userProfileStore.syncProfile(for: currentUser)
        guard isCurrentLogin else { return }
        await communityStore.load(for: currentUser.uid, force: force)
        guard isCurrentLogin else { return }
        await todayQuietTimeContentStore.loadTodayIfNeeded(
            community: communityStore.currentCommunity,
            force: force
        )
        guard isCurrentLogin else { return }
        await userProfileStore.syncSelectedWritingPlanPreference(
            selectionStore: writingPlanSelectionStore,
            for: currentUser
        )
        guard isCurrentLogin else { return }
        if !force {
            await likedVerseSyncCoordinator.syncForAuthenticatedUser(session: session, store: likedVerseStore)
            await qtRecordSyncCoordinator.syncForAuthenticatedUser(userID: currentUser.uid, store: qtStore)
            await communityQTSubmissionCoordinator.flushPending(userID: currentUser.uid, store: qtStore)
        }
        await syncCoordinator.syncForAuthenticatedUser(
            userID: currentUser.uid,
            modelContext: modelContext
        )
        await verseListSyncCoordinator.syncForAuthenticatedUser(
            userID: currentUser.uid,
            modelContext: modelContext
        )
        prayerSyncCoordinator.seedDefaultTemplatesIfNeeded(modelContext: modelContext)
        await prayerSyncCoordinator.syncForAuthenticatedUser(
            userID: currentUser.uid,
            modelContext: modelContext
        )
        await writingPlanSyncCoordinator.syncForAuthenticatedUser(
            userID: currentUser.uid,
            modelContext: modelContext
        )
        guard isCurrentLogin else { return }
        WidgetPayloadWriter.refresh(
            userID: currentUser.uid,
            savedVerseItems: widgetVerseItems
        )
    }

    @ViewBuilder
    private var authenticatedContent: some View {
        if !userProfileStore.hasResolvedProfile(for: authViewModel.currentUser?.uid) || userProfileStore.isLoadingProfile {
            ProgressView("프로필 정보를 불러오는 중...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
        } else if let currentUser = authViewModel.currentUser,
                  let profile = userProfileStore.profile {
            if profile.onboardingCompleted {
                RootTabView().id(currentUser.uid)
            } else {
                OnboardingView {
                    await userProfileStore.completeOnboarding(
                        selectedTopics: $0,
                        favoriteVerse: $1,
                        for: currentUser
                    )
                }
            }
        } else {
            AuthView()
        }
    }
}

struct RootTabView: View {
    @EnvironmentObject private var deepLinkRouter: VerseGardenDeepLinkRouter
    @State private var selectedTab: AppTab = .home
    @State private var versePath = NavigationPath()
    @State private var prayerPath = NavigationPath()
    @State private var prayerRoot = UUID()
    @State private var prayerRouting = PrayerRouting()

    init() {
        Self.configureTabBarAppearance()
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $versePath) {
                VerseView()
                    .navigationDestination(for: VerseNavigationDestination.self) { destination in
                        switch destination {
                        case .detail(let verse):
                            VerseDetailView(verse: verse)
                        case .write(let verse):
                            WriteView(localVerse: verse)
                        }
                    }
            }
            .tag(AppTab.verse)
            .tabItem {
                Label("성경", systemImage: "book.closed.fill")
            }

            NavigationStack(path: $prayerPath) {
                PrayerHomeView()
                    .navigationDestination(for: PrayerVerseRoute.self) { route in
                        PrayerComposerView(verse: route.verse)
                    }
            }
            .id(prayerRoot)
            .tag(AppTab.prayer)
            .tabItem {
                Label("기도", systemImage: "hands.sparkles")
            }

            NavigationStack {
                HomeView()
            }
            .tag(AppTab.home)
            .tabItem {
                Label("홈", systemImage: "house.fill")
            }

            NavigationStack {
                GardenView()
            }
            .tag(AppTab.garden)
            .tabItem {
                Label("정원", systemImage: "square.grid.3x3")
            }

            NavigationStack {
                ProfileView()
            }
            .tag(AppTab.profile)
            .tabItem {
                Label("프로필", systemImage: "person")
            }
        }
        .modifier(GardenCelebrationHost())
        .environment(\.prayerRouting, prayerRouting)
        .onChange(of: prayerRouting.destination) { _, destination in
            guard let destination else { return }
            prayerRouting.destination = nil
            switch destination {
            case .compose(let verse):
                prayerRoot = UUID()
                prayerPath = NavigationPath()
                prayerPath.append(PrayerVerseRoute(verse: verse))
                selectedTab = .prayer
            case .home:
                prayerPath = NavigationPath()
                prayerRoot = UUID()
                selectedTab = .prayer
            case .scripture(let id):
                openVerse(verseID: id) { .detail($0) }
            }
        }
        .tint(GardenTheme.secondary)
        .task {
            consumePendingDeepLink()
        }
        .onReceive(deepLinkRouter.$pendingDeepLink) { _ in
            consumePendingDeepLink()
        }
    }

    private static func configureTabBarAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        appearance.backgroundColor = UIColor(AppColors.cardBackground).withAlphaComponent(0.74)
        appearance.shadowColor = UIColor(AppColors.deepGreen).withAlphaComponent(0.08)
        appearance.selectionIndicatorImage = tabSelectionIndicatorImage()

        configureItemAppearance(appearance.stackedLayoutAppearance)
        configureItemAppearance(appearance.inlineLayoutAppearance)
        configureItemAppearance(appearance.compactInlineLayoutAppearance)

        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
        UITabBar.appearance().tintColor = UIColor(AppColors.deepGreen)
        UITabBar.appearance().unselectedItemTintColor = UIColor(AppColors.secondaryText).withAlphaComponent(0.74)
    }

    private static func configureItemAppearance(_ itemAppearance: UITabBarItemAppearance) {
        itemAppearance.normal.iconColor = UIColor(AppColors.secondaryText).withAlphaComponent(0.74)
        itemAppearance.normal.titleTextAttributes = [
            .foregroundColor: UIColor(AppColors.secondaryText).withAlphaComponent(0.74),
            .font: UIFont.systemFont(ofSize: 11, weight: .semibold)
        ]

        itemAppearance.selected.iconColor = UIColor(AppColors.deepGreen)
        itemAppearance.selected.titleTextAttributes = [
            .foregroundColor: UIColor(AppColors.deepGreen),
            .font: UIFont.systemFont(ofSize: 11, weight: .semibold)
        ]
    }

    private static func tabSelectionIndicatorImage() -> UIImage {
        let size = CGSize(width: 64, height: 46)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor(AppColors.sageGreen).withAlphaComponent(0.18).setFill()
            UIBezierPath(
                roundedRect: CGRect(x: 3, y: 4, width: size.width - 6, height: size.height - 8),
                cornerRadius: 23
            ).fill()
        }
        return image.resizableImage(
            withCapInsets: UIEdgeInsets(top: 22, left: 22, bottom: 22, right: 22),
            resizingMode: .stretch
        )
    }

    private func consumePendingDeepLink() {
        guard let deepLink = deepLinkRouter.consumePendingDeepLink() else { return }

        switch deepLink {
        case .profile:
            selectedTab = .profile
        case .today:
            selectedTab = .home
        case .favorite:
            selectedTab = .verse
        case .verse(let verseID):
            openVerse(verseID: verseID) { .detail($0) }
        case .write(let verseID):
            openVerse(verseID: verseID) { .write($0) }
        }
    }

    private func openVerse(
        verseID: String,
        destination: @escaping (LocalBibleVerse) -> VerseNavigationDestination
    ) {
        guard let verse = BibleDataService.shared.getVerse(id: verseID) else {
            selectedTab = .verse
            return
        }

        selectedTab = .verse
        versePath = NavigationPath()
        DispatchQueue.main.async {
            versePath.append(destination(verse))
        }
    }
}

private enum VerseNavigationDestination: Hashable {
    case detail(LocalBibleVerse)
    case write(LocalBibleVerse)
}

private enum AppTab {
    case verse
    case prayer
    case home
    case garden
    case profile
}


private struct PrayerVerseRoute: Hashable {
    let verse: LocalBibleVerse
}

@Observable
final class PrayerRouting {
    enum Destination: Equatable {
        case compose(LocalBibleVerse)
        case home
        case scripture(String)
    }
    var destination: Destination?
}

extension EnvironmentValues {
    @Entry var prayerRouting: PrayerRouting?
}
