#if DEBUG
import SwiftUI

struct GardenCelebrationPreviewView: View {
    @State private var activityDays = 7
    @State private var completeDays = 3
    @State private var showingPlayer = false

    var body: some View {
        Form {
            Section {
                Stepper("연속 활동 \(activityDays)일", value: $activityDays, in: 0...9999)
                Stepper("연속 전체 달성 \(completeDays)일", value: $completeDays, in: 0...activityDays)
            } footer: {
                Text("이 미리보기는 실제 활동 기록과 축하 표시 이력에 영향을 주지 않습니다.")
            }
            Button("개화 애니메이션 재생") { showingPlayer = true }
        }
        .navigationTitle("전체 달성 미리보기")
        .onChange(of: activityDays) { _, days in completeDays = min(completeDays, days) }
        .fullScreenCover(isPresented: $showingPlayer) {
            GardenCelebrationPreviewPlayer(summary: GardenCelebrationSummary(date: Date(), activityDays: activityDays, completeDays: completeDays))
        }
    }
}

private struct GardenCelebrationPreviewPlayer: View {
    let summary: GardenCelebrationSummary
    @State private var playbackID = UUID()

    var body: some View {
        NavigationStack {
            GardenCelebrationView(preview: summary) { playbackID = UUID() }
                .id(playbackID)
        }
    }
}
#endif
