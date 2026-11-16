import FirebaseAuth
import SwiftData
import SwiftUI

struct PrayerTopicRow: View {
    let topic: PrayerTopic
    let recent: Date?
    var body: some View {
        GardenCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(PrayerTopicStatus(rawValue: topic.status)?.title ?? topic.status)
                    .font(.caption.weight(.medium)).foregroundStyle(AppColors.scriptureAccent)
                Text(topic.title).font(.headline)
                if !topic.note.isEmpty { Text(topic.note).foregroundStyle(AppColors.textSecondary).lineLimit(2) }
                Text(recent.map { "최근 기도 · " + $0.formatted(.dateTime.year().month().day().locale(Locale(identifier: "ko_KR"))) } ?? "첫 기도를 기다리고 있어요")
                    .font(.caption).foregroundStyle(AppColors.textSecondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct PrayerTopicsView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @Query(sort: \PrayerTopic.updatedAt, order: .reverse) private var topics: [PrayerTopic]
    @Query(sort: \PrayerWritingRecord.completedAt, order: .reverse) private var records: [PrayerWritingRecord]
    @State private var adding = false

    var body: some View {
        PrayerPage {
            ForEach(topics.filter { $0.ownerUserId == auth.currentUser?.uid && !$0.pendingDeletion }) { topic in
                NavigationLink { PrayerTopicDetail(topic: topic) } label: {
                    PrayerTopicRow(topic: topic, recent: records.records(for: auth.currentUser?.uid)
                        .first { $0.prayerContext.topicID == topic.id }?.completedAt)
                }
            }
            Button("새 기도 제목 추가") { adding = true }.buttonStyle(.bordered)
        }.navigationTitle("나의 기도 제목")
        .sheet(isPresented: $adding) { NavigationStack { PrayerTopicEditor() } }
    }
}

struct PrayerTopicDetail: View {
    let topic: PrayerTopic
    @EnvironmentObject private var auth: AuthViewModel
    @Query(sort: \PrayerWritingRecord.completedAt, order: .reverse) private var records: [PrayerWritingRecord]
    @EnvironmentObject private var sync: PrayerSyncCoordinator
    @Environment(\.modelContext) private var db
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var editing = false
    var body: some View {
        let timeline = records.records(for: auth.currentUser?.uid).filter { $0.prayerContext.topicID == topic.id }
        PrayerPage {
            PrayerTopicRow(topic: topic, recent: timeline.first?.completedAt)
            NavigationLink { PrayerComposerView(topic: topic) } label: {
                GardenPrimaryButtonLabel(title: "이 제목으로 기도하기", icon: "hands.sparkles")
            }
            Text("함께 드린 기도").font(AppTypography.sectionTitle)
            if timeline.isEmpty { Text("아직 연결된 기도가 없어요.").foregroundStyle(AppColors.textSecondary) }
            ForEach(timeline) { PrayerRecordLink(record: $0) }
        }.navigationTitle("기도 제목")
        .toolbar {
            Menu {
                Button("수정") { editing = true }
                Button("기도 제목 삭제", role: .destructive) { confirmDelete = true }
            } label: { Label("기도 제목 관리", systemImage: "ellipsis.circle") }
        }
        .alert("이 기도 제목을 삭제할까요?", isPresented: $confirmDelete) {
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) {
                if sync.remove(topic, owner: auth.currentUser?.uid, context: db) { dismiss() }
            }
        } message: { Text("이미 드린 기도와 당시의 제목은 기록에 남아요.") }
        .sheet(isPresented: $editing) { NavigationStack { PrayerTopicEditor(topic: topic) } }
    }
}

struct PrayerTopicEditor: View {
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var sync: PrayerSyncCoordinator
    @Environment(\.modelContext) private var db
    @Environment(\.dismiss) private var dismiss
    let topic: PrayerTopic?
    @State private var title: String
    @State private var note: String
    @State private var status: PrayerTopicStatus
    @State private var failure = false

    init(topic: PrayerTopic? = nil) {
        self.topic = topic
        _title = State(initialValue: topic?.title ?? "")
        _note = State(initialValue: topic?.note ?? "")
        _status = State(initialValue: PrayerTopicStatus(rawValue: topic?.status ?? "") ?? .praying)
    }

    var body: some View {
        PrayerPage {
            GardenCard {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("기도 제목", text: $title).font(.headline)
                    Divider()
                    TextField("설명 (선택)", text: $note, axis: .vertical).lineLimit(3...12)
                    Picker("상태", selection: $status) {
                        ForEach(PrayerTopicStatus.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
        }
        .navigationTitle(topic == nil ? "새 기도 제목" : "기도 제목 수정")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("저장", action: save).disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .alert("기도 제목을 저장하지 못했어요.", isPresented: $failure) { Button("확인") {} }
    }

    private func save() {
        guard let uid = auth.currentUser?.uid else { return }
        let item = topic ?? PrayerTopic(owner: uid, title: title)
        guard item.ownerUserId == uid else { return }
        item.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        item.note = note
        item.status = status.rawValue
        item.updatedAt = Date()
        item.needsUpload = true
        if topic == nil { db.insert(item) }
        do { try db.save(); sync.schedule(uid, db); dismiss() }
        catch { db.rollback(); failure = true }
    }
}
