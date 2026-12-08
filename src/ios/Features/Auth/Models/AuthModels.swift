import Foundation

public enum AuthValidationDefaults {
	public static let minimumPasswordLength = 6
	public static let minimumUsernameLength = 2
	public static let maximumUsernameLength = 32
}

public enum AuthMode: String, CaseIterable, Identifiable, Equatable, Sendable {
	case signIn
	case createAccount

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .signIn:
			return "Sign In"
		case .createAccount:
			return "Create Account"
		}
	}

	public var submitButtonTitle: String {
		switch self {
		case .signIn:
			return "Sign In"
		case .createAccount:
			return "Create Account"
		}
	}
}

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
