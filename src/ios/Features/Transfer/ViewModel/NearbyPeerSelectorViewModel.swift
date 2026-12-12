import AirShipDomain
import Combine
import Foundation

public enum PeerSelectionDisplayMode: Equatable, Sendable {
	case radar
	case list
}

private func makeOutgoingTransferItem(from stagedItem: StagedItem) -> OutgoingTransferItem {
	let payloadSource: OutgoingPayloadSource
	switch stagedItem.content {
	case .fileReference(let fileURL):
		payloadSource = .fileURL(fileURL)
	case .textPayload(let textContent):
		payloadSource = .textContent(textContent)
	case .metadataOnly:
		payloadSource = .textContent("")
	}

	return OutgoingTransferItem(
		id: stagedItem.id,
		name: stagedItem.name,
		byteSize: stagedItem.byteSize,
		mimeType: stagedItem.mimeType,
		isTextSnippet: stagedItem.sourceKind == .textSnippet,
		payloadSource: payloadSource
	)
}

private func describeTransferPhase(_ phase: TransferProgressPhase) -> (String, Double?) {
	switch phase {
	case .connecting:
		return (AirShipLocalization.string("Connecting to recipient..."), nil)
	case .awaitingApproval:
		return (AirShipLocalization.string("Waiting for recipient to accept..."), nil)
	case .transferring(let completedBytes, let totalBytes):
		guard totalBytes > 0 else {
			return (AirShipLocalization.string("Sending package..."), nil)
		}
		let fraction = min(max(Double(completedBytes) / Double(totalBytes), 0.0), 1.0)
		let percent = Int((fraction * 100.0).rounded())
		return (AirShipLocalization.string("Sending \(percent)%..."), fraction)
	case .completed:
		return (AirShipLocalization.string("Package Sent!"), 1.0)
	case .failed(let reason):
		return (reason, nil)
	}
}

@MainActor
public final class NearbyPeerSelectorViewModel: ObservableObject {
	@Published public private(set) var nearbyPeers: [PeerBridgeModel] = []
	@Published public private(set) var isDiscoveringPeers = false
	@Published public private(set) var displayMode: PeerSelectionDisplayMode = .radar
	@Published public private(set) var selectedRecipientPeerId: String?
	@Published public private(set) var transferState: PeerTransferState = .ready
	@Published public private(set) var transferStatusMessage: String = "Sending package..."
	@Published public private(set) var transferProgressFraction: Double?
	@Published public private(set) var errorMessage: String?

	public let stagedItems: [StagedItem]

	private let peerDirectoryPort: any PeerDirectoryPort
	private let packageSenderPort: any PackageSenderPort
	private let networkTransportPort: any NetworkTransportPort
	private let ownDeviceProvider: (any OwnAccountDeviceProviding)?
	private let onTransferCompleted: @MainActor () -> Void
	private var ownDeviceIds: Set<String>
	private var isCancellingTransfer = false

	public var totalStagedByteSize: Int64 {
		stagedItems.reduce(0) { accumulated, nextItem in
			accumulated + nextItem.byteSize
		}
	}

	public init(
		peerDirectoryPort: any PeerDirectoryPort,
		packageSenderPort: any PackageSenderPort,
		networkTransportPort: any NetworkTransportPort,
		stagedItems: [StagedItem],
		ownDeviceProvider: (any OwnAccountDeviceProviding)? = nil,
		onTransferCompleted: @escaping @MainActor () -> Void = {}
	) {
		self.peerDirectoryPort = peerDirectoryPort
		self.packageSenderPort = packageSenderPort
		self.networkTransportPort = networkTransportPort
		self.stagedItems = stagedItems
		self.ownDeviceProvider = ownDeviceProvider
		self.ownDeviceIds = ownDeviceProvider?.currentOwnDeviceIds() ?? []
		self.onTransferCompleted = onTransferCompleted
	}

	public func loadNearbyPeers() async {
		isDiscoveringPeers = true
		defer { isDiscoveringPeers = false }

		do {
			let discovered = try await peerDirectoryPort.listDiscoveredPeers()
			nearbyPeers = annotatingOwnAccountDevices(discovered, ownDeviceIds: ownDeviceIds)
		} catch {
			reportError(error)
		}
	}

	public func startObservingNearbyPeers() async {
		async let peersLoop: Void = observeDiscoveredPeerStream()
		async let ownIdsLoop: Void = observeOwnDeviceIdsStream()
		_ = await (peersLoop, ownIdsLoop)
	}

	private func observeDiscoveredPeerStream() async {
		for await discoveredPeers in peerDirectoryPort.peersStream {
			nearbyPeers = annotatingOwnAccountDevices(discoveredPeers, ownDeviceIds: ownDeviceIds)
		}
	}

	private func observeOwnDeviceIdsStream() async {
		guard let ownDeviceProvider else { return }
		for await updatedOwnIds in ownDeviceProvider.observeOwnDeviceIds() {
			ownDeviceIds = updatedOwnIds
			nearbyPeers = annotatingOwnAccountDevices(nearbyPeers, ownDeviceIds: updatedOwnIds)
		}
	}

	public func refreshNearbyPeers() async {
		guard !isDiscoveringPeers else { return }
		isDiscoveringPeers = true
		errorMessage = nil
		defer { isDiscoveringPeers = false }

		do {
			try await networkTransportPort.refreshDiscovery()
			let discovered = try await peerDirectoryPort.listDiscoveredPeers()
			nearbyPeers = annotatingOwnAccountDevices(discovered, ownDeviceIds: ownDeviceIds)
		} catch {
			reportError(error)
		}
	}

	public func showPeerList() {
		displayMode = .list
	}

	public func showPeerRadar() {
		displayMode = .radar
	}

	public func dispatchPackage(to peerId: String) async {
		guard !stagedItems.isEmpty else { return }
		isCancellingTransfer = false
		selectedRecipientPeerId = peerId
		transferState = .sending
		transferProgressFraction = nil
		transferStatusMessage = AirShipLocalization.string("Connecting to recipient...")

		let outgoingItems = stagedItems.map(makeOutgoingTransferItem)
		do {
			try await packageSenderPort.sendPackage(to: peerId, items: outgoingItems) { [weak self] update in
				Task { @MainActor [weak self] in
					self?.applyProgressUpdate(update)
				}
			}
			transferProgressFraction = 1.0
			transferState = .completed
		} catch let bridgeError as CoreBridgeError where bridgeError == .transferCancelled {
			resetCancelledTransferState()
		} catch {
			if isCancellingTransfer {
				resetCancelledTransferState()
				return
			}
			let message = resolvedErrorMessage(error)
			transferProgressFraction = nil
			transferState = .failed(message)
			errorMessage = message
		}
	}

	public func cancelActiveTransfer() async {
		isCancellingTransfer = true
		await packageSenderPort.cancelOutgoingTransfer()
	}

	public func finishCompletedTransfer() {
		onTransferCompleted()
	}

	public func sendAgain() {
		isCancellingTransfer = false
		selectedRecipientPeerId = nil
		transferProgressFraction = nil
		transferStatusMessage = AirShipLocalization.string("Sending package...")
		errorMessage = nil
		displayMode = .radar
		transferState = .ready
	}

	public func dismissError() {
		errorMessage = nil
	}

	private func resetCancelledTransferState() {
		isCancellingTransfer = false
		selectedRecipientPeerId = nil
		transferProgressFraction = nil
		transferState = .ready
		errorMessage = nil
	}

	private func applyProgressUpdate(_ update: TransferProgressUpdate) {
		let (message, fraction) = describeTransferPhase(update.phase)
		transferStatusMessage = message
		transferProgressFraction = fraction
	}

	private func reportError(_ error: Error) {
		errorMessage = resolvedErrorMessage(error)
	}

	private func resolvedErrorMessage(_ error: Error) -> String {
		if let localizedError = error as? LocalizedError,
			let description = localizedError.errorDescription
		{
			return description
		}
		return error.localizedDescription
	}
}
