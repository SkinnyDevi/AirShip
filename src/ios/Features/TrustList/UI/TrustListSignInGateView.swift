import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct TrustListSignInGateView: View {
	public let onRequestSignIn: () -> Void

	public init(onRequestSignIn: @escaping () -> Void) {
		self.onRequestSignIn = onRequestSignIn
	}

	public var body: some View {
		VStack {
			Spacer()
			gateCard
			Spacer()
		}
		.padding(.horizontal)
	}

	private var gateCard: some View {
		VStack(spacing: 18) {
			gateHeader
			benefitsList
			signInButton
		}
		.padding(24)
		.frame(maxWidth: .infinity)
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var gateHeader: some View {
		VStack(spacing: 10) {
			Image(systemName: "lock.shield.fill")
				.font(.system(size: 42))
				.foregroundStyle(AirShipTheme.accentCyan)

			Text(airshipLocalized: "Sign In to Use Trust List")
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)
				.multilineTextAlignment(.center)

			Text(
				airshipLocalized:
					"Offline LAN Send & Receive remains available in guest mode with manual approval on every incoming transfer."
			)
			.font(.subheadline)
			.foregroundStyle(AirShipTheme.textSecondary)
			.multilineTextAlignment(.center)
		}
	}

	private var benefitsList: some View {
		VStack(alignment: .leading, spacing: 10) {
			benefitRow(
				iconName: "heart.fill",
				iconColor: AirShipTheme.accentHeart,
				description: AirShipLocalization.string("Enable auto-download from trusted peers")
			)
			benefitRow(
				iconName: "icloud.fill",
				iconColor: AirShipTheme.accentCyan,
				description: AirShipLocalization.string("Sync your Trust List across your devices")
			)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func benefitRow(iconName: String, iconColor: Color, description: String) -> some View {
		HStack(spacing: 10) {
			Image(systemName: iconName)
				.font(.subheadline)
				.foregroundStyle(iconColor)
				.frame(width: 22)

			Text(description)
				.font(.footnote)
				.foregroundStyle(AirShipTheme.textPrimary)
		}
	}

	private var signInButton: some View {
		Button(action: onRequestSignIn) {
			Text(airshipLocalized: "Sign In or Create Account")
				.font(.headline)
				.foregroundStyle(AirShipTheme.onAccentForeground)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 12)
				.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
	}
}
