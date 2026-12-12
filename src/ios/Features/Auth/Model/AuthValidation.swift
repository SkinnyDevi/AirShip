import Foundation

public enum AuthValidation {
	private static let specialCharacterSet = CharacterSet(
		charactersIn: AuthValidationDefaults.allowedSpecialCharacters)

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

	public static func evaluatePasswordRequirements(_ rawPassword: String)
		-> PasswordRequirementStatus
	{
		PasswordRequirementStatus(
			hasMinimumLength: rawPassword.count >= AuthValidationDefaults.minimumPasswordLength,
			hasMaximumLength: rawPassword.count <= AuthValidationDefaults.maximumPasswordLength,
			hasUppercase: rawPassword.contains(where: \.isUppercase),
			hasLowercase: rawPassword.contains(where: \.isLowercase),
			hasNumeric: rawPassword.contains { $0.isASCII && $0.isNumber },
			hasSpecialCharacter: containsAllowedSpecialCharacter(rawPassword)
		)
	}

	public static func validateAuthPassword(
		_ rawPassword: String,
		enforceMinimumLength: Bool = true
	) -> Result<String, AuthError> {
		guard !rawPassword.isEmpty else {
			return .failure(.emptyPassword)
		}

		guard enforceMinimumLength else {
			return .success(rawPassword)
		}

		return validatePasswordPolicy(rawPassword)
	}

	private static func validatePasswordPolicy(_ rawPassword: String) -> Result<String, AuthError> {
		let requirements = evaluatePasswordRequirements(rawPassword)
		if let lengthFailure = firstLengthFailure(for: requirements) {
			return .failure(lengthFailure)
		}

		if let characterFailure = firstCharacterClassFailure(for: requirements) {
			return .failure(characterFailure)
		}

		return .success(rawPassword)
	}

	private static func firstLengthFailure(for status: PasswordRequirementStatus) -> AuthError? {
		guard status.hasMinimumLength else {
			return .weakPassword(minimumLength: AuthValidationDefaults.minimumPasswordLength)
		}

		guard status.hasMaximumLength else {
			return .passwordTooLong(maximumLength: AuthValidationDefaults.maximumPasswordLength)
		}

		return nil
	}

	private static func firstCharacterClassFailure(for status: PasswordRequirementStatus)
		-> AuthError?
	{
		let checks: [(isSatisfied: Bool, error: AuthError)] = [
			(status.hasUppercase, .passwordMissingUppercase),
			(status.hasLowercase, .passwordMissingLowercase),
			(status.hasNumeric, .passwordMissingNumeric),
			(status.hasSpecialCharacter, .passwordMissingSpecialCharacter),
		]
		return checks.first { !$0.isSatisfied }?.error
	}

	private static func containsAllowedSpecialCharacter(_ rawPassword: String) -> Bool {
		rawPassword.unicodeScalars.contains { specialCharacterSet.contains($0) }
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
