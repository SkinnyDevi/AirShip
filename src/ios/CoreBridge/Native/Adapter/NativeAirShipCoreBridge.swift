import AirShipCoreBridge
import AirShipDomain
import Foundation

public final class NativeAirShipCoreBridge: AirShipCoreBridgeProtocol, @unchecked Sendable {
	private let coordinator: NativeCoreBridgeCoordinator
	private let cachedIdentityLock = NSLock()
	private let statusBox: NativeSynchronizedNetworkStateBox
	private var cachedIdentity: LocalDeviceIdentity

	public init(
		identityStore: any DeviceIdentityStoring = UserDefaultsIdentityStore(),
		advertiser: any PeerAdvertiserProtocol = BonjourPeerAdvertiser(),
		browser: any PeerBrowserProtocol = BonjourPeerBrowser(),
		transferClient: any PackageTransferSending = PackageTransferClient(),
		backgroundAssertion: any BackgroundTaskAsserting = BackgroundTransferAssertion(),
		pathMonitor: any NetworkPathMonitoring = LiveNetworkPathMonitor(),
		recoveryDelayScheduler: any RecoveryDelayScheduling = LiveRecoveryDelayScheduler(),
		recoveryPolicy: NetworkRecoveryPolicy = .standard,
		downloadsDirectoryURL: URL = defaultReceivedDownloadsDirectoryURL()
	) {
		let initialIdentity = identityStore.loadOrCreateIdentity()
		let sharedStatusBox = NativeSynchronizedNetworkStateBox(initialValue: .starting)
		let worker = NetworkInterfaceRecoveryWorker(
			policy: recoveryPolicy,
			pathMonitor: pathMonitor,
			delayScheduler: recoveryDelayScheduler
		)
		self.cachedIdentity = initialIdentity
		self.statusBox = sharedStatusBox
		self.coordinator = NativeCoreBridgeCoordinator(
			identityStore: identityStore,
			advertiser: advertiser,
			browser: browser,
			transferClient: transferClient,
			backgroundAssertion: backgroundAssertion,
			recoveryWorker: worker,
			statusBox: sharedStatusBox,
			downloadsDirectoryURL: downloadsDirectoryURL
		)
	}

	public func getLocalUserNameId() -> String {
		cachedIdentityLock.withLock { cachedIdentity.userNameId }
	}

	public func getLocalDisplayAlias() -> String {
		cachedIdentityLock.withLock { cachedIdentity.displayAlias }
	}

	public func getLocalAvatarEmoji() -> String {
		cachedIdentityLock.withLock { cachedIdentity.avatarEmoji }
	}

	public func getLocalDeviceName() -> String {
		cachedIdentityLock.withLock { cachedIdentity.deviceName }
	}

	public func getLocalFingerprint() -> String {
		cachedIdentityLock.withLock { cachedIdentity.fingerprintHex }
	}

	public func getLocalPublicKeyBase64() -> String {
		cachedIdentityLock.withLock { cachedIdentity.publicKeyBytes.base64EncodedString() }
	}

	public func getNetworkStatusDescription() -> String {
		statusBox.currentState().statusDescription
	}

	public func updateLocalAlias(_ updatedAlias: String) async throws {
		try await coordinator.updateAlias(updatedAlias)
		let refreshed = await coordinator.currentIdentity()
		cachedIdentityLock.withLock { cachedIdentity = refreshed }
	}

	public func updateLocalAvatarEmoji(_ updatedEmoji: String) async throws {
		try await coordinator.updateAvatarEmoji(updatedEmoji)
		let refreshed = await coordinator.currentIdentity()
		cachedIdentityLock.withLock { cachedIdentity = refreshed }
	}

	public func updateLocalDeviceName(_ updatedDeviceName: String) async throws {}

	public func resetLocalIdentity() async throws {
		try await coordinator.resetIdentity()
		let refreshed = await coordinator.currentIdentity()
		cachedIdentityLock.withLock { cachedIdentity = refreshed }
	}

	public func startBroadcasting() async throws {
		try await coordinator.startServices()
	}

	public func stopBroadcasting() async throws {
		await coordinator.stopServices()
	}

	public func restartNetworkInterface() async throws {
		try await coordinator.restartNetworkInterface()
	}

	public func refreshDiscovery() async throws {
		try await coordinator.refreshDiscovery()
	}

	public func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState> {
		let subscriptionId = UUID()
		return AsyncStream { continuation in
			Task {
				await coordinator.registerStatusObserver(id: subscriptionId, continuation: continuation)
			}
			continuation.onTermination = { [weak self] _ in
				guard let self else { return }
				Task { await self.coordinator.removeStatusObserver(id: subscriptionId) }
			}
		}
	}

	public func listPeers() async throws -> [PeerBridgeModel] {
		return await coordinator.currentPeerSnapshot()
	}

	public func listDiscoveredPeers() async throws -> [PeerBridgeModel] {
		return await coordinator.currentDiscoveredPeerSnapshot()
	}

	public func observeDiscoveredPeers() -> AsyncStream<[PeerBridgeModel]> {
		let subscriptionId = UUID()
		return AsyncStream { continuation in
			Task {
				await coordinator.registerPeerObserver(id: subscriptionId, continuation: continuation)
			}
			continuation.onTermination = { [weak self] _ in
				guard let self else { return }
				Task { await self.coordinator.removePeerObserver(id: subscriptionId) }
			}
		}
	}

	public func setPeerTrust(peerIdentifier: String, isTrusted: Bool) async throws {
		try await coordinator.setPeerTrust(peerIdentifier: peerIdentifier, isTrusted: isTrusted)
	}

	public func revokeCloudTrustSession() async throws {
		await coordinator.revokeCloudTrustSession()
	}

	public func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) async throws {
		await coordinator.addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: avatarEmoji,
			deviceName: deviceName
		)
	}

	public func removePeer(identifier: String) async throws -> Bool {
		return await coordinator.removePeer(identifier: identifier)
	}

	public func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		try await coordinator.sendPackage(
			to: peerIdentifier,
			items: items,
			onProgress: onProgress
		)
	}

	public func cancelOutgoingTransfer() async {
		await coordinator.cancelOutgoingTransfer()
	}

	public func observeIncomingPackageEvents() -> AsyncStream<IncomingPackageEvent> {
		let subscriptionId = UUID()
		return AsyncStream { continuation in
			Task {
				await coordinator.registerIncomingObserver(id: subscriptionId, continuation: continuation)
			}
			continuation.onTermination = { [weak self] _ in
				guard let self else { return }
				Task { await self.coordinator.removeIncomingObserver(id: subscriptionId) }
			}
		}
	}

	public func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		return try await coordinator.downloadIncomingItems(
			packageId: packageId,
			itemIds: itemIds,
			onProgress: onProgress
		)
	}

	public func finishIncomingPackage(packageId: String) async {
		await coordinator.finishIncomingPackage(packageId: packageId)
	}

	public func rejectIncomingPackage(packageId: String, reason: String) async {
		await coordinator.rejectIncomingPackage(packageId: packageId, reason: reason)
	}
}
