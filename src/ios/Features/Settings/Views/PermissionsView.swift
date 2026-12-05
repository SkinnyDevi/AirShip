import SwiftUI

// -----------------------------------------------------------------------------
// 1. Status Color Helper
// -----------------------------------------------------------------------------

private func permissionBadgeColor(for status: AppPermissionStatus) -> Color {
	switch status {
	case .authorized:
		return .green
	case .notDetermined, .restricted:
		return .orange
	case .denied:
		return .red
	case .unavailable:
		return AirShipTheme.textSecondary
	}
}

private func permissionActionTitle(for action: AppPermissionAction) -> String {
	switch action {
	case .requestAccess:
		return "Allow"
	case .openSystemSettings:
		return "Settings"
	case .openDetailView, .none:
		return ""
	}
}

// -----------------------------------------------------------------------------
// 2. Permissions Sub-Screen
// -----------------------------------------------------------------------------

public struct PermissionsView: View {
	@ObservedObject public var viewModel: PermissionsViewModel
	@ObservedObject public var localNetworkViewModel: LocalNetworkDiscoveryViewModel

	public init(
		viewModel: PermissionsViewModel,
		localNetworkViewModel: LocalNetworkDiscoveryViewModel
	) {
		self.viewModel = viewModel
		self.localNetworkViewModel = localNetworkViewModel
	}

	public var body: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()
			permissionsScrollContent
		}
		.navigationTitle("Permissions")
		#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
		#endif
		.task {
			await viewModel.refreshPermissions()
		}
		.onAppear {
			Task { await viewModel.refreshPermissions() }
		}
	}

	private var permissionsScrollContent: some View {
		ScrollView {
			VStack(spacing: 14) {
				feedbackBannerIfPresent
				ForEach(viewModel.permissionItems, content: permissionRow)
			}
			.padding()
		}
	}

	@ViewBuilder
	private var feedbackBannerIfPresent: some View {
		if let errorMessage = viewModel.errorMessage {
			feedbackCard(message: errorMessage, color: .red)
		} else if let statusMessage = viewModel.statusBannerMessage {
			feedbackCard(message: statusMessage, color: AirShipTheme.accentCyan)
		}
	}

	private func feedbackCard(message: String, color: Color) -> some View {
		HStack {
			Text(message)
				.font(.caption)
				.foregroundStyle(color)
			Spacer()
			Button("Dismiss") {
				viewModel.dismissFeedback()
			}
			.font(.caption.weight(.semibold))
			.foregroundStyle(AirShipTheme.textSecondary)
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	@ViewBuilder
	private func permissionRow(_ item: AppPermissionItem) -> some View {
		if item.kind.opensDedicatedDetailView {
			NavigationLink {
				LocalNetworkDiscoveryView(viewModel: localNetworkViewModel)
			} label: {
				permissionRowCard(for: item)
			}
			.buttonStyle(.plain)
		} else {
			permissionRowCard(for: item)
		}
	}

	private func permissionRowCard(for item: AppPermissionItem) -> some View {
		HStack(spacing: 14) {
			permissionLeadingIcon(item.kind)
			permissionLabelStack(item)
			Spacer(minLength: 8)
			permissionTrailingAccessory(item)
		}
		.padding()
		.glassEffect(.regular.interactive(), in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private func permissionLeadingIcon(_ kind: AppPermissionKind) -> some View {
		Image(systemName: kind.systemIconName)
			.font(.system(size: 20, weight: .semibold))
			.foregroundStyle(AirShipTheme.accentCyan)
			.frame(width: 28)
	}

	private func permissionLabelStack(_ item: AppPermissionItem) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 8) {
				Text(item.kind.title)
					.font(.headline)
					.foregroundStyle(AirShipTheme.textPrimary)
				statusBadge(item.status)
			}
			Text(item.detailSummary)
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
				.multilineTextAlignment(.leading)
		}
	}

	private func statusBadge(_ status: AppPermissionStatus) -> some View {
		Text(status.displayLabel)
			.font(.caption2.weight(.semibold))
			.foregroundStyle(permissionBadgeColor(for: status))
			.padding(.horizontal, 8)
			.padding(.vertical, 3)
			.background(permissionBadgeColor(for: status).opacity(0.16), in: Capsule())
	}

	@ViewBuilder
	private func permissionTrailingAccessory(_ item: AppPermissionItem) -> some View {
		switch item.primaryAction {
		case .openDetailView:
			Image(systemName: "chevron.right")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.textSecondary)
		case .requestAccess, .openSystemSettings:
			actionButton(for: item)
		case .none:
			EmptyView()
		}
	}

	private func actionButton(for item: AppPermissionItem) -> some View {
		Button(permissionActionTitle(for: item.primaryAction)) {
			Task { await viewModel.handlePrimaryAction(for: item) }
		}
		.font(.caption.weight(.semibold))
		.foregroundStyle(AirShipTheme.primaryDarkBackground)
		.padding(.horizontal, 12)
		.padding(.vertical, 7)
		.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		.buttonStyle(.plain)
	}
}
