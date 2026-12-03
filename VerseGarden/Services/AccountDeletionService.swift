import FirebaseAuth
import FirebaseCore
import FirebaseFunctions
import Foundation
import Security

struct AccountDeletionTicket: Codable, Identifiable, Equatable {
    var id: String { requestID }
    let uid: String
    let projectID: String
    let requestID: String
    let receiptToken: String
    var completed = false

    static func make(uid: String, project: String) throws -> Self {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw AccountDeletionError.secureStorage }
        return Self(uid: uid, projectID: project, requestID: UUID().uuidString.lowercased(), receiptToken: bytes.map { String(format: "%02x", $0) }.joined())
    }
}

enum AccountDeletionError: LocalizedError {
    case unavailable, secureStorage, response, identity, policy, reauthentication
    var errorDescription: String? {
        switch self {
        case .unavailable: "계정 삭제는 현재 로컬 검증 환경에서만 사용할 수 있습니다."
        case .secureStorage: "안전한 저장소에 진행 정보를 보관하지 못했습니다. 다시 시도해 주세요."
        case .response: "서버의 완료 정보를 확인하지 못했습니다. 기록은 임의로 지우지 않았습니다."
        case .identity: "로그인 계정이 변경되었습니다. 현재 계정의 기록은 변경하지 않았습니다."
        case .policy: "공동체 운영 또는 콘텐츠 처리 확인이 필요합니다. 계정은 아직 삭제되지 않았습니다."
        case .reauthentication: "비밀번호를 확인해 주세요. 재인증하지 못해 삭제를 시작하지 않았습니다."
        }
    }
}

// App-owned receipts use a separate namespace. Never enumerate/delete Firebase Auth keychain entries.
struct AccountDeletionVault {
    let project: String
    private var service: String { "com.versegarden.account-deletion.v2." + project }
    private func query(_ uid: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let uid { q[kSecAttrAccount as String] = uid }
        return q
    }
    func load() throws -> [AccountDeletionTicket] {
        var q = query(); q[kSecMatchLimit as String] = kSecMatchLimitAll; q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let values = result as? [Data] else { throw AccountDeletionError.secureStorage }
        return try values.map { try JSONDecoder().decode(AccountDeletionTicket.self, from: $0) }.filter { $0.projectID == project }
    }
    func save(_ ticket: AccountDeletionTicket) throws {
        guard ticket.projectID == project else { throw AccountDeletionError.identity }
        let data = try JSONEncoder().encode(ticket)
        let status = SecItemUpdate(query(ticket.uid) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(ticket.uid); q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw AccountDeletionError.secureStorage }
        } else if status != errSecSuccess { throw AccountDeletionError.secureStorage }
    }
    func remove(_ ticket: AccountDeletionTicket) throws {
        guard try load().contains(where: { $0.uid == ticket.uid && $0.requestID == ticket.requestID }) else { return }
        let status = SecItemDelete(query(ticket.uid) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountDeletionError.secureStorage }
    }
}

struct AccountDeletionStatus {
    let jobID: String
    let state: String
    let step: String
    let blockers: [String]
}

@MainActor
struct AccountDeletionService {
    static var projectID: String { FirebaseApp.app()?.options.projectID ?? "unconfigured" }
    static var isAvailable: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["VG_ACCOUNT_DELETION_EMULATOR"] == "1" && projectID == "demo-versegarden-deletion-phase1"
        #else
        return false
        #endif
    }
    private func call(_ name: String, _ data: [String: Any]) async throws -> [String: Any] {
        guard Self.isAvailable else { throw AccountDeletionError.unavailable }
        // The deleted user's stale Auth token must not prevent bearer-receipt recovery.
        // A separate, never-signed-in Firebase app is used only after the primary
        // session has passed status()'s UID checks; never to bypass a B session.
        let functions = name == "getAccountDeletionStatus" ? try Self.receiptFunctions() : Functions.functions(region: "us-central1")
        let result = try await functions.httpsCallable(name).call(data)
        guard let payload = result.data as? [String: Any] else { throw AccountDeletionError.response }
        return payload
    }
    private static func receiptFunctions() throws -> Functions {
        guard isAvailable, let primary = FirebaseApp.app() else { throw AccountDeletionError.unavailable }
        let name = "AccountDeletionReceiptRecovery"
        if FirebaseApp.app(name: name) == nil { FirebaseApp.configure(name: name, options: primary.options) }
        guard let app = FirebaseApp.app(name: name), app.options.projectID == projectID,
              Auth.auth(app: app).currentUser == nil else { throw AccountDeletionError.identity }
        let functions = Functions.functions(app: app, region: "us-central1")
        // This feature is emulator-only; never route receipt traffic to the production app.
        functions.useEmulator(withHost: "127.0.0.1", port: 35001)
        return functions
    }
    func preflight() async throws -> [String] {
        let p = try await call("preflightAccountDeletion", [:])
        guard let eligible = p["eligible"] as? Bool else { throw AccountDeletionError.response }
        return eligible ? [] : (p["blockers"] as? [[String: Any]] ?? []).compactMap { $0["kind"] as? String }
    }
    func reauthenticate(uid: String, password: String) async throws {
        guard let user = Auth.auth().currentUser, user.uid == uid, let email = user.email else { throw AccountDeletionError.identity }
        do { _ = try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: password)) }
        catch { throw AccountDeletionError.reauthentication }
        guard Auth.auth().currentUser === user else { throw AccountDeletionError.identity }
    }
    func request(_ ticket: AccountDeletionTicket) async throws -> AccountDeletionStatus {
        guard Auth.auth().currentUser?.uid == ticket.uid else { throw AccountDeletionError.identity }
        return try parse(try await call("requestAccountDeletion", ["confirm": true, "requestId": ticket.requestID, "receiptToken": ticket.receiptToken]), ticket)
    }
    func status(_ ticket: AccountDeletionTicket) async throws -> AccountDeletionStatus {
        guard ticket.projectID == Self.projectID else { throw AccountDeletionError.identity }
        let user = Auth.auth().currentUser
        guard user == nil || user?.uid == ticket.uid else { throw AccountDeletionError.identity }
        let payload = try await call("getAccountDeletionStatus", ["jobId": ticket.requestID, "receiptToken": ticket.receiptToken])
        // Discard responses crossing logout/login or A→B, including an initially
        // anonymous lookup that completed after B signed in. Do not sign B out.
        guard Auth.auth().currentUser === user else { throw AccountDeletionError.identity }
        return try parse(payload, ticket)
    }
    private func parse(_ p: [String: Any], _ ticket: AccountDeletionTicket) throws -> AccountDeletionStatus {
        guard ticket.projectID == Self.projectID, let job = p["jobId"] as? String, job == ticket.requestID,
              let state = p["status"] as? String, ["queued", "running", "retryable", "blocked_policy", "completed"].contains(state),
              let step = p["step"] as? String else { throw AccountDeletionError.response }
        return AccountDeletionStatus(jobID: job, state: state, step: step, blockers: (p["blockers"] as? [[String: Any]] ?? []).compactMap { $0["kind"] as? String })
    }
}
