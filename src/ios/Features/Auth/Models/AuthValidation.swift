import Foundation

public static final class AuthValidation {
	public static func validateAuthEmail(_ rawEmail: String) -> Result<String, AuthError> {
		let normalized = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		guard !normalized.isEmpty else {
			return .failure(.emptyEmail)
		}
		guard isValidNormalizedAuthEmail(normalized) else {
			return .failure(.invalidEmailFormat)
		}
		return .success(normalized)
	}

	public static func validateAuthPassword(
		_ rawPassword: String,
		enforceMinimumLength: Bool = true
	) -> Result<String, AuthError> {
		guard !rawPassword.isEmpty else {
			return .failure(.emptyPassword)
		}
		if enforceMinimumLength, rawPassword.count < AuthValidationDefaults.minimumPasswordLength {
			return .failure(.weakPassword(minimumLength: AuthValidationDefaults.minimumPasswordLength))
		}
		return .success(rawPassword)
	}

	public static func validatePasswordConfirmation(
		password: String,
		confirmation: String
	) -> Result<Void, AuthError> {
		guard password == confirmation else {
			return .failure(.passwordsDoNotMatch)
		}

		return .success(())
	}

	public static func validateAuthUsername(_ rawUsername: String) -> Result<String, AuthError> {
		let trimmed = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else {
			return .failure(.emptyUsername)
		}

		if trimmed.count < AuthValidationDefaults.minimumUsernameLength {
			return .failure(
				.usernameTooShort(minimumLength: AuthValidationDefaults.minimumUsernameLength))
		}

		if trimmed.count > AuthValidationDefaults.maximumUsernameLength {
			return .failure(.usernameTooLong(maximumLength: AuthValidationDefaults.maximumUsernameLength))
		}

		return .success(trimmed)
	}

	private static func isValidNormalizedAuthEmail(_ normalizedEmail: String) -> Bool {
		guard normalizedEmail.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
			return false
		}
		let parts = normalizedEmail.split(separator: "@", omittingEmptySubsequences: false)
		guard parts.count == 2, !parts[0].isEmpty else {
			return false
		}
		return hasValidAuthEmailDomain(parts[1])
	}

	private static func hasValidAuthEmailDomain(_ domainPart: Substring) -> Bool {
		let labels = domainPart.split(separator: ".", omittingEmptySubsequences: false)
		guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }), let tld = labels.last else {
			return false
		}
		return tld.count >= 2
	}

}
