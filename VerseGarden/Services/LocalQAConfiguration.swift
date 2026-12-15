import Foundation

/// Build-time QA metadata only. No credentials, user IDs or mutable launch flags.
struct LocalQAConfiguration: Equatable {
    static let projectID = "demo-versegarden-deletion-phase1"
    static let googleAppID = "1:123456789:ios:123456789abcdef"
    static let host = "127.0.0.1"
    static let authPort = 39099
    static let firestorePort = 38080
    static let functionsPort = 35001
    let simulatorID: String
    let environmentID: String

    enum ConfigurationError: Error { case missing, invalid }
    init(info: [String: Any]) throws {
        guard let value = info["VGLocalQA"] as? [String: Any] else { throw ConfigurationError.missing }
        guard value["projectID"] as? String == Self.projectID,
              value["host"] as? String == Self.host,
              value["authPort"] as? Int == Self.authPort,
              value["firestorePort"] as? Int == Self.firestorePort,
              value["functionsPort"] as? Int == Self.functionsPort,
              let simulator = value["simulatorID"] as? String, UUID(uuidString: simulator) != nil,
              let environment = value["environmentID"] as? String, !environment.isEmpty else {
            throw ConfigurationError.invalid
        }
        simulatorID = simulator
        environmentID = environment
    }

    static var isCompiledForQA: Bool {
        #if LOCAL_QA
        return true
        #else
        return false
        #endif
    }

    static var networkFailureMessage: String {
        isCompiledForQA ? "로컬 QA 서버에 연결할 수 없습니다. QA시작.command 실행 상태를 확인해주세요."
            : "네트워크 연결을 확인해주세요."
    }
}
