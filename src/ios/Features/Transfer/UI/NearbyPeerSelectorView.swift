import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct NearbyPeerSelectorView: View {
	@StateObject private var viewModel: NearbyPeerSelectorViewModel
	@Environment(\.dismiss) private var dismiss

	public init(viewModel: @autoclosure @escaping @MainActor () -> NearbyPeerSelectorViewModel) {
		self._viewModel = StateObject(wrappedValue: viewModel())
	}

	public var body: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()

			VStack(spacing: 16) {
				packageSummaryCard
				recipientContent
				Spacer(minLength: 0)
			}
			.padding(.top)
		}
		.navigationTitle(AirShipLocalization.string("Select Recipient"))
		#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar(.visible, for: .navigationBar)
		#endif
		.toolbar {
			ToolbarItem(placement: .primaryAction) {
				refreshPeersButton
			}
		}
		.task {
			await viewModel.loadNearbyPeers()
			await viewModel.startObservingNearbyPeers()
		}
		.alert(AirShipLocalization.string("Transfer Error"), isPresented: errorAlertBinding) {
			Button(AirShipLocalization.string("OK"), role: .cancel) {
				viewModel.dismissError()
			}
		} message: {
			Text(viewModel.errorMessage ?? "")
		}
	}

	private var refreshPeersButton: some View {
		Button {
			Task { await viewModel.refreshNearbyPeers() }
		} label: {
			Image(systemName: "arrow.clockwise")
				.foregroundStyle(AirShipTheme.accentCyan)
		}
		.disabled(viewModel.isDiscoveringPeers)
	}

	private var packageSummaryCard: some View {
		HStack {
			Image(systemName: "shippingbox.fill")
				.font(.title3)
				.foregroundStyle(AirShipTheme.accentCyan)

			VStack(alignment: .leading, spacing: 2) {
				Text(airshipLocalized: "Ready to send \(viewModel.stagedItems.count) items")
					.font(.subheadline.weight(.semibold))
					.foregroundStyle(AirShipTheme.textPrimary)
				Text(formattedByteSize(viewModel.totalStagedByteSize))
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}

			Spacer()
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
		.padding(.horizontal)
	}

	@ViewBuilder
	private var recipientContent: some View {
		switch viewModel.transferState {
		case .sending:
			sendingProgressView
		case .completed:
			completedTransferView
		case .ready, .failed:
			peerSelectionContent
		}
	}

	@ViewBuilder
	private var peerSelectionContent: some View {
		Group {
			switch viewModel.displayMode {
			case .radar:
				radarSelectionContent
			case .list:
				listSelectionContent
			}
		}
		.animation(.spring(duration: 0.35, bounce: 0.2), value: viewModel.displayMode)
	}

	private var radarSelectionContent: some View {
		VStack(spacing: 14) {
			Spacer(minLength: 0)
			PeerRadarView(nearbyPeers: viewModel.nearbyPeers) { selectedPeer in
				Task { await viewModel.dispatchPackage(to: selectedPeer.id) }
			}
			showListModeButton
			radarStatusSection
			Spacer(minLength: 0)
		}
		.padding(.horizontal)
	}

	private var showListModeButton: some View {
		Button {
			viewModel.showPeerList()
		} label: {
			Image(systemName: "ellipsis")
				.font(.system(size: 18, weight: .semibold))
				.foregroundStyle(AirShipTheme.accentCyan)
				.frame(width: 52, height: 36)
				.glassEffect(.regular.interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(AirShipLocalization.string("Show nearby users in a list"))
	}

	@ViewBuilder
	private var radarStatusSection: some View {
		if viewModel.nearbyPeers.isEmpty && viewModel.isDiscoveringPeers {
			HStack(spacing: 8) {
				ProgressView()
					.controlSize(.small)
					.tint(AirShipTheme.accentCyan)
				Text(airshipLocalized: "Searching for nearby users...")
					.font(.subheadline)
					.foregroundStyle(AirShipTheme.textSecondary)
			}
		} else if viewModel.nearbyPeers.isEmpty {
			emptyRadarStatus
		} else {
			Text(airshipLocalized: "Tap a nearby user to send")
				.font(.subheadline.weight(.medium))
				.foregroundStyle(AirShipTheme.textSecondary)
		}
	}

	private var emptyRadarStatus: some View {
		VStack(spacing: 8) {
			Text(airshipLocalized: "No nearby users found")
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)
			Text(airshipLocalized: "Make sure recipients are on the same Wi-Fi network.")
				.font(.footnote)
				.foregroundStyle(AirShipTheme.textSecondary)
				.multilineTextAlignment(.center)
			scanAgainButton
		}
	}

	private var listSelectionContent: some View {
		VStack(spacing: 14) {
			listModeBody
			showRadarModeButton
		}
	}

	@ViewBuilder
	private var listModeBody: some View {
		if viewModel.isDiscoveringPeers && viewModel.nearbyPeers.isEmpty {
			scanningPeersView
		} else if viewModel.nearbyPeers.isEmpty {
			emptyPeersView
		} else {
			nearbyPeersList
		}
	}

	private var showRadarModeButton: some View {
		Button {
			viewModel.showPeerRadar()
		} label: {
			Label(
				AirShipLocalization.string("Radar View"),
				systemImage: "dot.radiowaves.left.and.right"
			)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)
				.padding(.horizontal, 18)
				.padding(.vertical, 10)
				.glassEffect(.regular.interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
	}

	private var scanningPeersView: some View {
		VStack(spacing: 20) {
			Spacer()
			BlimpLogoView(size: 96)
			ProgressView()
				.tint(AirShipTheme.accentCyan)
			Text(airshipLocalized: "Searching for nearby users...")
				.font(.headline)
				.foregroundStyle(AirShipTheme.textPrimary)
			Spacer()
		}
	}

	private var emptyPeersView: some View {
		VStack(spacing: 16) {
			Spacer()
			BlimpLogoView(size: 96)
			Text(airshipLocalized: "No nearby users found")
				.font(.headline)
				.foregroundStyle(AirShipTheme.textPrimary)
			Text(airshipLocalized: "Make sure recipients are on the same Wi-Fi network.")
				.font(.subheadline)
				.foregroundStyle(AirShipTheme.textSecondary)
				.multilineTextAlignment(.center)
				.padding(.horizontal, 24)
			scanAgainButton
			Spacer()
		}
	}

	private var scanAgainButton: some View {
		Button {
			Task { await viewModel.refreshNearbyPeers() }
		} label: {
			Text(airshipLocalized: "Scan Again")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.primaryDarkBackground)
				.padding(.horizontal, 24)
				.padding(.vertical, 12)
				.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
	}

	private var nearbyPeersList: some View {
		List(viewModel.nearbyPeers, rowContent: peerRow)
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
			.padding(.horizontal)
	}

	private func peerRow(_ peer: PeerBridgeModel) -> some View {
		HStack(spacing: 14) {
			PeerEmojiAvatarView(emoji: peer.avatarEmoji, diameter: 36)

			VStack(alignment: .leading, spacing: 2) {
				HStack(spacing: 6) {
					Text(peer.displayAlias)
						.font(.headline)
						.foregroundStyle(AirShipTheme.textPrimary)
					if peer.isOwnAccountDevice {
						Text(airshipLocalized: "My Device")
							.font(.caption2.weight(.semibold))
							.foregroundStyle(AirShipTheme.accentCyan)
							.padding(.horizontal, 6)
							.padding(.vertical, 2)
							.glassEffect(.regular, in: .capsule)
					}
				}
				Text(formattedPeerSubtitle(for: peer))
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}

			Spacer()
			peerRowTrailingActions(for: peer)
		}
		.listRowBackground(Color.clear)
	}

	@ViewBuilder
	private func peerRowTrailingActions(for peer: PeerBridgeModel) -> some View {
		if peer.isTrusted {
			Image(systemName: "heart.fill")
				.font(.system(size: 16))
				.foregroundStyle(AirShipTheme.accentHeart)
		}

		Button {
			Task { await viewModel.dispatchPackage(to: peer.id) }
		} label: {
			Image(systemName: "paperplane.circle.fill")
				.font(.system(size: 28))
				.foregroundStyle(AirShipTheme.accentCyan)
		}
		.buttonStyle(.plain)
	}

	private var sendingProgressView: some View {
		VStack(spacing: 18) {
			Spacer()
			if let fraction = viewModel.transferProgressFraction {
				ProgressView(value: fraction)
					.tint(AirShipTheme.accentCyan)
					.padding(.horizontal, 40)
			} else {
				ProgressView()
					.tint(AirShipTheme.accentCyan)
			}
			Text(viewModel.transferStatusMessage)
				.font(.headline)
				.foregroundStyle(AirShipTheme.accentCyan)
			cancelTransferButton
			Spacer()
		}
	}

	private var cancelTransferButton: some View {
		Button {
			Task { await viewModel.cancelActiveTransfer() }
		} label: {
			Text(airshipLocalized: "Cancel")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.textSecondary)
				.padding(.horizontal, 24)
				.padding(.vertical, 10)
				.glassEffect(.regular.interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
	}

	private var completedTransferView: some View {
		VStack(spacing: 18) {
			Spacer()
			Image(systemName: "checkmark.circle.fill")
				.font(.system(size: 64))
				.foregroundStyle(Color.green)
			Text(airshipLocalized: "Package Sent!")
				.font(.title2.bold())
				.foregroundStyle(AirShipTheme.textPrimary)
			doneButton
			sendAgainButton
			Spacer()
		}
	}

	private var doneButton: some View {
		Button {
			viewModel.finishCompletedTransfer()
			dismiss()
		} label: {
			Text(airshipLocalized: "Done")
				.font(.headline)
				.foregroundStyle(AirShipTheme.primaryDarkBackground)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 14)
				.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.padding(.horizontal, 32)
	}

	private var sendAgainButton: some View {
		Button {
			viewModel.sendAgain()
		} label: {
			Text(airshipLocalized: "Send Again")
				.font(.headline)
				.foregroundStyle(AirShipTheme.accentCyan)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 14)
				.glassEffect(.regular.interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.padding(.horizontal, 32)
	}

	private var errorAlertBinding: Binding<Bool> {
		Binding(
			get: { viewModel.errorMessage != nil },
			set: { isPresented in
				if !isPresented {
					viewModel.dismissError()
				}
			}
		)
	}
}
