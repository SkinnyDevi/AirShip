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
	case accountNotFound
	case emailDomainNotFound
	case emailAlreadyInUse
	case requiresRecentLogin
	case tooManyRequests
	case networkUnavailable
	case operationFailed(String)

	public var errorDescription: String? {
		if let credentialMessage = credentialValidationDescription {
			return credentialMessage
		}

		if let accountMessage = accountValidationDescription {
			return accountMessage
		}

		if let emailLookupMessage = emailLookupFailureDescription {
			return emailLookupMessage
		}

		return serviceFailureDescription
	}

	private var credentialValidationDescription: String? {
		switch self {
		case .emptyEmail:
			return AirShipLocalization.string("Email address cannot be empty.")
		case .invalidEmailFormat:
			return AirShipLocalization.string("Enter a valid email address.")
		case .emptyPassword:
			return AirShipLocalization.string("Password cannot be empty.")
		case .weakPassword(let minimumLength):
			return AirShipLocalization.string(
				"Password must be at least \(minimumLength) characters."
			)
		case .passwordTooLong(let maximumLength):
			return AirShipLocalization.string(
				"Password cannot exceed \(maximumLength) characters."
			)
		case .passwordMissingUppercase:
			return AirShipLocalization.string(
				"Password must include at least one uppercase letter."
			)
		case .passwordMissingLowercase:
			return AirShipLocalization.string(
				"Password must include at least one lowercase letter."
			)
		case .passwordMissingNumeric:
			return AirShipLocalization.string(
				"Password must include at least one numeric character."
			)
		case .passwordMissingSpecialCharacter:
			return AirShipLocalization.string(
				"Password must include at least one special character."
			)
		case .passwordsDoNotMatch:
			return AirShipLocalization.string("Passwords do not match.")
		default:
			return nil
		}
	}

	private var accountValidationDescription: String? {
		switch self {
		case .emptyUsername:
			return AirShipLocalization.string("Username cannot be empty.")
		case .usernameTooShort(let minimumLength):
			return AirShipLocalization.string(
				"Username must be at least \(minimumLength) characters."
			)
		case .usernameTooLong(let maximumLength):
			return AirShipLocalization.string(
				"Username cannot exceed \(maximumLength) characters."
			)
		default:
			return nil
		}
	}

	private var emailLookupFailureDescription: String? {
		switch self {
		case .accountNotFound:
			return AirShipLocalization.string("No account found with this email address.")
		case .emailDomainNotFound:
			return AirShipLocalization.string(
				"This email domain does not exist or cannot receive email."
			)
		default:
			return nil
		}
	}

	private var serviceFailureDescription: String? {
		switch self {
		case .authenticationRequired:
			return AirShipLocalization.string(
				"Sign in with an AirShip account to manage your Trust List and enable auto-download."
			)
		case .invalidCredentials:
			return AirShipLocalization.string("Invalid email or password.")
		case .emailAlreadyInUse:
			return AirShipLocalization.string("An account with this email already exists.")
		case .requiresRecentLogin:
			return AirShipLocalization.string("Please re-enter your password to continue.")
		case .tooManyRequests:
			return AirShipLocalization.string("Too many requests. Please wait a moment and try again.")
		case .networkUnavailable:
			return AirShipLocalization.string(
				"Network connection unavailable. Try again when online."
			)
		case .operationFailed(let reason):
			return AirShipLocalization.string("Authentication failed: \(reason)")
		default:
			return nil
		}
	}
}
