import SwiftUI
import UIKit

struct BibleReaderVerseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var likedVerseStore: LikedVerseStore
    @EnvironmentObject private var gardenActivityStore: GardenActivityStore
    let verse: LocalBibleVerse
    let onPray: () -> Void
    let onWrite: () -> Void
    @State private var selection: PresentationDetent
    @State private var metrics: BibleVerseSheetMetrics

    init(verse: LocalBibleVerse, dynamicTypeSize: DynamicTypeSize, onPray: @escaping () -> Void, onWrite: @escaping () -> Void) {
        self.verse = verse
        self.onPray = onPray
        self.onWrite = onWrite
        // iPhone edge-attached sheets have an 8pt inset on either side on our
        // minimum OS (26.4). Verify against the actual presented width below.
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let width = max(1, (window?.bounds.width ?? 402) - 16)
        let initial = BibleVerseSheetMetrics.measure(verse: verse, saved: false, width: width, type: dynamicTypeSize)
        _metrics = State(initialValue: initial)
        _selection = State(initialValue: .height(initial.fittedHeight))
    }

    private var isSaved: Bool { likedVerseStore.isLiked(verse) }
    private var content: BibleVerseSheetContent {
        BibleVerseSheetContent(verse: verse, saved: isSaved, close: { dismiss() },
            pray: onPray, write: onWrite, toggleSave: { likedVerseStore.toggleLike(verse) })
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                content.header
                if dynamicTypeSize.isAccessibilitySize || geometry.size.height < metrics.actionsHeight + 160 {
                    ScrollView {
                        VStack(spacing: 0) { content.passage; content.actions }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ScrollView { content.passage }
                        .scrollBounceBehavior(.basedOnSize)
                    content.actions.fixedSize(horizontal: false, vertical: true)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                updateMeasurement(width: width)
            }
        }
        .background(AppColors.scripturePaper.ignoresSafeArea())
        .presentationDetents([.height(metrics.fittedHeight), .large], selection: $selection)
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
        .onChange(of: dynamicTypeSize) { _, _ in updateMeasurement(width: metrics.width) }
        .onChange(of: isSaved) { _, _ in updateMeasurement(width: metrics.width) }
        .onAppear {
            selection = .height(metrics.fittedHeight)
            gardenActivityStore.addActivity(type: .verseRead, title: GardenActivityType.verseRead.displayTitle,
                verseId: verse.id, reference: verse.referenceText, contentPreview: verse.text)
        }
    }

    private func updateMeasurement(width: CGFloat) {
        guard width > 0 else { return }
        let next = BibleVerseSheetMetrics.measure(verse: verse, saved: isSaved, width: width, type: dynamicTypeSize)
        guard abs(next.height - metrics.height) > 1 || abs(next.width - metrics.width) > 1 else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            let wasFitted = selection != .large
            metrics = next
            if wasFitted { selection = .height(next.fittedHeight) }
        }
    }
}

private struct BibleVerseSheetMetrics {
    let width: CGFloat
    let height: CGFloat
    let actionsHeight: CGFloat
    let maximumHeight: CGFloat
    var fittedHeight: CGFloat { min(height, maximumHeight) }

    @MainActor
    static func measure(verse: LocalBibleVerse, saved: Bool, width: CGFloat, type: DynamicTypeSize) -> Self {
        let content = BibleVerseSheetContent(verse: verse, saved: saved, close: {}, pray: {}, write: {}, toggleSave: {})
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let maximum = max(1, (window?.bounds.height ?? 874) - (window?.safeAreaInsets.top ?? 62)
            - (window?.safeAreaInsets.bottom ?? 34) - 24)
        return Self(width: width, height: height(of: content.all, width: width, type: type),
                    actionsHeight: height(of: content.actions, width: width, type: type), maximumHeight: maximum)
    }

    @MainActor
    private static func height<V: View>(of view: V, width: CGFloat, type: DynamicTypeSize) -> CGFloat {
        let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, type))
        return ceil(host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

private struct BibleVerseSheetContent {
    let verse: LocalBibleVerse
    let saved: Bool
    let close: () -> Void
    let pray: () -> Void
    let write: () -> Void
    let toggleSave: () -> Void

    var all: some View {
        VStack(spacing: 0) { header; passage; actions }
            .fixedSize(horizontal: false, vertical: true)
    }

    var header: some View {
        Text("말씀")
            .font(AppTypography.navigationTitle)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(alignment: .trailing) {
                Button("닫기", action: close)
                    .font(AppTypography.description.weight(.semibold))
                    .foregroundStyle(AppColors.gardenDeep)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(GardenTheme.softFill, in: RoundedRectangle(cornerRadius: AppRadius.control))
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.top, 12)
            .padding(.bottom, 8)
    }

    var passage: some View {
        VStack(alignment: .leading, spacing: AppSpacing.small) {
            Text(verse.referenceText)
                .font(AppTypography.scriptureReference)
                .foregroundStyle(AppColors.scriptureAccent)
            Text(verse.text)
                .font(.title3.weight(.regular))
                .foregroundStyle(AppColors.textPrimary)
                .lineSpacing(AppTypography.scriptureLineSpacing)
                .fixedSize(horizontal: false, vertical: true)
            Text(BibleDataService.translationSourceTitle)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.top, 8)
        .padding(.bottom, AppSpacing.large)
    }

    var actions: some View {
        VStack(spacing: AppSpacing.large) {
            Rectangle().fill(AppColors.scriptureAccent.opacity(0.28)).frame(height: 1)
            Button(action: pray) { actionLabel("이 말씀으로 기도하기", icon: "hands.sparkles") }
                .buttonStyle(GardenAccentButtonStyle())
            Button(action: write) { actionLabel("필사하기", icon: "pencil") }
                .buttonStyle(GardenAccentButtonStyle())
            HStack(spacing: AppSpacing.small) {
                Button(action: toggleSave) {
                    actionLabel(saved ? "저장됨" : "저장", icon: saved ? "heart.fill" : "heart", secondary: true,
                        tint: saved ? AppColors.scriptureAccent : AppColors.gardenDeep)
                }
                .buttonStyle(GardenAccentButtonStyle())
                .accessibilityLabel(saved ? "저장한 말씀에서 제거" : "말씀 저장")
                ShareLink(item: verse.shareText) {
                    actionLabel("공유", icon: "square.and.arrow.up", secondary: true)
                }
                .buttonStyle(GardenAccentButtonStyle())
                .accessibilityLabel("말씀 공유")
            }
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.bottom, AppSpacing.large)
        .background(AppColors.scripturePaper)
    }

    private func actionLabel(_ title: String, icon: String, secondary: Bool = false, tint: Color = AppColors.gardenDeep) -> some View {
        Label(title, systemImage: icon)
            .font(AppTypography.description.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(secondary ? AppColors.scripturePaper : AppColors.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous)
                    .stroke(AppColors.gardenPrimary.opacity(0.28), lineWidth: 1)
            }
    }
}
