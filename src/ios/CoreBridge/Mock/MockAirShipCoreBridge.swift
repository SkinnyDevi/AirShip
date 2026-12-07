import Combine
import Foundation

public final class MockCoreBridge: AirShipCoreBridgeProtocol, @unchecked Sendable {
	private let lock = NSLock()
	private var peers: [PeerBridgeModel]
	private var localUserNameId: String
	private var localDisplayAlias: String
	private var localFingerprint: String
	private var networkInterfaceState: NetworkInterfaceState = .active
	private var peerContinuations: [UUID: AsyncStream<[PeerBridgeModel]>.Continuation] = [:]
	private var statusContinuations: [UUID: AsyncStream<NetworkInterfaceState>.Continuation] = [:]
	private var incomingContinuations: [UUID: AsyncStream<IncomingPackageEvent>.Continuation] = [:]
	private var configuredSendError: Error?
	private var configuredSendDelay: Duration?
	private var configuredDownloadError: Error?
	private var configuredDownloadResultsByItemId: [String: DownloadedItemResult] = [:]
	private var rejectedPackageReasons: [String: String] = [:]
	private var finishedPackageIds: [String] = []
	private var didCancelOutgoingTransfer = false
	private var refreshDiscoveryCallCount = 0
	private var configuredRefreshError: Error?
	private var restartInterfaceCallCount = 0
	private var configuredRestartError: Error?
	private var revokeCloudTrustCallCount = 0

	public init(
		localUserNameId: String = "USER_SWIFT_DEVICE",
		localDisplayAlias: String = "Swift Mock Device",
		localFingerprint: String = "abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890",
		initialPeers: [PeerBridgeModel] = []
	) {
		self.localUserNameId = localUserNameId
		self.localDisplayAlias = localDisplayAlias
		self.localFingerprint = localFingerprint
		self.peers = initialPeers
	}

	public func getLocalUserNameId() -> String {
		lock.withLock { localUserNameId }
	}

	public func getLocalDisplayAlias() -> String {
		lock.withLock { localDisplayAlias }
	}

	public func getLocalFingerprint() -> String {
		lock.withLock { localFingerprint }
	}

	public func getNetworkStatusDescription() -> String {
		lock.withLock { networkInterfaceState.statusDescription }
	}

	public func updateLocalAlias(_ updatedAlias: String) async throws {
		let trimmed = updatedAlias.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		lock.withLock {
			localDisplayAlias = trimmed
		}
	}

	public func resetLocalIdentity() async throws {
		lock.withLock {
			localFingerprint = String(repeating: "c", count: 64)
			localUserNameId = "USER_RESET"
		}
	}

	public func startBroadcasting() async throws {}

	public func stopBroadcasting() async throws {}

	public func restartNetworkInterface() async throws {
		let pendingError = lock.withLock { configuredRestartError }
		if let pendingError {
			throw pendingError
		}
		lock.withLock {
			restartInterfaceCallCount += 1
			networkInterfaceState = .active
		}
		broadcastNetworkStatusSnapshot()
	}

	public func refreshDiscovery() async throws {
		let pendingError = lock.withLock { configuredRefreshError }
		if let pendingError {
			throw pendingError
		}

		lock.withLock { refreshDiscoveryCallCount += 1 }
	}

	public func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState> {
		let subscriptionId = UUID()
		let currentStatus = lock.withLock { networkInterfaceState }
		return AsyncStream { continuation in
			self.registerStatusContinuation(id: subscriptionId, continuation: continuation)
			continuation.yield(currentStatus)
			continuation.onTermination = { [weak self] _ in
				self?.removeStatusContinuation(id: subscriptionId)
			}
		}
	}

	public func listPeers() async throws -> [PeerBridgeModel] {
		lock.withLock { peers }
	}

	public func observeDiscoveredPeers() -> AsyncStream<[PeerBridgeModel]> {
		let subscriptionId = UUID()
		let currentPeers = lock.withLock { peers }
		return AsyncStream { continuation in
			self.registerPeerContinuation(id: subscriptionId, continuation: continuation)
			continuation.yield(currentPeers)
			continuation.onTermination = { [weak self] _ in
				self?.removePeerContinuation(id: subscriptionId)
			}
		}
	}

	public func setPeerTrust(peerIdentifier: String, isTrusted: Bool) async throws {
		try lock.withLock {
			guard let matchingIndex = peers.firstIndex(where: { $0.id == peerIdentifier }) else {
				throw CoreBridgeError.peerNotFound(peerIdentifier)
			}

			let existing = peers[matchingIndex]
			peers[matchingIndex] = PeerBridgeModel(
				id: existing.id,
				displayAlias: existing.displayAlias,
				fingerprintHex: existing.fingerprintHex,
				isTrusted: isTrusted
			)
		}
		broadcastPeerSnapshot()
	}

	public func revokeCloudTrustSession() async throws {
		lock.withLock {
			revokeCloudTrustCallCount += 1
			peers = peers.map { peer in
				PeerBridgeModel(
					id: peer.id,
					displayAlias: peer.displayAlias,
					fingerprintHex: peer.fingerprintHex,
					isTrusted: false
				)
			}
		}

		broadcastPeerSnapshot()
	}

	public func addPeer(identifier: String, alias: String, fingerprintHex: String, isTrusted: Bool)
		async throws
	{
		lock.withLock {
			peers.append(
				PeerBridgeModel(
					id: identifier,
					displayAlias: alias,
					fingerprintHex: fingerprintHex,
					isTrusted: isTrusted
				))
		}
		broadcastPeerSnapshot()
	}

	public func removePeer(identifier: String) async throws -> Bool {
		let removed = lock.withLock {
			let initialCount = peers.count
			peers.removeAll { $0.id == identifier }
			return peers.count < initialCount
		}
		broadcastPeerSnapshot()
		return removed
	}

	public func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		let sendDelay = lock.withLock { configuredSendDelay }
		if let sendDelay {
			try? await Task.sleep(for: sendDelay)
		}
		let pendingError = lock.withLock { configuredSendError }
		if let pendingError {
			throw pendingError
		}
		let peerExists = lock.withLock { peers.contains(where: { $0.id == peerIdentifier }) }
		guard peerExists else {
			throw CoreBridgeError.peerNotFound(peerIdentifier)
		}
		let totalBytes = items.reduce(Int64(0)) { $0 + $1.byteSize }
		onProgress(TransferProgressUpdate(phase: .connecting))
		onProgress(
			TransferProgressUpdate(
				phase: .transferring(completedBytes: totalBytes, totalBytes: totalBytes)))
		onProgress(TransferProgressUpdate(phase: .completed))
	}

	public func cancelOutgoingTransfer() async {
		lock.withLock {
			didCancelOutgoingTransfer = true
		}
	}

	public func observeIncomingPackageEvents() -> AsyncStream<IncomingPackageEvent> {
		let subscriptionId = UUID()
		return AsyncStream { continuation in
			self.registerIncomingContinuation(id: subscriptionId, continuation: continuation)
			continuation.onTermination = { [weak self] _ in
				self?.removeIncomingContinuation(id: subscriptionId)
			}
		}
	}

	public func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		let pendingError = lock.withLock { configuredDownloadError }
		if let pendingError {
			throw pendingError
		}

		onProgress(TransferProgressUpdate(phase: .transferring(completedBytes: 1, totalBytes: 1)))
		onProgress(TransferProgressUpdate(phase: .completed))
		return lock.withLock {
			itemIds.map { itemId in
				configuredDownloadResultsByItemId[itemId]
					?? DownloadedItemResult(itemId: itemId, savedFileURL: nil, textContent: nil)
			}
		}
	}

	public func finishIncomingPackage(packageId: String) async {
		lock.withLock {
			finishedPackageIds.append(packageId)
		}
	}

	public func rejectIncomingPackage(packageId: String, reason: String) async {
		lock.withLock {
			rejectedPackageReasons[packageId] = reason
		}
	}

	/// Test helper hooks for stubbing behavior in ViewModel unit tests.
	/// - `error`: Optional error to throw when `sendPackage` is called. If nil, no error is thrown.
	public func setSimulatedSendError(_ error: Error?) {
		lock.withLock { configuredSendError = error }
	}

	public func setSimulatedSendDelay(_ delay: Duration?) {
		lock.withLock { configuredSendDelay = delay }
	}

	public func setSimulatedRefreshError(_ error: Error?) {
		lock.withLock { configuredRefreshError = error }
	}

	public func recordedRefreshDiscoveryCallCount() -> Int {
		lock.withLock { refreshDiscoveryCallCount }
	}

	public func setSimulatedRestartError(_ error: Error?) {
		lock.withLock { configuredRestartError = error }
	}

	public func recordedRestartInterfaceCallCount() -> Int {
		lock.withLock { restartInterfaceCallCount }
	}

	public func emitNetworkStatus(_ state: NetworkInterfaceState) {
		lock.withLock { networkInterfaceState = state }
		broadcastNetworkStatusSnapshot()
	}

	public func setSimulatedDownloadError(_ error: Error?) {
		lock.withLock { configuredDownloadError = error }
	}

	public func setSimulatedDownloadResult(_ result: DownloadedItemResult) {
		lock.withLock { configuredDownloadResultsByItemId[result.itemId] = result }
	}

	public func emitIncomingOffer(_ offer: IncomingPackageOffer) {
		broadcastIncomingEvent(.offerReceived(offer))
	}

	public func emitIncomingPackageCancellation(packageId: String, senderAlias: String = "") {
		broadcastIncomingEvent(.cancelledBySender(packageId: packageId, senderAlias: senderAlias))
	}

	private func broadcastIncomingEvent(_ event: IncomingPackageEvent) {
		let continuations = lock.withLock { Array(incomingContinuations.values) }
		for continuation in continuations {
			continuation.yield(event)
		}
	}

	public func emitPeerSnapshot(_ updatedPeers: [PeerBridgeModel]) {
		lock.withLock { peers = updatedPeers }
		broadcastPeerSnapshot()
	}

	public func recordedRejectionReason(for packageId: String) -> String? {
		lock.withLock { rejectedPackageReasons[packageId] }
	}

	public func recordedFinishedPackageIds() -> [String] {
		lock.withLock { finishedPackageIds }
	}

	public func wasOutgoingTransferCancelled() -> Bool {
		lock.withLock { didCancelOutgoingTransfer }
	}

	public func recordedRevokeCloudTrustCallCount() -> Int {
		lock.withLock { revokeCloudTrustCallCount }
	}

	private func registerPeerContinuation(
		id: UUID,
		continuation: AsyncStream<[PeerBridgeModel]>.Continuation
	) {
		lock.withLock { peerContinuations[id] = continuation }
	}

	private func removePeerContinuation(id: UUID) {
		_ = lock.withLock { peerContinuations.removeValue(forKey: id) }
	}

	private func registerIncomingContinuation(
		id: UUID,
		continuation: AsyncStream<IncomingPackageEvent>.Continuation
	) {
		lock.withLock { incomingContinuations[id] = continuation }
	}

	private func removeIncomingContinuation(id: UUID) {
		_ = lock.withLock { incomingContinuations.removeValue(forKey: id) }
	}

	private func registerStatusContinuation(
		id: UUID,
		continuation: AsyncStream<NetworkInterfaceState>.Continuation
	) {
		lock.withLock { statusContinuations[id] = continuation }
	}

	private func removeStatusContinuation(id: UUID) {
		_ = lock.withLock { statusContinuations.removeValue(forKey: id) }
	}

	private func broadcastNetworkStatusSnapshot() {
		let (currentStatus, continuations) = lock.withLock {
			(networkInterfaceState, Array(statusContinuations.values))
		}
		for continuation in continuations {
			continuation.yield(currentStatus)
		}
	}

	private func broadcastPeerSnapshot() {
		let (snapshot, continuations) = lock.withLock {
			(peers, Array(peerContinuations.values))
		}
		for continuation in continuations {
			continuation.yield(snapshot)
		}
	}
}
