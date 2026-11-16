import FirebaseAuth
import SwiftData
import SwiftUI

struct PrayerPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.section) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, AppSpacing.screenHorizontal)
                .padding(.top, AppSpacing.medium)
                .padding(.bottom, AppSpacing.tabBarBottomPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.background)
    }
}

struct PrayerHomeView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var sync: PrayerSyncCoordinator
    @Environment(\.modelContext) private var db
    @Query(sort: \PrayerTopic.updatedAt, order: .reverse) private var topics: [PrayerTopic]
    @Query(sort: \PrayerWritingRecord.completedAt, order: .reverse) private var allRecords: [PrayerWritingRecord]
    @Query(sort: \PrayerDraft.updatedAt, order: .reverse) private var drafts: [PrayerDraft]
    @State private var addingTopic = false
    private var uid: String? { auth.currentUser?.uid }
    private var records: [PrayerWritingRecord] { allRecords.records(for: uid) }
    private var activeTopics: [PrayerTopic] {
        topics.filter { $0.ownerUserId == uid && !$0.pendingDeletion && $0.status == PrayerTopicStatus.praying.rawValue }
    }

    var body: some View {
        PrayerPage {
            Text("오늘도 하나님께 마음을 전해보세요.")
                .foregroundStyle(AppColors.textSecondary)
            GardenCard {
                VStack(alignment: .leading, spacing: AppSpacing.medium) {
                    Label("오늘의 기도", systemImage: "hands.sparkles")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.scriptureAccent)
                    Text("오늘은 어떤 마음을 하나님께 전하고 싶나요?")
                        .font(.title2.weight(.semibold)).foregroundStyle(AppColors.gardenDeep)
                    NavigationLink { PrayerComposerView() } label: {
                        GardenPrimaryButtonLabel(title: "자유롭게 기도하기", icon: "hands.sparkles")
                    }
                    NavigationLink { PrayerComposerView(pickScripture: true) } label: {
                        Label("말씀으로 기도하기", systemImage: "book")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 46)
                            .background(AppColors.surfaceSecondary, in: Capsule())
                    }
                }
            }

            if let draft = drafts.first(where: { draft in
                draft.owner == uid && draft.entry != nil &&
                    (draft.recordID == nil || records.contains { $0.id == draft.recordID })
            }), let entry = draft.entry {
                NavigationLink {
                    PrayerComposerView(record: records.first { $0.id == draft.recordID }, draft: draft)
                } label: {
                    GardenCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("이어서 기도하기", systemImage: "pencil.line").font(.subheadline)
                            Text(entry.title.isEmpty ? "나의 기도" : entry.title).font(.headline)
                            if !entry.body.isEmpty { Text(entry.body).lineLimit(2).foregroundStyle(AppColors.textSecondary) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .id(draft.id)
                .contextMenu {
                    Button("초안 삭제", role: .destructive) {
                        db.delete(draft)
                        do { try db.save() } catch { db.rollback(); sync.notice = "초안을 삭제하지 못했어요." }
                    }
                }
            }

            VStack(alignment: .leading, spacing: AppSpacing.small) {
                HStack {
                    Text("나의 기도 제목").font(AppTypography.sectionTitle)
                    Spacer()
                    NavigationLink("전체 보기") { PrayerTopicsView() }
                }
                if activeTopics.isEmpty {
                    Text("계속 마음에 두고 기도할 제목을 남겨보세요.").foregroundStyle(AppColors.textSecondary)
                }
                ForEach(activeTopics.prefix(3)) { topic in
                    NavigationLink { PrayerTopicDetail(topic: topic) } label: {
                        PrayerTopicRow(topic: topic, recent: records.first { $0.prayerContext.topicID == topic.id }?.completedAt)
                    }
                }
                Button { addingTopic = true } label: { Label("새 기도 제목 추가", systemImage: "plus.circle") }
                    .frame(minHeight: 44)
            }
            VStack(alignment: .leading, spacing: AppSpacing.small) {
                HStack {
                    Text("기도의 기록").font(AppTypography.sectionTitle)
                    Spacer()
                    NavigationLink("전체 기록") { PrayerWritingHistoryView() }
                }
                if records.isEmpty { Text("아멘으로 마친 기도가 이곳에 모여요.").foregroundStyle(AppColors.textSecondary) }
                ForEach(records.prefix(3)) { PrayerRecordLink(record: $0) }
            }
            if let notice = sync.notice {
                Text(notice).font(.footnote)
                Button("다시 동기화") { if let uid { sync.schedule(uid, db) } }
            }
        }
        .navigationTitle("기도")
        .tint(AppColors.gardenDeep)
        .sheet(isPresented: $addingTopic) { NavigationStack { PrayerTopicEditor() } }
        .task(id: uid) {
            sync.seedDefaultTemplatesIfNeeded(modelContext: db)
            await sync.syncForAuthenticatedUser(userID: uid, modelContext: db)
        }
    }
}
