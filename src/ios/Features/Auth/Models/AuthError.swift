import Foundation

public enum AuthError: Error, LocalizedError, Equatable, Sendable {
	case authenticationRequired
	case emptyEmail
	case invalidEmailFormat
	case emptyPassword
	case weakPassword(minimumLength: Int)
	case passwordTooLong(maximumLength: Int)
	case passwordMissingUppercase
	case passwordMissingLowercase
	case passwordMissingNumeric
	case passwordMissingSpecialCharacter
	case passwordsDoNotMatch
	case emptyUsername
	case usernameTooShort(minimumLength: Int)
	case usernameTooLong(maximumLength: Int)
	case invalidCredentials
	case emailAlreadyInUse
	case requiresRecentLogin
	case networkUnavailable
	case operationFailed(String)

	public var errorDescription: String? {
		if let credentialMessage = credentialValidationDescription {
			return credentialMessage
		}
		if let accountMessage = accountValidationDescription {
			return accountMessage
		}
		return serviceFailureDescription
	}

	private var credentialValidationDescription: String? {
		switch self {
		case .emptyEmail:
			return "Email address cannot be empty."
		case .invalidEmailFormat:
			return "Enter a valid email address."
		case .emptyPassword:
			return "Password cannot be empty."
		case .weakPassword(let minimumLength):
			return "Password must be at least \(minimumLength) characters."
		case .passwordTooLong(let maximumLength):
			return "Password cannot exceed \(maximumLength) characters."
		case .passwordMissingUppercase:
			return "Password must include at least one uppercase letter."
		case .passwordMissingLowercase:
			return "Password must include at least one lowercase letter."
		case .passwordMissingNumeric:
			return "Password must include at least one numeric character."
		case .passwordMissingSpecialCharacter:
			return "Password must include at least one special character."
		case .passwordsDoNotMatch:
			return "Passwords do not match."
		default:
			return nil
		}
	}

	private var accountValidationDescription: String? {
		switch self {
		case .emptyUsername:
			return "Username cannot be empty."
		case .usernameTooShort(let minimumLength):
			return "Username must be at least \(minimumLength) characters."
		case .usernameTooLong(let maximumLength):
			return "Username cannot exceed \(maximumLength) characters."
		default:
			return nil
		}
	}

	private var serviceFailureDescription: String? {
		switch self {
		case .authenticationRequired:
			return "Sign in with an AirShip account to manage your Trust List and enable auto-download."
		case .invalidCredentials:
			return "Invalid email or password."
		case .emailAlreadyInUse:
			return "An account with this email already exists."
		case .requiresRecentLogin:
			return "Please re-enter your password to continue."
		case .networkUnavailable:
			return "Network connection unavailable. Try again when online."
		case .operationFailed(let reason):
			return "Authentication failed: \(reason)"
		default:
			return nil
		}
	}
}
