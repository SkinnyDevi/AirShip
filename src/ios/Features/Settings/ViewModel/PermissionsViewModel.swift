import AirShipDomain
import Combine
import Foundation

private func permissionDetailSummary(
	for kind: AppPermissionKind,
	status: AppPermissionStatus,
	downloadDestinationPath: String,
	latestNetworkState: NetworkInterfaceState?
) -> String {
	switch kind {
	case .camera:
		return AirShipLocalization.string(
			"Capture photos directly into outgoing packages (\(status.displayLabel))."
		)
	case .files:
		return AirShipLocalization.string("Saved downloads path: \(downloadDestinationPath)")
	case .bluetooth:
		return AirShipLocalization.string(
			"Assists nearby peer discovery diagnostics (\(status.displayLabel))."
		)
	case .localNetworkDiscovery:
		return latestNetworkState?.statusDescription
			?? AirShipLocalization.string(
				"Bonjour & peer-to-peer local socket (\(status.displayLabel))."
			)
	case .language:
		return AirShipLocalization.string("Choose AirShip's language in iOS Settings.")
	}
}

@MainActor
public final class PermissionsViewModel: ObservableObject {
	@Published public private(set) var permissionItems: [AppPermissionItem] = []
	@Published public private(set) var isRefreshing: Bool = false
	@Published public private(set) var statusBannerMessage: String?
	@Published public private(set) var errorMessage: String?

	public let downloadDestinationPath: String
	private let downloadsDirectoryURL: URL

	private let inspector: any PermissionStatusInspecting
	private let settingsOpener: any SystemSettingsOpening
	private var latestLocalNetworkState: NetworkInterfaceState?

	public init(
		inspector: any PermissionStatusInspecting,
		settingsOpener: any SystemSettingsOpening,
		downloadDestinationPath: String = "Files / AirShip / Received",
		downloadsDirectoryURL: URL = defaultReceivedDownloadsDirectoryURL()
	) {
		self.inspector = inspector
		self.settingsOpener = settingsOpener
		self.downloadDestinationPath = downloadDestinationPath
		self.downloadsDirectoryURL = downloadsDirectoryURL
	}

	public func refreshPermissions() async {
		isRefreshing = true
		defer { isRefreshing = false }

		var refreshedItems: [AppPermissionItem] = []
		for kind in AppPermissionKind.allCases {
			let item = await buildPermissionItem(for: kind)
			refreshedItems.append(item)
		}
		permissionItems = refreshedItems
	}

	public func handlePrimaryAction(for item: AppPermissionItem) async {
		switch item.primaryAction {
		case .requestAccess:
			await requestPermissionAccess(for: item.kind)
		case .openSystemSettings:
			openSystemSettings()
		case .openFilesFolder:
			openFilesFolder()
		case .openDetailView, .none:
			return
		}
	}

	public func updateLocalNetworkState(_ state: NetworkInterfaceState) {
		latestLocalNetworkState = state
		let mappedStatus = mapLocalNetworkStateToPermissionStatus(state)
		replacePermissionItem(
			kind: .localNetworkDiscovery,
			status: mappedStatus,
			detailSummary: state.statusDescription
		)
	}

	public func dismissFeedback() {
		statusBannerMessage = nil
		errorMessage = nil
	}

	private func buildPermissionItem(for kind: AppPermissionKind) async -> AppPermissionItem {
		let inspectedStatus = await inspector.currentStatus(for: kind)
		let resolvedStatus = resolvedStatusForKind(kind, inspectedStatus: inspectedStatus)
		let summary = permissionDetailSummary(
			for: kind,
			status: resolvedStatus,
			downloadDestinationPath: downloadDestinationPath,
			latestNetworkState: latestLocalNetworkState
		)
		return AppPermissionItem(kind: kind, status: resolvedStatus, detailSummary: summary)
	}

	private func resolvedStatusForKind(
		_ kind: AppPermissionKind,
		inspectedStatus: AppPermissionStatus
	) -> AppPermissionStatus {
		if kind == .localNetworkDiscovery, let latestLocalNetworkState {
			return mapLocalNetworkStateToPermissionStatus(latestLocalNetworkState)
		}
		return inspectedStatus
	}

	private func requestPermissionAccess(for kind: AppPermissionKind) async {
		let updatedStatus = await inspector.requestAccess(for: kind)
		let updatedSummary = permissionDetailSummary(
			for: kind,
			status: updatedStatus,
			downloadDestinationPath: downloadDestinationPath,
			latestNetworkState: latestLocalNetworkState
		)
		replacePermissionItem(kind: kind, status: updatedStatus, detailSummary: updatedSummary)
		errorMessage = nil
		statusBannerMessage = feedbackMessage(for: kind, updatedStatus: updatedStatus)
	}

	private func feedbackMessage(
		for kind: AppPermissionKind,
		updatedStatus: AppPermissionStatus
	) -> String {
		if updatedStatus == .denied {
			return AirShipLocalization.string(
				"\(kind.title) access is denied. Open iOS Settings to enable it."
			)
		}

		return AirShipLocalization.string("\(kind.title) permission: \(updatedStatus.displayLabel).")
	}

	private func openSystemSettings() {
		let didOpen = settingsOpener.openApplicationSettings()
		if didOpen {
			errorMessage = nil
		} else {
			errorMessage = AirShipLocalization.string("Unable to open system Settings.")
		}
	}

	private func openFilesFolder() {
		let didOpen = settingsOpener.openFilesFolder(at: downloadsDirectoryURL)
		if didOpen {
			errorMessage = nil
		} else {
			errorMessage = AirShipLocalization.string("Unable to open the Files app.")
		}
	}

	private func replacePermissionItem(
		kind: AppPermissionKind,
		status: AppPermissionStatus,
		detailSummary: String
	) {
		guard let itemIndex = permissionItems.firstIndex(where: { $0.kind == kind }) else {
			return
		}
		permissionItems[itemIndex] = permissionItems[itemIndex].updating(
			status: status,
			detailSummary: detailSummary
		)
	}
}
