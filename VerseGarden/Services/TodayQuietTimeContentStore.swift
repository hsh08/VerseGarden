import Combine
import Foundation

@MainActor
final class TodayQuietTimeContentStore: ObservableObject {
    @Published private(set) var resolvedContent: QTContent?
    @Published private(set) var isLoading = false

    private let service = DailyQuietTimeContentService()
    private let dateKeyProvider = DailyQuietTimeDateKeyProvider()
    private var session: AccountSession?
    private var requestID = UUID()
    private var loadedContextKey: String?

    func content(fallback: QTContent, for date: Date = Date()) -> QTContent {
        resolvedContent ?? fallback
    }

    func loadTodayIfNeeded(
        community: Community? = nil,
        force: Bool = false
    ) async {
        guard let session, session.isCurrent(in: self.session), !Task.isCancelled else { return }
        let dateKey = dateKeyProvider.dateKey(for: Date())
        let contextKey = "\(dateKey)|\(community?.id ?? "global")|\(community?.status.rawValue ?? "none")"
        guard force || loadedContextKey != contextKey else {
            return
        }

        let id = UUID()
        requestID = id
        loadedContextKey = contextKey
        isLoading = true
        defer { if requestID == id { isLoading = false } }

        do {
            let content = try await service.fetchContent(
                for: Date(),
                community: community
            )
            guard session.isCurrent(in: self.session), requestID == id else { return }
            resolvedContent = content
        } catch {
            guard session.isCurrent(in: self.session), requestID == id else { return }
            #if DEBUG
            print("DailyQuietTimeContentStore fallback:", error.localizedDescription)
            #endif
            resolvedContent = nil
        }
    }

    func setSession(_ next: AccountSession?) {
        guard next != session else { return }
        session = next
        requestID = UUID()
        resolvedContent = nil
        loadedContextKey = nil
        isLoading = false
    }
}
