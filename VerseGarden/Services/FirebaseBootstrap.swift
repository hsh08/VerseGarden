import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import Foundation

@MainActor
enum FirebaseBootstrap {
    static func configure() {
        #if LOCAL_QA
        // A LocalQA binary never selects production, even on an icon launch.
        guard (try? LocalQAConfiguration(info: Bundle.main.infoDictionary ?? [:])) != nil else {
            fatalError("LocalQA build metadata is missing or invalid; Firebase startup blocked.")
        }
        configureEmulators()
        #elseif DEBUG
        if ProcessInfo.processInfo.environment["VG_ACCOUNT_DELETION_EMULATOR"] == "1" {
            configureEmulators()
        } else {
            FirebaseApp.configure()
        }
        #else
        FirebaseApp.configure()
        #endif
        #if DEBUG
        let local = FirebaseApp.app()?.options.projectID == LocalQAConfiguration.projectID
        print("VerseGarden Firebase mode=\(local ? "local-emulator" : "standard")")
        if local { print("VerseGarden Firebase endpoints=127.0.0.1 Auth:39099 Firestore:38080 Functions:35001") }
        #endif
    }

    #if DEBUG
    private static func configureEmulators() {
        // Keep the existing default app name/googleAppID: same Keychain namespace.
        let options = FirebaseOptions(googleAppID: LocalQAConfiguration.googleAppID, gcmSenderID: "123456789")
        options.projectID = LocalQAConfiguration.projectID
        options.apiKey = "fake-api-key-for-emulator-only"
        FirebaseApp.configure(options: options)
        Auth.auth().useEmulator(withHost: LocalQAConfiguration.host, port: LocalQAConfiguration.authPort)
        let database = Firestore.firestore()
        database.useEmulator(withHost: LocalQAConfiguration.host, port: LocalQAConfiguration.firestorePort)
        let settings = database.settings
        settings.isSSLEnabled = false
        settings.cacheSettings = MemoryCacheSettings()
        database.settings = settings
        Functions.functions(region: "us-central1").useEmulator(withHost: LocalQAConfiguration.host, port: LocalQAConfiguration.functionsPort)
    }
    #endif
}
