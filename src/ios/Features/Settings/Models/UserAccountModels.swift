import Foundation

public enum UserAccountDefaults {
	public static let defaultAvatarEmoji = "😊"
	public static let minimumUsernameLength = 2
	public static let maximumUsernameLength = 32
	public static let maximumDeviceNameUtf8Bytes = 64
	public static let curatedAvatarEmojis: [String] = [
		"😊", "🚀", "🛸", "🎈",
		"🦊", "🐱", "🌟", "🔥",
		"🎧", "🌈", "⚡️", "🌊",
		"🧭", "🛰️", "👨‍🚀", "👋🏽",
	]
}

public enum UserAccountValidationError: Error, LocalizedError, Equatable, Sendable {
	case emptyUsername
	case usernameTooShort(minimumLength: Int)
	case usernameTooLong(maximumLength: Int)
	case emptyDeviceName
	case deviceNameTooLong(maximumBytes: Int)
	case emptyEmail
	case invalidEmailFormat
	case invalidAvatarEmoji

	public var errorDescription: String? {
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
		case .emptyDeviceName:
			return AirShipLocalization.string("Device name cannot be empty.")
		case .deviceNameTooLong(let maximumBytes):
			return AirShipLocalization.string(
				"Device name cannot exceed \(maximumBytes) bytes."
			)
		case .emptyEmail:
			return AirShipLocalization.string("Email address cannot be empty.")
		case .invalidEmailFormat:
			return AirShipLocalization.string("Enter a valid email address.")
		case .invalidAvatarEmoji:
			return AirShipLocalization.string("Select a single valid emoji character.")
		}
	}
}

public enum UserAccountStorageError: Error, LocalizedError, Equatable, Sendable {
	case persistenceFailed(String)
	case accountDeletionFailed(String)

	public var errorDescription: String? {
		switch self {
		case .persistenceFailed(let reason):
			return AirShipLocalization.string("Unable to save account changes: \(reason)")
		case .accountDeletionFailed(let reason):
			return AirShipLocalization.string("Unable to delete account: \(reason)")
		}
	}
}

public func validateAccountUsername(_ rawUsername: String) -> Result<
	String, UserAccountValidationError
> {
	let trimmed = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
	guard !trimmed.isEmpty else {
		return .failure(.emptyUsername)
	}
	if trimmed.count < UserAccountDefaults.minimumUsernameLength {
		return .failure(.usernameTooShort(minimumLength: UserAccountDefaults.minimumUsernameLength))
	}
	if trimmed.count > UserAccountDefaults.maximumUsernameLength {
		return .failure(.usernameTooLong(maximumLength: UserAccountDefaults.maximumUsernameLength))
	}
	return .success(trimmed)
}

public func validateDeviceName(_ rawDeviceName: String) -> Result<
	String, UserAccountValidationError
> {
	let trimmed = rawDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
	guard !trimmed.isEmpty else {
		return .failure(.emptyDeviceName)
	}

	guard trimmed.utf8.count <= UserAccountDefaults.maximumDeviceNameUtf8Bytes else {
		return .failure(
			.deviceNameTooLong(maximumBytes: UserAccountDefaults.maximumDeviceNameUtf8Bytes)
		)
	}

	return .success(trimmed)
}

public func validateAccountEmail(_ rawEmail: String) -> Result<String, UserAccountValidationError> {
	let normalized = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
	guard !normalized.isEmpty else {
		return .failure(.emptyEmail)
	}
	guard isValidNormalizedEmail(normalized) else {
		return .failure(.invalidEmailFormat)
	}
	return .success(normalized)
}

public func validateAvatarEmoji(_ rawEmoji: String) -> Result<String, UserAccountValidationError> {
	let trimmed = rawEmoji.trimmingCharacters(in: .whitespacesAndNewlines)
	guard trimmed.count == 1, let singleCharacter = trimmed.first else {
		return .failure(.invalidAvatarEmoji)
	}
	guard isSingleEmojiCharacter(singleCharacter) else {
		return .failure(.invalidAvatarEmoji)
	}
	return .success(trimmed)
}

private func isValidNormalizedEmail(_ normalizedEmail: String) -> Bool {
	guard normalizedEmail.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
		return false
	}
	let addressParts = normalizedEmail.split(separator: "@", omittingEmptySubsequences: false)
	guard addressParts.count == 2 else {
		return false
	}
	let localPart = addressParts[0]
	let domainPart = addressParts[1]
	guard !localPart.isEmpty, hasValidEmailDomain(domainPart) else {
		return false
	}
	return true
}

private func hasValidEmailDomain(_ domainPart: Substring) -> Bool {
	let labels = domainPart.split(separator: ".", omittingEmptySubsequences: false)
	guard labels.count >= 2 else {
		return false
	}
	guard labels.allSatisfy({ !$0.isEmpty }), let topLevelLabel = labels.last else {
		return false
	}
	return topLevelLabel.count >= 2
}

private func isSingleEmojiCharacter(_ character: Character) -> Bool {
	let scalars = Array(character.unicodeScalars)
	if scalars.contains(where: { $0.properties.isEmojiPresentation }) {
		return true
	}
	if isRegionalIndicatorPair(scalars) {
		return true
	}
	return isModifiedEmojiScalarSequence(scalars)
}

private func isRegionalIndicatorPair(_ scalars: [Unicode.Scalar]) -> Bool {
	guard scalars.count == 2 else { return false }
	let regionalIndicatorRange: ClosedRange<UInt32> = 0x1F1E6...0x1F1FF
	return scalars.allSatisfy { regionalIndicatorRange.contains($0.value) }
}

private func isModifiedEmojiScalarSequence(_ scalars: [Unicode.Scalar]) -> Bool {
	guard scalars.count >= 2 else { return false }
	let hasEmojiScalar = scalars.contains { $0.properties.isEmoji }
	let hasPresentationModifier = scalars.contains { scalar in
		scalar.value == 0xFE0F || scalar.value == 0x20E3
	}
	return hasEmojiScalar && hasPresentationModifier
}

public struct UserAccountProfile: Equatable, Sendable {
	public let username: String
	public let email: String
	public let avatarEmoji: String

	public init(username: String, email: String, avatarEmoji: String) {
		self.username = username
		self.email = email
		self.avatarEmoji = avatarEmoji
	}

	public func updatingUsername(_ updatedUsername: String) -> UserAccountProfile {
		UserAccountProfile(username: updatedUsername, email: email, avatarEmoji: avatarEmoji)
	}

	public func updatingAvatarEmoji(_ updatedEmoji: String) -> UserAccountProfile {
		UserAccountProfile(username: username, email: email, avatarEmoji: updatedEmoji)
	}
}
