import Foundation

public enum AuthValidationDefaults {
	public static let minimumPasswordLength = 8
	public static let maximumPasswordLength = 4096
	public static let minimumUsernameLength = 2
	public static let maximumUsernameLength = 32
	public static let allowedSpecialCharacters = "^$*.[]{}()?\"!@#%&/\\,><':;|_~`+=-"
}

public struct PasswordRequirementStatus: Equatable, Sendable {
	public let hasMinimumLength: Bool
	public let hasMaximumLength: Bool
	public let hasUppercase: Bool
	public let hasLowercase: Bool
	public let hasNumeric: Bool
	public let hasSpecialCharacter: Bool

	public var satisfiesAll: Bool {
		hasMinimumLength
			&& hasMaximumLength
			&& hasUppercase
			&& hasLowercase
			&& hasNumeric
			&& hasSpecialCharacter
	}

	public init(
		hasMinimumLength: Bool,
		hasMaximumLength: Bool,
		hasUppercase: Bool,
		hasLowercase: Bool,
		hasNumeric: Bool,
		hasSpecialCharacter: Bool
	) {
		self.hasMinimumLength = hasMinimumLength
		self.hasMaximumLength = hasMaximumLength
		self.hasUppercase = hasUppercase
		self.hasLowercase = hasLowercase
		self.hasNumeric = hasNumeric
		self.hasSpecialCharacter = hasSpecialCharacter
	}
}

public enum AuthMode: String, CaseIterable, Identifiable, Equatable, Sendable {
	case signIn
	case createAccount

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .signIn:
			return AirShipLocalization.string("Sign In")
		case .createAccount:
			return AirShipLocalization.string("Create Account")
		}
	}

	public var submitButtonTitle: String {
		switch self {
		case .signIn:
			return AirShipLocalization.string("Sign In")
		case .createAccount:
			return AirShipLocalization.string("Create Account")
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
