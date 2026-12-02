@_exported import Foundation
// Synthetic authentication for the isolated regression executable.
public struct User {
    public let uid: String
    public var email: String? { nil }
    public init(_ uid: String) { self.uid = uid }
}

@MainActor
public final class Auth {
    private static let shared = Auth()
    public static func auth() -> Auth { shared }
    public var currentUser: User?
}
