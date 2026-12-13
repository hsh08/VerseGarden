import FirebaseAuth
import SwiftData
import SwiftUI

struct PrayerComposerView: View {
    @EnvironmentObject private var gardenActivityLog: GardenActivityStore
    @EnvironmentObject private var qtStore: QTStore
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var sync: PrayerSyncCoordinator
    @Environment(\.modelContext) private var db
    @Environment(\.dismiss) private var dismiss
    @Environment(\.prayerRouting) private var prayerRouting
    @Query(sort: \PrayerTopic.updatedAt, order: .reverse) private var topics: [PrayerTopic]
    private enum Field: Hashable { case title, sermonTitle, sermonNote, body }
    @FocusState private var focusedField: Field?
    let record: PrayerWritingRecord?
    @State private var entry: PrayerEntry
    @State private var draft: PrayerDraft?
    @State private var picker: Bool
    @State private var sermon: Bool
    @State private var completionWasComplete = true
    @State private var saved: PrayerWritingRecord?
    @State private var sessionOwner: String?
    @State private var busy = false
    @State private var failure: String?
    @State private var holdProgress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(template: PrayerTemplate? = nil, record: PrayerWritingRecord? = nil, topic: PrayerTopic? = nil,
         verse: LocalBibleVerse? = nil, pickScripture: Bool = false, draft: PrayerDraft? = nil) {
        self.record = record
        var initial = PrayerEntry()
        initial.title = record?.titleSnapshot ?? template?.title ?? topic?.title ?? ""
        initial.body = record?.userText ?? ""
        initial.original = record?.originalText ?? template?.bodyText ?? ""
        initial.source = record?.sourceType ?? template.map { $0.isDefaultTemplate ? PrayerSourceType.defaultPrayer.rawValue : PrayerSourceType.userPrayer.rawValue } ?? initial.source
        initial.templateID = record?.templateLocalId ?? template?.id
        initial.templateRemoteID = record?.templateRemoteId ?? template?.remoteDocumentId
        initial.context = record?.prayerContext ?? PrayerContext()
        if let topic { initial.context.topicID = topic.id; initial.context.topicTitle = topic.title }
        if let verse { initial.context.scripture = PrayerScripture(verse) }
        let value = draft?.entry ?? initial
        _entry = State(initialValue: value)
        _draft = State(initialValue: draft)
        _picker = State(initialValue: pickScripture)
        _sermon = State(initialValue: value.context.sermonTitle != nil || value.context.sermonNote != nil || value.context.sermonDate != nil)
    }

    var body: some View {
        Group {
            if saved != nil {
                PrayerCompletionView {
                    prayerRouting?.destination = .home
                    if let saved, let sessionOwner {
                        GardenLocalCompletion.post(owner: sessionOwner, date: saved.completedAt, wasComplete: completionWasComplete)
                    }
                }
            } else {
                editor
            }
        }
        .navigationBarBackButtonHidden(saved != nil || holdProgress > 0)
        .toolbar(saved != nil ? .hidden : .automatic, for: .tabBar)
        .toolbarBackground(saved == nil && holdProgress > 0 && !reduceMotion ? Color.white.opacity(holdProgress) : Color.clear, for: .navigationBar)
        .toolbar(saved != nil ? .hidden : .automatic, for: .navigationBar)
        .navigationTitle(record == nil ? "오늘의 기도" : "기도 기록 수정")
        .navigationBarTitleDisplayMode(.inline)
        .tint(AppColors.gardenDeep)
        .sheet(isPresented: $picker) {
            NavigationStack {
                FavoriteVersePickerView(selectedVerseID: entry.context.scripture?.id, forPrayer: true) {
                    entry.context.scripture = PrayerScripture($0)
                }.toolbar { Button("닫기") { picker = false } }
            }
        }
        .onChange(of: entry) { _, _ in persistDraft() }
        .onAppear {
            if sessionOwner == nil { sessionOwner = auth.currentUser?.uid }
            if draft == nil, saved == nil, entry.context.scripture != nil || entry.context.topicID != nil || !entry.original.isEmpty {
                if record == nil { persistDraft() }
            }
        }
        .alert("저장 상태 확인", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("확인") {}
        } message: { Text(failure ?? "") }
    }

    private var editor: some View {
        PrayerPage {
            GardenCard {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("오늘의 기도 제목 (선택)", text: $entry.title)
                        .focused($focusedField, equals: .title)
                        .font(.title3.weight(.semibold))
                    Divider()
                    Menu {
                        Button("연결하지 않기") { entry.context.topicID = nil; entry.context.topicTitle = nil }
                        ForEach(topics.filter { $0.ownerUserId == auth.currentUser?.uid && !$0.pendingDeletion && $0.status != PrayerTopicStatus.archived.rawValue }) { topic in
                            Button(topic.title) { entry.context.topicID = topic.id; entry.context.topicTitle = topic.title }
                        }
                    } label: { Label(entry.context.topicTitle ?? "장기 기도 제목 연결", systemImage: "bookmark") }
                }
            }
            GardenCard {
                VStack(alignment: .leading, spacing: 14) {
                    if let passage = entry.context.scripture {
                        Text(passage.reference).font(.headline)
                        Text(passage.text).lineSpacing(5)
                        HStack {
                            Button("말씀 변경") { picker = true }
                            Button("연결 해제") { entry.context.scripture = nil }
                        }
                    } else {
                        Button { picker = true } label: { Label("성경 구절 추가", systemImage: "book") }
                    }
                    Divider()
                    DisclosureGroup("설교 정보", isExpanded: $sermon) {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("설교 제목", text: optionalText(\.sermonTitle))
                                .focused($focusedField, equals: .sermonTitle)
                            Toggle("설교 날짜", isOn: Binding(get: { entry.context.sermonDate != nil }, set: {
                                entry.context.sermonDate = $0 ? Date() : nil
                            }))
                            if entry.context.sermonDate != nil {
                                DatePicker("들은 날짜", selection: Binding(get: { entry.context.sermonDate ?? Date() },
                                    set: { entry.context.sermonDate = $0 }), displayedComponents: .date)
                            }
                            TextField("설교 메모", text: optionalText(\.sermonNote), axis: .vertical).lineLimit(2...12)
                                .focused($focusedField, equals: .sermonNote)
                        }.padding(.top, 10)
                    }
                }
            }
            if !entry.original.isEmpty {
                GardenCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("참고 기도문").font(.headline)
                        Text(entry.original).lineSpacing(5)
                    }
                }
            }
            GardenCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("나의 기도").font(.headline)
                    TextField("마음을 적거나, 글 없이 기도해도 좋아요.", text: $entry.body, axis: .vertical)
                        .focused($focusedField, equals: .body)
                        .lineLimit(5...24).accessibilityLabel("나의 기도 내용")
                }
            }
            if record != nil {
                Button(action: finish) {
                    GardenPrimaryButtonLabel(title: "수정 완료", icon: "checkmark")
                }.buttonStyle(.plain).disabled(busy)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if record == nil {
                AmenHoldBar(progress: $holdProgress, complete: finish)
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                    .padding(.vertical, 6)
                    .background(AppColors.background)
                    .disabled(busy || auth.currentUser == nil)
            }
        }
        .overlay {
            if !reduceMotion {
                Color.white.opacity(holdProgress * 0.94)
                    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private func optionalText(_ key: WritableKeyPath<PrayerContext, String?>) -> Binding<String> {
        Binding(get: { entry.context[keyPath: key] ?? "" }, set: { entry.context[keyPath: key] = $0.isEmpty ? nil : $0 })
    }

    private func persistDraft() {
        guard saved == nil, !busy, let uid = sessionOwner, auth.currentUser?.uid == uid, AccountDataAccess.isAllowed(uid),
              record.map({ $0.ownerUserId == uid }) ?? true else { return }
        do {
            if let draft {
                guard draft.owner == uid else { return }
                draft.payload = try JSONEncoder().encode(entry)
                draft.updatedAt = Date()
            } else {
                let new = try PrayerDraft(entry: entry, owner: uid, recordID: record?.id)
                db.insert(new)
                try db.save()
                draft = new
                return
            }
            try db.save()
        } catch { db.rollback(); failure = "초안을 보관하지 못했어요. 입력한 내용은 이 화면에 남아 있어요." }
    }

    private func finish() {
        guard !busy, saved == nil, let uid = sessionOwner, auth.currentUser?.uid == uid, AccountDataAccess.isAllowed(uid),
              draft.map({ $0.owner == uid }) ?? true, record.map({ $0.ownerUserId == uid && !$0.pendingDeletion }) ?? true else { return }
        focusedField = nil
        busy = true
        defer { busy = false }
        do {
            let wasComplete = GardenCompletionSnapshot.achievement(context: db, qt: qtStore, owner: uid, activityLog: gardenActivityLog.activities)?.isComplete(on: Date()) ?? true
            let requestID = entry.id
            let existing = try db.fetch(FetchDescriptor<PrayerWritingRecord>(predicate: #Predicate { $0.id == requestID })).first
            if record == nil, let existing {
                guard existing.ownerUserId == uid, !existing.pendingDeletion else { return }
                saved = existing
                return
            }
            let now = Date()
            let item = record ?? PrayerWritingRecord(id: entry.id, ownerUserId: uid,
                date: Calendar.current.startOfDay(for: now), completedAt: now, sourceType: entry.source,
                templateLocalId: entry.templateID, templateRemoteId: entry.templateRemoteID,
                titleSnapshot: "", originalText: entry.original, userText: "")
            item.titleSnapshot = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.titleSnapshot.isEmpty { item.titleSnapshot = entry.context.topicTitle ?? entry.context.scripture?.reference ?? "오늘의 기도" }
            item.userText = entry.body
            item.contextData = try JSONEncoder().encode(entry.context)
            item.updatedAt = now
            item.needsUpload = true
            if record == nil { db.insert(item) }
            if let draft { db.delete(draft) }
            try db.save()
            completionWasComplete = wasComplete
            self.draft = nil
            sync.schedule(uid, db)
            if record == nil {
                saved = item
            } else { dismiss() }
        } catch {
            db.rollback()
            let draftID = entry.id
            draft = try? db.fetch(FetchDescriptor<PrayerDraft>(predicate: #Predicate {
                $0.id == draftID && $0.owner == uid
            })).first
            failure = "기도를 저장하지 못했어요. 내용을 확인하고 다시 시도해 주세요."
        }
    }
}

private struct PrayerCompletionView: View {
    let returnHome: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AccessibilityFocusState private var focused: Bool
    @State private var phase = Phase.appearing
    @State private var opacity = 1.0

    private enum Phase { case appearing, visible, dismissing, finished }

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            PrayerFadeIn(reduceMotion: reduceMotion, onVisible: {
                guard phase == .appearing else { return }
                phase = .visible
            }) {
                VStack(spacing: 12) {
                    Text("🙏").font(.system(size: 36)).accessibilityHidden(true)
                    Text("아멘")
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(AppColors.gardenDeep)
                    Text("오늘의 기도가 기록되었어요.")
                        .font(.headline)
                        .foregroundStyle(AppColors.textSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($focused)
            }
            .opacity(opacity)
        }
        .task(id: scenePhase == .active ? phase : nil) {
            guard scenePhase == .active else { return }
            switch phase {
            case .appearing:
                break
            case .visible:
                focused = true
                do { try await Task.sleep(for: .seconds(1.8)) } catch { return }
                phase = .dismissing
            case .dismissing:
                withAnimation(reduceMotion ? nil : .easeIn(duration: 0.3), completionCriteria: .removed) {
                    opacity = 0
                } completion: {
                    phase = .finished
                }
            case .finished:
                returnHome()
            }
        }
    }
}

// Commit the entrance to the render server with an explicit transparent first
// frame. It can then advance while SwiftUI tears down the editor and toolbar.
private struct PrayerFadeIn<Content: View>: UIViewControllerRepresentable {
    let reduceMotion: Bool
    let onVisible: () -> Void
    @ViewBuilder let content: () -> Content

    final class Host: UIHostingController<Content> {
        var reduceMotion = false
        var onVisible: (() -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.layer.opacity = 0
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard view.layer.opacity == 0 else { return }
            view.layer.opacity = 1
            guard !reduceMotion else {
                onVisible?()
                return
            }

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = 0.45
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                self?.onVisible?()
            }
            view.layer.add(fade, forKey: "prayerFadeIn")
            CATransaction.commit()
        }
    }

    func makeUIViewController(context: Context) -> Host {
        let host = Host(rootView: content())
        host.reduceMotion = reduceMotion
        host.onVisible = onVisible
        return host
    }

    func updateUIViewController(_ host: Host, context: Context) {
        host.reduceMotion = reduceMotion
        host.rootView = content()
    }

    static func dismantleUIViewController(_ host: Host, coordinator: ()) {
        host.onVisible = nil
        host.view.layer.removeAnimation(forKey: "prayerFadeIn")
    }
}
