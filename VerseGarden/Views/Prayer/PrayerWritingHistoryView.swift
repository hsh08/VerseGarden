import FirebaseAuth
import SwiftData
import SwiftUI

struct PrayerRecordLink: View {
    let record: PrayerWritingRecord
    var body: some View {
        NavigationLink { PrayerRecordDetail(record: record) } label: {
            GardenCard {
                VStack(alignment: .leading, spacing: 7) {
                    Text(record.completedAt.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "ko_KR"))))
                        .font(.caption).foregroundStyle(AppColors.scriptureAccent)
                    Text(record.displayTitle).font(.headline)
                    Text(record.userText.isEmpty ? "마음으로 드린 기도" : record.userText)
                        .font(.subheadline).foregroundStyle(AppColors.textSecondary).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.buttonStyle(.plain)
    }
}

struct PrayerWritingHistoryView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @Query(sort: \PrayerWritingRecord.completedAt, order: .reverse) private var records: [PrayerWritingRecord]
    var body: some View {
        PrayerPage {
            let mine = records.records(for: auth.currentUser?.uid)
            if mine.isEmpty { Text("아멘으로 마친 기도가 이곳에 모여요.") }
            ForEach(mine) { PrayerRecordLink(record: $0) }
        }.navigationTitle("기도의 기록")
    }
}

struct PrayerRecordDetail: View {
    let record: PrayerWritingRecord
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var sync: PrayerSyncCoordinator
    @Environment(\.modelContext) private var db
    @Environment(\.dismiss) private var dismiss
    @Environment(\.prayerRouting) private var prayerRouting
    var beforeReading: (() -> Void)? = nil
    var afterDeletion: (() -> Void)? = nil
    @Query(sort: \PrayerDraft.updatedAt, order: .reverse) private var drafts: [PrayerDraft]
    @State private var confirmDelete = false

    var body: some View {
        let info = record.prayerContext
        PrayerPage {
            if !record.pendingDeletion && record.ownerUserId == auth.currentUser?.uid {
                Text(record.completedAt.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "ko_KR")))).foregroundStyle(AppColors.scriptureAccent)
                Text(record.displayTitle).font(.title.bold())
                if let topic = info.topicTitle { Label(topic, systemImage: "bookmark") }
                GardenCard { Text(record.userText.isEmpty ? "마음으로 드린 기도" : record.userText).lineSpacing(6) }
                if !record.originalText.isEmpty {
                    GardenCard { VStack(alignment: .leading) { Text("참고 기도문").font(.headline); Text(record.originalText) } }
                }
                if let verse = info.scripture {
                    Button { beforeReading?(); prayerRouting?.destination = .scripture(verse.id) } label: {
                        GardenCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(verse.reference, systemImage: "book").font(.headline)
                                Text(verse.text).foregroundStyle(AppColors.textPrimary)
                                Text("성경에서 읽기").font(.footnote)
                            }
                        }
                    }
                }
                if info.sermonTitle != nil || info.sermonNote != nil || info.sermonDate != nil {
                    GardenCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(info.sermonTitle ?? "설교 메모", systemImage: "text.book.closed").font(.headline)
                            if let date = info.sermonDate { Text(date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "ko_KR")))).font(.caption) }
                            if let note = info.sermonNote { Text(note) }
                        }
                    }
                }
                NavigationLink("기도 기록 수정") {
                    PrayerComposerView(record: record, draft: drafts.first {
                        $0.owner == record.ownerUserId && $0.recordID == record.id
                    })
                }
                Button("기록 삭제", role: .destructive) { confirmDelete = true }
            }
        }.navigationTitle("기도 기록")
        .alert("이 기도 기록을 삭제할까요?", isPresented: $confirmDelete) {
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) {
                if sync.remove(record, owner: auth.currentUser?.uid, context: db) {
                    if let afterDeletion { afterDeletion() } else { dismiss() }
                }
            }
        }
    }
}
