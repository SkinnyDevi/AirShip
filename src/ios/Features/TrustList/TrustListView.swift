import SwiftUI

public struct TrustListView: View {
	@ObservedObject public var viewModel: TrustListViewModel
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
		if viewModel.isAuthenticated {
			authenticatedTrustListContent
		} else {
			TrustListSignInGateView(onRequestSignIn: onRequestSignIn)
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
			TextField("Search by name, device, or ID", text: $viewModel.searchQuery)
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
			TextField("Remote USER_NAME_ID", text: $viewModel.newUserIdInput)
				.textFieldStyle(.roundedBorder)

			TextField("Display Alias (optional)", text: $viewModel.newUserAliasInput)
				.textFieldStyle(.roundedBorder)

			Button {
				viewModel.requestAddUserConfirmation()
			} label: {
				Text("Add User")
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
			.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
			.padding(.horizontal)
	}

	private func PeerRow(_ peer: PeerBridgeModel) -> some View {
		HStack(spacing: 14) {
			PeerEmojiAvatarView(emoji: peer.avatarEmoji, diameter: 36)

			VStack(alignment: .leading, spacing: 2) {
				Text(peer.displayAlias)
					.font(.headline)
					.foregroundStyle(AirShipTheme.textPrimary)
				Text(formattedPeerSubtitle(for: peer))
					.font(.caption)
					.foregroundStyle(AirShipTheme.textSecondary)
			}

			Spacer()
			PeerActionButtons(peer)
		}
		.listRowBackground(Color.clear)
	}

	@ViewBuilder
	private func PeerActionButtons(_ peer: PeerBridgeModel) -> some View {
		Button {
			viewModel.requestToggleTrustConfirmation(for: peer)
		} label: {
			Image(systemName: peer.isTrusted ? "heart.fill" : "heart")
				.font(.system(size: 22))
				.foregroundStyle(peer.isTrusted ? AirShipTheme.accentHeart : AirShipTheme.textSecondary)
		}
		.buttonStyle(.plain)

		Button {
			viewModel.requestRemovePeerConfirmation(for: peer)
		} label: {
			Image(systemName: "trash")
				.font(.system(size: 18))
				.foregroundStyle(Color.red.opacity(0.8))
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

	@ViewBuilder
	private func confirmationAlertActions(for action: TrustListConfirmationAction) -> some View {
		Button(action.confirmButtonTitle, role: action.isDestructive ? .destructive : nil) {
			Task { await viewModel.confirmAction(action) }
		}
		Button("Cancel", role: .cancel) {
			viewModel.cancelPendingConfirmation()
		}
	}
}
