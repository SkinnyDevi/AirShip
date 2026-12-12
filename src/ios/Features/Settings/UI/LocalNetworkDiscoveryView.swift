import AirShipDomain
import AirShipDesignSystem
import SwiftUI

private func networkStateIndicatorColor(for state: NetworkInterfaceState) -> Color {
	switch state {
	case .active:
		return .green
	case .starting, .waitingForPermission, .reconnecting:
		return .orange
	case .failed, .stopped:
		return .red
	}
}

public struct LocalNetworkDiscoveryView: View {
	@ObservedObject public var viewModel: LocalNetworkDiscoveryViewModel
	@State private var isResetIdentityConfirmationPresented = false

	public init(viewModel: LocalNetworkDiscoveryViewModel) {
		self.viewModel = viewModel
	}

	public var body: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()
			discoveryScrollContent
		}
		.navigationTitle(AirShipLocalization.string("Local Network Discovery"))
		#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
		#endif
		.onAppear {
			viewModel.refreshNetworkStatus()
			viewModel.refreshFingerprint()
		}
		.confirmationDialog(
			AirShipLocalization.string(
				"localNetwork.resetIdentity.dialogTitle",
				defaultValue: "Reset Identity Certificate?"
			),
			isPresented: $isResetIdentityConfirmationPresented,
			titleVisibility: .visible
		) {
			resetConfirmationButtons
		} message: {
			Text(
				airshipLocalized:
					"Peers that previously trusted this device will need to verify your new fingerprint."
			)
		}
	}

	private var discoveryScrollContent: some View {
		ScrollView {
			VStack(spacing: 16) {
				networkStatusCard
				securityIdentityCard
			}
			.padding()
		}
	}

	private var networkStatusCard: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text(airshipLocalized: "Network Discovery")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			interfaceStatusRow
			restartInterfaceButton
			openSystemSettingsButton

			if let networkActionMessage = viewModel.networkActionMessage {
				Text(networkActionMessage)
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var interfaceStatusRow: some View {
		HStack {
			Text(airshipLocalized: "Interface Status")
				.foregroundStyle(AirShipTheme.textPrimary)
			Spacer()
			Text(viewModel.networkStatusDescription)
				.foregroundStyle(networkStateIndicatorColor(for: viewModel.networkInterfaceState))
				.multilineTextAlignment(.trailing)
		}
	}

	private var restartInterfaceButton: some View {
		Button {
			viewModel.reconnectNetworkInterface()
		} label: {
			restartInterfaceButtonLabel
		}
		.buttonStyle(.plain)
		.disabled(viewModel.isReconnectingInterface)
	}

	private var restartInterfaceButtonLabel: some View {
		HStack(spacing: 8) {
			if viewModel.isReconnectingInterface {
				ProgressView()
					.tint(AirShipTheme.accentCyan)
			} else {
				Image(systemName: "arrow.clockwise")
					.foregroundStyle(AirShipTheme.accentCyan)
			}
			Text(
				viewModel.isReconnectingInterface
					? AirShipLocalization.string("Reconnecting Interface...")
					: AirShipLocalization.string("Restart Network Interface")
			)
			.foregroundStyle(AirShipTheme.accentCyan)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.vertical, 4)
	}

	private var openSystemSettingsButton: some View {
		Button {
			viewModel.openLocalNetworkSettings()
		} label: {
			Label(
				AirShipLocalization.string("Open Local Network Settings"),
				systemImage: "gear"
			)
				.foregroundStyle(AirShipTheme.textPrimary)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.vertical, 4)
		}
		.buttonStyle(.plain)
	}

	private var securityIdentityCard: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text(airshipLocalized: "Security & Identity")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			fingerprintBlock

			if let identityStatusMessage = viewModel.identityStatusMessage {
				Text(identityStatusMessage)
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}

			resetIdentityButton
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var fingerprintBlock: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(airshipLocalized: "Certificate Fingerprint")
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
			Text(viewModel.certificateFingerprint)
				.font(.system(size: 11, design: .monospaced))
				.foregroundStyle(AirShipTheme.textPrimary)
		}
	}

	private var resetIdentityButton: some View {
		Button(role: .destructive) {
			isResetIdentityConfirmationPresented = true
		} label: {
			Text(airshipLocalized: "Reset Identity Certificate")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(.red)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.top, 4)
		}
		.buttonStyle(.plain)
	}

	@ViewBuilder
	private var resetConfirmationButtons: some View {
		Button(AirShipLocalization.string("Reset Certificate"), role: .destructive) {
			viewModel.resetCertificateIdentity()
		}
		Button(AirShipLocalization.string("Cancel"), role: .cancel) {}
	}
}
