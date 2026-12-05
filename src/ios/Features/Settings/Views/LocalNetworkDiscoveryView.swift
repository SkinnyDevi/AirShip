import SwiftUI

// -----------------------------------------------------------------------------
// 1. State Color Helper
// -----------------------------------------------------------------------------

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

// -----------------------------------------------------------------------------
// 2. Local Network Discovery & Security Sub-Screen
// -----------------------------------------------------------------------------

public struct LocalNetworkDiscoveryView: View {
	@ObservedObject public var viewModel: SettingsViewModel
	@State private var isResetIdentityConfirmationPresented = false

	public init(viewModel: SettingsViewModel) {
		self.viewModel = viewModel
	}

	public var body: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()
			discoveryScrollContent
		}
		.navigationTitle("Local Network Discovery")
		#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
		#endif
		.onAppear {
			viewModel.refreshNetworkStatus()
		}
		.confirmationDialog(
			"Reset Identity Certificate?",
			isPresented: $isResetIdentityConfirmationPresented,
			titleVisibility: .visible
		) {
			resetConfirmationButtons
		} message: {
			Text("Peers that previously trusted this device will need to verify your new fingerprint.")
		}
	}

	private var discoveryScrollContent: some View {
		ScrollView {
			VStack(spacing: 16) {
				networkStatusCard
				securityIdentityCard
				storageDestinationCard
			}
			.padding()
		}
	}

	private var networkStatusCard: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Network Discovery")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			interfaceStatusRow
			restartInterfaceButton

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
			Text("Interface Status")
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
					? "Reconnecting Interface..."
					: "Restart Network Interface"
			)
			.foregroundStyle(AirShipTheme.accentCyan)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.vertical, 4)
	}

	private var securityIdentityCard: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Security & Identity")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			fingerprintBlock

			if let statusBanner = viewModel.statusBannerMessage {
				Text(statusBanner)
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
			Text("Certificate Fingerprint")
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
			Text("Reset Identity Certificate")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(.red)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.top, 4)
		}
		.buttonStyle(.plain)
	}

	private var storageDestinationCard: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text("Files & Storage")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)
			HStack {
				Text("Save Location")
					.foregroundStyle(AirShipTheme.textPrimary)
				Spacer()
				Text(viewModel.downloadDestinationPath)
					.foregroundStyle(AirShipTheme.textSecondary)
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	@ViewBuilder
	private var resetConfirmationButtons: some View {
		Button("Reset Certificate", role: .destructive) {
			viewModel.resetCertificateIdentity()
		}
		Button("Cancel", role: .cancel) {}
	}
}
