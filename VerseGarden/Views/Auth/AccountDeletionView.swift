import FirebaseAuth
import SwiftUI

struct AccountDeletionView: View {
    var ticket: AccountDeletionTicket?
    @EnvironmentObject private var deletion: AccountDeletionCoordinator
    @State private var password = ""
    @State private var confirmed = false
    @State private var recoveryLogin = false
    @State private var action: Task<Void, Never>?

    private var active: AccountDeletionTicket? {
        if let ticket { return deletion.tickets.first { $0.requestID == ticket.requestID } ?? ticket }
        return deletion.presentation(for: Auth.auth().currentUser?.uid)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let active { progress(active) } else { confirmation }
            }
            .padding(24)
        }
        .background(GardenTheme.background)
        .navigationTitle("계정 삭제")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(deletion.busy)
        .sheet(isPresented: $recoveryLogin) { AuthView() }
        .onDisappear { password = ""; action?.cancel() }
    }
    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "person.crop.circle.badge.minus").font(.largeTitle).foregroundStyle(GardenTheme.primary)
            Text("계정과 개인 기록을 삭제합니다").font(.title2.bold())
            Text("기도문·초안·기도 제목, QT, 필사 기록·플랜, 저장한 말씀과 프로필을 삭제합니다. 삭제한 기록은 복구할 수 없습니다.")
            Text("다른 회원의 기록과 공동체 전체는 삭제하지 않습니다. 리더·관리자 또는 공용 콘텐츠 처리가 필요한 계정은 확인 후 진행합니다.")
                .foregroundStyle(.secondary)
            if !AccountDeletionService.isAvailable {
                Text(AccountDeletionError.unavailable.localizedDescription).foregroundStyle(.secondary)
            } else {
                Toggle("삭제 범위와 복구할 수 없음을 확인했습니다", isOn: $confirmed)
                SecureField("현재 비밀번호", text: $password)
                    .textContentType(.password).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("deletion-password")
                Button {
                    let value = password
                    password = ""
                    action = Task { await deletion.begin(password: value) }
                } label: {
                    Text(deletion.busy ? "본인 확인 중…" : "재인증하고 계정 삭제")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(!confirmed || password.isEmpty || deletion.busy)
                .accessibilityIdentifier("deletion-confirm")
            }
            if let message = deletion.message { Text(message).foregroundStyle(.secondary).accessibilityLabel(message) }
        }
        .foregroundStyle(AppColors.primaryText)
    }
    @ViewBuilder private func progress(_ ticket: AccountDeletionTicket) -> some View {
        if ticket.completed {
            VStack(spacing: 18) {
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(GardenTheme.primary)
                Text("계정 삭제가 완료되었습니다").font(.title2.bold())
                Text("서버의 완료 확인을 받고 이 기기의 해당 계정 기록을 정리했습니다.").foregroundStyle(.secondary)
                if let message = deletion.message { Text(message).foregroundStyle(.secondary) }
                Button("로그인 화면으로") { deletion.acknowledge(ticket) }.buttonStyle(.borderedProminent).tint(GardenTheme.primary)
            }
            .frame(maxWidth: .infinity).accessibilityIdentifier("deletion-completed")
        } else {
            let state = deletion.states[ticket.uid] ?? "queued"
            VStack(alignment: .leading, spacing: 18) {
                if state == "blocked_policy" {
                    Image(systemName: "clock.badge.exclamationmark").font(.largeTitle).foregroundStyle(GardenTheme.primary)
                    Text("확인 후 이어서 처리합니다").font(.title2.bold())
                } else {
                    ProgressView().accessibilityLabel("계정 삭제 진행 중")
                    Text("계정 삭제 상태를 확인하고 있어요").font(.title2.bold())
                }
                Text("요청 접수는 삭제 완료가 아닙니다. 앱을 닫아도 서버 작업은 이어지며, 다시 열면 보관된 영수증으로 확인합니다.")
                if let message = deletion.message { Text(message).foregroundStyle(.secondary) }
                Button("상태 다시 확인") { Task { await deletion.refresh(ticket) } }.buttonStyle(.bordered)
                if Auth.auth().currentUser?.uid == ticket.uid {
                    SecureField("재시도 시 현재 비밀번호", text: $password).textContentType(.password).textFieldStyle(.roundedBorder)
                    Button("재인증하고 같은 요청 재시도") {
                        let value = password; password = ""
                        Task { await deletion.retry(ticket, password: value) }
                    }.disabled(password.isEmpty || deletion.busy)
                } else {
                    Button("로그인 후 요청 확인") { recoveryLogin = true }
                }
            }
            .accessibilityIdentifier("deletion-progress")
        }
    }
}

struct RemoteAccountDeletionView: View {
    var body: some View {
        VStack(spacing: 20) {
            ProgressView()
            Text("다른 기기에서 계정 삭제를 진행하고 있습니다").font(.title2.bold())
            Text("이 기기의 새 기록과 동기화를 중지했습니다. 연결된 서버의 완료 상태가 확인될 때 해당 계정 기록을 정리합니다.")
                .foregroundStyle(.secondary)
        }.padding(28).background(GardenTheme.background)
    }
}
