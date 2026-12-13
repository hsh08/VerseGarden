import FirebaseAuth
import Photos
import SwiftUI
import UIKit

enum GardenCardTheme: String, CaseIterable, Identifiable {
    case cream = "크림", green = "딥그린", white = "화이트"
    var id: String { rawValue }
    var background: Color {
        switch self {
        case .cream: return AppColors.scripturePaper
        case .green: return AppColors.gardenDeep
        case .white: return .white
        }
    }
    var foreground: Color { self == .green ? .white : AppColors.gardenDeep }
}

struct GardenShareView: View {
    let data: GardenShareData
    @EnvironmentObject private var likes: LikedVerseStore
    @EnvironmentObject private var profileStore: UserProfileStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var ownerSession: AccountSession?
    @State private var template = GardenCardTemplate.daily
    @State private var theme = GardenCardTheme.cream
    @State private var stories = false
    @State private var showPublicHandle = true
    @State private var exported: ExportedGardenImage?
    @State private var message: String?
    @State private var saving = false

    private var templates: [GardenCardTemplate] {
        data.content.templates
    }
    private var isCurrent: Bool {
        guard let ownerSession else { return false }
        return data.isOwned(by: ownerSession.userID) && ownerSession.isCurrent(in: likes.session)
            && AccountDataAccess.isAllowed(ownerSession.userID)
    }

    private var publicHandle: String? {
        GardenSharePrivacy.publicHandle(ownerID: data.ownerID, activeOwnerID: ownerSession?.userID,
            loadedProfileOwnerID: profileStore.loadedUserID, profile: profileStore.profile)
    }
    private var branding: GardenCardBranding {
        GardenCardBranding(publicHandle: publicHandle, showsPublicHandle: showPublicHandle)
    }

    var body: some View {
        GeometryReader { proxy in
            let cardHeight: CGFloat = stories ? 640 : 360
            let availableHeight = max(144, min(proxy.size.height * 0.55, 420))
            let scale = min(max(proxy.size.width - 48, 1) / 360, availableHeight / cardHeight)
            ScrollView {
                VStack(spacing: 18) {
                    TabView(selection: $template) {
                        ForEach(templates) { item in
                            GardenExportCard(content: data.content, template: item, theme: theme, stories: stories, branding: branding)
                                .overlay { Rectangle().stroke(GardenTheme.primary.opacity(0.16), lineWidth: 1) }
                                .scaleEffect(scale)
                                .frame(width: 360 * scale, height: cardHeight * scale)
                                .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                                .tag(item)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(height: cardHeight * scale + 12)
                    .accessibilityIdentifier("gardenSharePreview")

                    VStack(spacing: 8) {
                        HStack(spacing: 7) {
                            ForEach(templates) { item in
                                Circle()
                                    .fill(GardenTheme.primary.opacity(item == template ? 1 : 0.22))
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("카드 \((templates.firstIndex(of: template) ?? 0) + 1) / \(templates.count)")
                        Text(template.rawValue).font(.subheadline.weight(.semibold))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("이미지 비율").font(.subheadline.weight(.semibold))
                        HStack(spacing: 12) {
                            ratioOption("정사각형 · 1:1", icon: "square", isStories: false)
                            ratioOption("스토리 · 9:16", icon: "rectangle.portrait", isStories: true)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("배경").font(.subheadline.weight(.semibold))
                        Picker("배경", selection: $theme) {
                            ForEach(GardenCardTheme.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("공개 아이디 표시", isOn: $showPublicHandle)
                            .font(.subheadline)
                            .disabled(publicHandle == nil)
                            .accessibilityHint(publicHandle ?? "공개 닉네임이 없어 브랜드만 표시됩니다.")
                        Text("Instagram · Threads에 공유할 때 공식 계정 @verse5arden을 태그해 보세요.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .disabled(saving)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                shareActions(stacked: proxy.size.width < 350 || dynamicTypeSize.isAccessibilitySize)
            }
        }
        .background(GardenTheme.background)
        .tint(AppColors.gardenDeep)
        .navigationTitle("나의 신앙생활 공유하기")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .opacity(isCurrent ? 1 : 0)
        .allowsHitTesting(isCurrent)
        .accessibilityHidden(!isCurrent)
        .onAppear {
            guard ownerSession == nil else { return }
            ownerSession = likes.session
            template = templates.first ?? .daily
        }
        .onChange(of: templates) { _, available in
            if !available.contains(template) { template = available.first ?? .daily }
        }
        .onChange(of: likes.session) { _, _ in exported = nil; message = nil; dismiss() }
        .onChange(of: branding) { _, _ in exported = nil }
        .sheet(item: $exported) { image in
            if isCurrent { GardenSystemShare(image: image.image) }
        }
        .alert("안내", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("확인") {}
        } message: { Text(message ?? "") }
    }

    private func ratioOption(_ title: String, icon: String, isStories: Bool) -> some View {
        Button {
            stories = isStories
        } label: {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: icon).font(.title3)
                    Spacer(minLength: 4)
                    Image(systemName: stories == isStories ? "checkmark.circle.fill" : "circle")
                }
                Text(title).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 78)
            .background(stories == isStories ? GardenTheme.softFill : AppColors.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.button))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.button)
                    .stroke(AppColors.gardenDeep.opacity(stories == isStories ? 0.8 : 0.18), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(stories == isStories ? .isSelected : [])
    }

    private func shareActions(stacked: Bool) -> some View {
        Group {
            if stacked {
                VStack(spacing: 10) { actionButtons }
            } else {
                HStack(spacing: 12) { actionButtons }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(GardenTheme.background)
        .overlay(alignment: .top) { Divider() }
        .disabled(saving || !isCurrent)
    }

    @ViewBuilder private var actionButtons: some View {
        shareButton("이미지 저장", icon: "arrow.down.to.line", primary: false) { export(save: true) }
        shareButton("공유하기", icon: "square.and.arrow.up", primary: true) { export(save: false) }
    }

    private func shareButton(_ title: String, icon: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GardenActionButtonLabel(title: title, icon: icon, primary: primary)
        }
        .buttonStyle(.plain)
    }

    @MainActor private func export(save: Bool) {
        guard isCurrent, let session = ownerSession else { return }
        let requestedBranding = branding
        let requestedTemplate = template
        let requestedTheme = theme
        let requestedStories = stories
        guard let image = GardenCardRenderer.render(content: data.content, template: template, theme: theme, stories: stories, branding: branding) else {
            message = "이미지를 만들지 못했어요. 다시 시도해 주세요."
            return
        }
        guard isCurrent else { return }
        if !save { exported = ExportedGardenImage(image: image); return }
        saving = true
        Task { @MainActor in
            defer { saving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard session.isCurrent(in: likes.session), isCurrent,
                  requestedBranding == branding, requestedTemplate == template,
                  requestedTheme == theme, requestedStories == stories else { return }
            guard status == .authorized || status == .limited else {
                message = "설정에서 사진 추가 권한을 허용해 주세요."
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                guard isCurrent else { return }
                message = "사진 보관함에 저장했어요."
            } catch { if isCurrent { message = "이미지를 저장하지 못했어요. 다시 시도해 주세요." } }
        }
    }
}

private struct ExportedGardenImage: Identifiable {
    let id = UUID()
    let image: UIImage
}
private struct GardenSystemShare: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
