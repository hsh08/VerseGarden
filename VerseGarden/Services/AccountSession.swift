import FirebaseAuth
import Foundation

struct AccountSession: Equatable {
    let userID: String
    private let generation = UUID()

    init(userID: String) { self.userID = userID }

    @MainActor
    func isCurrent(in active: Self?) -> Bool {
        active == self && Auth.auth().currentUser?.uid == userID
    }
}
