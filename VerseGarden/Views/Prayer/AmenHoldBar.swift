import SwiftUI

struct AmenHoldBar: View {
    @Binding var progress: Double
    let complete: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    private enum Press: Equatable {
        case idle, holding(ContinuousClock.Instant), cancelled
    }

    @GestureState private var press: Press = .idle

    var body: some View {
        VStack(spacing: 3) {
            Label("아멘", systemImage: "hands.sparkles").font(.headline)
            Text("길게 눌러 기도 완료").font(.caption)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56)
        .foregroundStyle(.white)
        .background(AppColors.gardenDeep, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($press) { value, state, _ in
                            guard state != .cancelled else { return }
                            if !CGRect(origin: .zero, size: proxy.size).contains(value.location) {
                                state = .cancelled
                            } else if state == .idle {
                                state = .holding(.now)
                            }
                        })
            }
        }
        .task(id: scenePhase == .active ? press : .cancelled) {
            progress = 0
            guard scenePhase == .active, case .holding(let start) = press else { return }
            let duration = Duration.milliseconds(1200)
            while !Task.isCancelled {
                let elapsed = start.duration(to: .now)
                if elapsed >= duration {
                    complete()
                    progress = 0
                    return
                }
                progress = elapsed / duration
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
        .onDisappear { progress = 0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("아멘")
        .accessibilityHint("기도를 완료합니다.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { complete() }
        .accessibilityAction(named: "기도 완료") { complete() }
    }
}
