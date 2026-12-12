import AirShipDomain
import SwiftUI

private struct PasswordRequirementRule: Identifiable {
	let id: String
	let label: String
	let isSatisfied: Bool
}

public struct PasswordRequirementsChecklistView: View {
	public let requirements: PasswordRequirementStatus
	public let passwordsMatch: Bool?

	public init(
		requirements: PasswordRequirementStatus,
		passwordsMatch: Bool? = nil
	) {
		self.requirements = requirements
		self.passwordsMatch = passwordsMatch
	}

	public var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(airshipLocalized: "Password Requirements")
				.font(.caption.weight(.semibold))
				.foregroundStyle(AirShipTheme.textSecondary)

			ForEach(requirementRules) { rule in
				requirementRow(label: rule.label, isSatisfied: rule.isSatisfied)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private var requirementRules: [PasswordRequirementRule] {
		var rules: [PasswordRequirementRule] = [
			PasswordRequirementRule(
				id: "length",
				label: AirShipLocalization.string(
					"\(AuthValidationDefaults.minimumPasswordLength)–\(AuthValidationDefaults.maximumPasswordLength) characters"
				),
				isSatisfied: requirements.hasMinimumLength && requirements.hasMaximumLength
			),
			PasswordRequirementRule(
				id: "uppercase",
				label: AirShipLocalization.string("At least one uppercase letter"),
				isSatisfied: requirements.hasUppercase
			),
			PasswordRequirementRule(
				id: "lowercase",
				label: AirShipLocalization.string("At least one lowercase letter"),
				isSatisfied: requirements.hasLowercase
			),
			PasswordRequirementRule(
				id: "numeric",
				label: AirShipLocalization.string("At least one numeric character"),
				isSatisfied: requirements.hasNumeric
			),
			PasswordRequirementRule(
				id: "special",
				label: AirShipLocalization.string("At least one special character"),
				isSatisfied: requirements.hasSpecialCharacter
			),
		]
		if let passwordsMatch {
			rules.append(
				PasswordRequirementRule(
					id: "match",
					label: AirShipLocalization.string("Passwords match"),
					isSatisfied: passwordsMatch
				)
			)
		}
		return rules
	}

	private func requirementRow(label: String, isSatisfied: Bool) -> some View {
		HStack(spacing: 8) {
			Image(systemName: isSatisfied ? "checkmark.circle.fill" : "circle")
				.font(.caption)
				.foregroundStyle(isSatisfied ? AirShipTheme.accentCyan : AirShipTheme.textSecondary)

			Text(label)
				.font(.caption)
				.foregroundStyle(isSatisfied ? AirShipTheme.textPrimary : AirShipTheme.textSecondary)
		}
	}
}
