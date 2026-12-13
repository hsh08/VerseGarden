import FirebaseAuth
import SwiftData
import SwiftUI
import UIKit

@MainActor
enum GardenCompletionSnapshot {
    static func achievement(context: ModelContext, qt: QTStore, owner: String, activityLog: [GardenActivity] = []) -> GardenAchievement? {
        guard Auth.auth().currentUser?.uid == owner, qt.session?.userID == owner,
              AccountDataAccess.isAllowed(owner),
              let writing = try? context.fetch(FetchDescriptor<WritingRecord>()),
              let prayers = try? context.fetch(FetchDescriptor<PrayerWritingRecord>()) else { return nil }
        return GardenAchievement(activities: GardenActivityTimelineBuilder.mergedActivities(
            writingRecords: writing.records(for: owner), prayerRecords: prayers.records(for: owner),
            qtRecords: qt.records, activityLog: activityLog))
    }
}

struct GardenCelebrationHost: ViewModifier {
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var qt: QTStore
    @EnvironmentObject private var likes: LikedVerseStore
    @EnvironmentObject private var log: GardenActivityStore
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var pending: GardenLocalCompletion?
    @State private var ticket: CelebrationTicket?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: GardenLocalCompletion.notification)) { event in
                guard let completion = event.object as? GardenLocalCompletion,
                      !completion.wasComplete, completion.owner == auth.currentUser?.uid,
                      Calendar.current.isDateInToday(completion.date) else { return }
                pending = completion
            }
            .task(id: pending?.date) {
                guard let pending, let session = likes.session else { return }
                // Let the saving screen finish its dismissal before presenting.
                do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
                while hasPresentedModal || scenePhase != .active {
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                    guard session.isCurrent(in: likes.session) else { return }
                }
                guard session.isCurrent(in: likes.session), Calendar.current.isDateInToday(pending.date),
                      let snapshot = GardenCompletionSnapshot.achievement(context: context, qt: qt, owner: pending.owner, activityLog: log.activities),
                      snapshot.isComplete(on: pending.date) else { self.pending = nil; return }
                guard GardenBloomLedger(defaults: .standard).claim(owner: pending.owner, date: pending.date) else {
                    self.pending = nil
                    return
                }
                let merged = GardenAchievement(activities: snapshot.activities
                    + likes.getLikedVerseRecords().map { GardenActivity(type: .verseLiked, title: "", createdAt: $0.createdAt) })
                ticket = CelebrationTicket(data: GardenShareData(ownerID: pending.owner, achievement: merged, date: pending.date, month: pending.date))
                self.pending = nil
            }
            .onChange(of: likes.session) { _, _ in pending = nil; ticket = nil }
            .fullScreenCover(item: $ticket) { ticket in
                NavigationStack { GardenCelebrationView(data: ticket.data) }
            }
    }

    private var hasPresentedModal: Bool {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter(\.isKeyWindow).contains { $0.rootViewController?.presentedViewController != nil }
    }
}
private struct CelebrationTicket: Identifiable {
    let id = UUID()
    let data: GardenShareData
}

struct GardenCelebrationSummary {
    let date: Date
    let activityDays: Int
    let completeDays: Int
}

struct GardenCelebrationView: View {
    let summary: GardenCelebrationSummary
    let shareData: GardenShareData?
    var replay: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = 0
    @State private var showingPreviewNotice = false

    init(data: GardenShareData) {
        summary = GardenCelebrationSummary(date: data.date,
            activityDays: data.achievement.streak(through: data.date),
            completeDays: data.achievement.streak(complete: true, through: data.date))
        shareData = data
    }

    init(preview summary: GardenCelebrationSummary, replay: @escaping () -> Void) {
        self.summary = summary
        self.shareData = nil
        self.replay = replay
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 6) {
                    Text("VerseGarden").font(.title3.bold())
                    Text(summary.date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "ko_KR"))))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                GardenBloomIllustration(stage: stage)
                    .scaleEffect(0.8)
                    .frame(height: 168)
                VStack(spacing: 10) {
                    Text("오늘도 꽃이 피었어요!").font(.title2.bold())
                    Text("말씀과 기도로 하루를 채웠어요.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .opacity(stage >= 7 ? 1 : 0)
                .accessibilityHidden(stage < 7)
                HStack(alignment: .top, spacing: 12) {
                    completionBadge("필사", icon: "pencil.line")
                    completionBadge("기도", icon: "hands.sparkles.fill")
                    completionBadge("QT", icon: "sun.max.fill")
                }
                .opacity(stage >= 8 ? 1 : 0)
                .accessibilityHidden(stage < 8)
                HStack(alignment: .top, spacing: 12) {
                    streakTile("연속 활동", days: summary.activityDays)
                    streakTile("연속 전체 달성", days: summary.completeDays)
                }
                .opacity(stage >= 9 ? 1 : 0)
                .accessibilityHidden(stage < 9)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .background(AppColors.scripturePaper.ignoresSafeArea())
        .foregroundStyle(AppColors.gardenDeep)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if let shareData {
                    NavigationLink {
                        GardenShareView(data: shareData)
                    } label: {
                        GardenActionButtonLabel(title: "오늘의 기록 공유하기", icon: "square.and.arrow.up", primary: true)
                    }
                } else {
                    Button { showingPreviewNotice = true } label: {
                        GardenActionButtonLabel(title: "오늘의 기록 공유하기", icon: "square.and.arrow.up", primary: true)
                    }
                }
                Button { dismiss() } label: {
                    GardenActionButtonLabel(title: "닫기", icon: "xmark", primary: false)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(AppColors.scripturePaper)
            .opacity(stage >= 9 ? 1 : 0)
            .allowsHitTesting(stage >= 9)
            .accessibilityHidden(stage < 9)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if let replay { Button("다시 재생", action: replay) }
                else if stage < 9 { Button("건너뛰기", action: finishAnimation) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("축하 화면 닫기")
            }
        }
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .tabBar)
        .task(id: reduceMotion) {
            guard !reduceMotion else { stage = 9; return }
            let delays: [Double] = [0.10, 0.15, 0.30, 0.25, 0.20, 0.20, 0.55, 0.20, 0.25]
            for (index, delay) in delays.enumerated() {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard stage < 9 else { return }
                withAnimation(.easeOut(duration: index == 1 ? 0.40 : 0.25)) { stage = index + 1 }
            }
            if shareData != nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        }
        .alert("QA 미리보기", isPresented: $showingPreviewNotice) {
            Button("확인") {}
        } message: {
            Text("실제 기록을 공유하려면 정원 탭의 공유 화면을 이용해 주세요.")
        }
    }

    private func finishAnimation() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { stage = 9 }
    }

    private func completionBadge(_ title: String, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .frame(width: 52, height: 52)
                .background(GardenTheme.softFill, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption).background(AppColors.scripturePaper, in: Circle())
                }
            Text(title).font(.subheadline.weight(.semibold))
            Text("완료").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func streakTile(_ title: String, days: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(days)").font(.system(size: 34, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("일").font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(GardenTheme.softFill)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium))
    }
}
