import Foundation

@main struct Regression {
    static func main() throws {
        let qa = CommandLine.arguments.last == "qa"
        precondition(LocalQAConfiguration.isCompiledForQA == qa)
        let values: [String: Any] = ["projectID": LocalQAConfiguration.projectID, "host": "127.0.0.1",
            "authPort": 39099, "firestorePort": 38080, "functionsPort": 35001,
            "simulatorID": "00000000-0000-0000-0000-000000000001", "environmentID": "fixture"]
        let expected = try LocalQAConfiguration(info: ["VGLocalQA": values])
        unsetenv("VG_ACCOUNT_DELETION_EMULATOR"); unsetenv("VG_PERSISTENT_QA")
        let actual1 = try LocalQAConfiguration(info: ["VGLocalQA": values])
        precondition(actual1 == expected)
        setenv("VG_ACCOUNT_DELETION_EMULATOR", "0", 1)
        let actual2 = try LocalQAConfiguration(info: ["VGLocalQA": values])
        precondition(actual2 == expected)
        for (key, invalid): (String, Any) in [("projectID", "production"), ("host", "firebase.google.com"),
            ("authPort", 9099), ("firestorePort", 8080), ("functionsPort", 5001),
            ("simulatorID", ""), ("environmentID", "")] {
            var value = values; value[key] = invalid
            do { _ = try LocalQAConfiguration(info: ["VGLocalQA": value]); preconditionFailure("Invalid QA metadata accepted") }
            catch LocalQAConfiguration.ConfigurationError.invalid {}
        }
        do { _ = try LocalQAConfiguration(info: [:]); preconditionFailure("Missing QA metadata accepted") }
        catch LocalQAConfiguration.ConfigurationError.missing {}
        precondition(LocalQAConfiguration.networkFailureMessage.contains(qa ? "로컬 QA 서버" : "네트워크"))
        precondition(!LocalQAConfiguration.networkFailureMessage.contains("비밀번호"))
        print("PASS \(qa ? "LocalQA" : "standard"): build mode, launch-flag independence, invalid metadata blocked, network message distinct from credentials")
    }
}
