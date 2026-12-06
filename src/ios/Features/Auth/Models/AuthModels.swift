import Foundation

public struct AuthenticatedAccount: Equatable, Sendable {
	public let uid: String
	public let email: String
	public let displayName: String?

	public init(uid: String, email: String, displayName: String? = nil) {
		self.uid = uid
		self.email = email
		self.displayName = displayName
	}
}

public enum AuthSessionState: Equatable, Sendable {
	case signedOut
	case signedIn(AuthenticatedAccount)

	public var isAuthenticated: Bool {
		switch self {
		case .signedOut:
			return false
		case .signedIn:
			return true
		}
	}
}

public enum AuthError: Error, LocalizedError, Equatable, Sendable {
	case authenticationRequired

	public var errorDescription: String? {
		switch self {
		case .authenticationRequired:
			return "Sign in with an AirShip account to manage your Trust List and enable auto-download."
		}
	}
}
