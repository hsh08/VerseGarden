import FirebaseAuth
import Foundation

struct AccountSession: Equatable {
    let userID: String
    private let generation = UUID()
    private let deletionEpoch: Int

    init(userID: String) { self.userID = userID; deletionEpoch = AccountDataAccess.epoch(userID) }

    @MainActor
    func isCurrent(in active: Self?) -> Bool {
        active == self && Auth.auth().currentUser?.uid == userID && AccountDataAccess.isCurrent(userID, epoch: deletionEpoch)
    }
}


// Thread-safe lifecycle fence shared by UI saves and non-main-actor service guards.
enum AccountDataAccess {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var blocked = Set<String>()
        var epochs: [String: Int] = [:]
    }
    private static let state = State()
    static func epoch(_ uid: String) -> Int { state.lock.withLock { state.epochs[uid, default: 0] } }
    static func isAllowed(_ uid: String?) -> Bool {
        guard let uid, !uid.isEmpty else { return false }
        return state.lock.withLock { !state.blocked.contains(uid) }
    }
    static func isCurrent(_ uid: String, epoch: Int) -> Bool {
        state.lock.withLock { !state.blocked.contains(uid) && state.epochs[uid, default: 0] == epoch }
    }
    static func block(_ uid: String) {
        state.lock.withLock {
            if state.blocked.insert(uid).inserted { state.epochs[uid, default: 0] += 1 }
        }
    }
}
