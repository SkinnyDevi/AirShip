import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct SettingsGuestAccountCard: View {
	public let onRequestSignIn: () -> Void

	public init(onRequestSignIn: @escaping () -> Void) {
		self.onRequestSignIn = onRequestSignIn
	}

	public var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			cardHeader
			signInButton
		}
		.padding(18)
		.frame(maxWidth: .infinity, alignment: .leading)
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var cardHeader: some View {
		HStack(alignment: .top, spacing: 12) {
			Image(systemName: "person.crop.circle.badge.plus")
				.font(.system(size: 26))
				.foregroundStyle(AirShipTheme.accentCyan)

			VStack(alignment: .leading, spacing: 3) {
				Text(airshipLocalized: "Cloud Account")
					.font(.headline)
					.foregroundStyle(AirShipTheme.textPrimary)
				Text(airshipLocalized: "Sign in to sync your Trust List and enable auto-download.")
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}
		}
	}

	private var signInButton: some View {
		Button(action: onRequestSignIn) {
			Text(airshipLocalized: "Sign In / Create Account")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.onAccentForeground)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 10)
				.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
	}
}
