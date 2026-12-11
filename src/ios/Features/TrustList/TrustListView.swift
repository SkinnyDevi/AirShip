import SwiftUI

private enum TrustListRowMetrics {
	static let rowSpacing: CGFloat = 12
	static let avatarDiameter: CGFloat = 36
	static let trailingSpacing: CGFloat = 10
	static let pillIconSpacing: CGFloat = 4
	static let pillHorizontalPadding: CGFloat = 8
	static let compactPillHorizontalPadding: CGFloat = 7
	static let pillVerticalPadding: CGFloat = 4
	static let compactNearbyContainerWidthThreshold: CGFloat = 350
}

func shouldUseCompactNearbyBadge(
	containerWidth: CGFloat,
	isAccessibilitySize: Bool
) -> Bool {
	if isAccessibilitySize {
		return true
	}
	
	guard containerWidth > 0 else {
		return false
	}
	
	return containerWidth < TrustListRowMetrics.compactNearbyContainerWidthThreshold
}

public struct TrustListView: View {
	@ObservedObject public var viewModel: TrustListViewModel
	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
	@State private var peerListContainerWidth: CGFloat = 0
	private let onRequestSignIn: () -> Void

	public init(
		viewModel: TrustListViewModel,
		onRequestSignIn: @escaping () -> Void = {}
	) {
		self.viewModel = viewModel
		self.onRequestSignIn = onRequestSignIn
	}

	public var body: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()
			contentForAuthState
		}
		.task {
			await viewModel.startObservingAuthSession()
		}
		.task {
			await viewModel.startObservingDiscoveredPeers()
		}
		.task {
			await viewModel.startObservingOwnAccountDevices()
		}
		.onAppear {
			Task { await viewModel.loadPeers() }
		}
		.alert(
			viewModel.pendingConfirmation?.title ?? "",
			isPresented: confirmationAlertBinding,
			presenting: viewModel.pendingConfirmation
		) { action in
			confirmationAlertActions(for: action)
		} message: { action in
			Text(action.message)
		}
	}

	@ViewBuilder
	private var contentForAuthState: some View {
		Group {
			if viewModel.isAuthenticated {
				authenticatedTrustListContent
			} else {
				TrustListSignInGateView(onRequestSignIn: onRequestSignIn)
			}
		}
		.alert(AirShipLocalization.string("Trust List"), isPresented: errorAlertBinding) {
			Button(AirShipLocalization.string("OK"), role: .cancel) {
				viewModel.dismissError()
			}
		} message: {
			Text(viewModel.errorMessage ?? "")
		}
	}

	private var authenticatedTrustListContent: some View {
		VStack(spacing: 16) {
			SocialIdBannerView(
				socialId: viewModel.localUserNameId,
				isCopied: viewModel.didCopySocialId,
				onCopy: { viewModel.copySocialId() }
			)

			UserSearchManagerComponent

			TrustListFilterBarView(selectedFilter: $viewModel.selectedFilter)

			if viewModel.isAddDrawerExpanded {
				UserDrawer
			}

			PeerListSectionContainer

			Spacer()
		}
		.padding(.top)
	}

	private var UserSearchManagerComponent: some View {
		GlassEffectContainer(spacing: 10) {
			HStack {
				searchFieldPill
				addPeerButton
			}
		}
		.padding(.horizontal)
	}

	private var searchFieldPill: some View {
		HStack {
			Image(systemName: "magnifyingglass")
				.foregroundStyle(AirShipTheme.textSecondary)
			TextField(
				AirShipLocalization.string("Search by name, device, or ID"),
				text: $viewModel.searchQuery
			)
				.foregroundStyle(AirShipTheme.textPrimary)
		}
		.padding(10)
		.glassEffect(.regular, in: .capsule)
	}

	private var addPeerButton: some View {
		Button {
			withAnimation {
				viewModel.toggleAddDrawer()
			}
		} label: {
			Image(systemName: viewModel.isAddDrawerExpanded ? "xmark" : "plus")
				.font(.system(size: 18, weight: .bold))
				.foregroundStyle(AirShipTheme.onAccentForeground)
				.frame(width: 44, height: 44)
				.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .circle)
		}
		.buttonStyle(.plain)
	}

	private var UserDrawer: some View {
		VStack(spacing: 12) {
			TextField(
				AirShipLocalization.string("Remote USER_NAME_ID"),
				text: $viewModel.newUserIdInput
			)
				.textFieldStyle(.roundedBorder)

			TextField(
				AirShipLocalization.string("Display Alias (optional)"),
				text: $viewModel.newUserAliasInput
			)
				.textFieldStyle(.roundedBorder)

			Button {
				viewModel.requestAddUserConfirmation()
			} label: {
				Text(airshipLocalized: "Add User")
					.font(.headline)
					.foregroundStyle(AirShipTheme.onAccentForeground)
					.frame(maxWidth: .infinity)
					.padding(.vertical, 10)
					.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
			}
			.buttonStyle(.plain)
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
		.padding(.horizontal)
	}

	private var PeerListSectionContainer: some View {
		List(viewModel.filteredPeers, rowContent: PeerRow)
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.refreshable {
				await viewModel.refreshPeers()
			}
			.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
			.onGeometryChange(for: CGFloat.self) { proxy in
				proxy.size.width
			} action: { updatedWidth in
				peerListContainerWidth = updatedWidth
			}
			.padding(.horizontal)
	}

	private func PeerRow(_ peer: PeerBridgeModel) -> some View {
		HStack(spacing: TrustListRowMetrics.rowSpacing) {
			PeerEmojiAvatarView(
				emoji: peer.avatarEmoji,
				diameter: TrustListRowMetrics.avatarDiameter
			)
			peerIdentityLabels(for: peer)
			PeerActionButtons(peer)
		}
		.listRowBackground(Color.clear)
	}

	private func peerIdentityLabels(for peer: PeerBridgeModel) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(peer.displayAlias)
				.font(.headline)
				.foregroundStyle(AirShipTheme.textPrimary)
				.lineLimit(1)
				.truncationMode(.tail)
			Text(formattedPeerSubtitle(for: peer))
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
				.lineLimit(1)
				.truncationMode(.middle)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func PeerActionButtons(_ peer: PeerBridgeModel) -> some View {
		HStack(spacing: TrustListRowMetrics.trailingSpacing) {
			if viewModel.isNearbyPeer(peer) {
				nearbyBadgePill
			}
			heartTrustButton(for: peer)
		}
		.layoutPriority(1)
	}

	private var nearbyBadgePill: some View {
		let isCompact = shouldUseCompactNearbyBadge(
			containerWidth: peerListContainerWidth,
			isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
		)
		let horizontalPadding =
			isCompact
			? TrustListRowMetrics.compactPillHorizontalPadding
			: TrustListRowMetrics.pillHorizontalPadding

		return HStack(spacing: TrustListRowMetrics.pillIconSpacing) {
			Image(systemName: "wifi")
				.font(.caption2.weight(.semibold))
			if !isCompact {
				Text(airshipLocalized: "Nearby")
					.font(.caption2.weight(.semibold))
			}
		}
		.foregroundStyle(AirShipTheme.onAccentForeground)
		.padding(.horizontal, horizontalPadding)
		.padding(.vertical, TrustListRowMetrics.pillVerticalPadding)
		.background(AirShipTheme.accentCyan, in: Capsule())
		.fixedSize(horizontal: true, vertical: false)
		.accessibilityLabel(AirShipLocalization.string("Nearby"))
	}

	private func heartTrustButton(for peer: PeerBridgeModel) -> some View {
		Button {
			viewModel.requestToggleTrustConfirmation(for: peer)
		} label: {
			Image(systemName: peer.isTrusted ? "heart.fill" : "heart")
				.font(.system(size: 22))
				.foregroundStyle(
					peer.isTrusted ? AirShipTheme.accentHeart : AirShipTheme.textSecondary
				)
		}
		.buttonStyle(.plain)
	}

	private var confirmationAlertBinding: Binding<Bool> {
		Binding(
			get: { viewModel.pendingConfirmation != nil },
			set: { isPresented in
				if !isPresented {
					viewModel.cancelPendingConfirmation()
				}
			}
		)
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

	@ViewBuilder
	private func confirmationAlertActions(for action: TrustListConfirmationAction) -> some View {
		Button(action.confirmButtonTitle, role: action.isDestructive ? .destructive : nil) {
			Task { await viewModel.confirmAction(action) }
		}
		Button(AirShipLocalization.string("Cancel"), role: .cancel) {
			viewModel.cancelPendingConfirmation()
		}
	}
}
