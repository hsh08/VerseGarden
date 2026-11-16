import FirebaseAuth
import SwiftData
import SwiftUI

struct PrayerTemplateEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var authViewModel: AuthViewModel
    @EnvironmentObject private var prayerSyncCoordinator: PrayerSyncCoordinator

    @State private var saveError = false
    private let template: PrayerTemplate?
    @State private var title: String
    @State private var bodyText: String
    @State private var category: String

    init(template: PrayerTemplate? = nil) {
        self.template = template
        _title = State(initialValue: template?.title ?? "")
        _bodyText = State(initialValue: template?.bodyText ?? "")
        _category = State(initialValue: template?.category ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GardenTheme.sectionSpacing) {
                GardenCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("기도문 정보")
                            .font(.headline)
                        TextField("제목", text: $title)
                            .textFieldStyle(.roundedBorder)
                        TextField("카테고리 (선택)", text: $category)
                            .textFieldStyle(.roundedBorder)
                        TextEditor(text: $bodyText)
                            .frame(minHeight: 220)
                            .padding(10)
                            .background(GardenTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle(template == nil ? "기도문 만들기" : "기도문 수정")
        .background(GardenTheme.background)
        .alert("기도문을 저장하지 못했어요.", isPresented: $saveError) { Button("확인") {} }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("취소") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("저장") { save() }
                    .disabled(trimmedTitle.count < 2 || trimmedBody.count < 2)
            }
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedBody: String { bodyText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard trimmedTitle.count >= 2, trimmedBody.count >= 2 else { return }
        guard let uid = authViewModel.currentUser?.uid else { return }
        let item = template ?? PrayerTemplate(ownerUserId: uid, title: trimmedTitle, bodyText: trimmedBody)
        guard item.ownerUserId == uid, !item.isDefaultTemplate else { return }
        item.title = trimmedTitle
        item.bodyText = trimmedBody
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        item.category = trimmedCategory.isEmpty ? nil : trimmedCategory
        item.updatedAt = Date()
        item.needsUpload = true
        if template == nil { modelContext.insert(item) }
        do {
            try modelContext.save()
            prayerSyncCoordinator.schedule(uid, modelContext)
            dismiss()
        } catch {
            modelContext.rollback()
            saveError = true
        }
    }
}
