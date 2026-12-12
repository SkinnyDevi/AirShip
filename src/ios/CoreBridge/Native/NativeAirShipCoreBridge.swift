import AirShipDomain
import AirShipCoreBridge
import Foundation
import Network

private final class NativeSynchronizedNetworkStateBox: @unchecked Sendable {
	private let lock = NSLock()
	private var storedState: NetworkInterfaceState

	init(initialValue: NetworkInterfaceState) {
		self.storedState = initialValue
	}

	func currentState() -> NetworkInterfaceState {
		return lock.withLock { storedState }
	}

	func update(_ updatedState: NetworkInterfaceState) {
		lock.withLock { storedState = updatedState }
	}
}

private actor NativeCoreBridgeCoordinator {
	private let identityStore: any DeviceIdentityStoring
	private let advertiser: any PeerAdvertiserProtocol
	private let browser: any PeerBrowserProtocol
	private let transferClient: any PackageTransferSending
	private let backgroundAssertion: any BackgroundTaskAsserting
	private let recoveryWorker: NetworkInterfaceRecoveryWorker
	private let statusBox: NativeSynchronizedNetworkStateBox
	private let downloadsDirectoryURL: URL

	private var localIdentity: LocalDeviceIdentity
	private var interfaceState: NetworkInterfaceState = .starting
	private var isRunning = false
	private var serviceGeneration: UInt64 = 0
	private var discoveredPeers: [PeerBridgeModel] = []
	private var storedTrustPeersById: [String: PeerBridgeModel] = [:]
	private var peerContinuations: [UUID: AsyncStream<[PeerBridgeModel]>.Continuation] = [:]
	private var statusContinuations: [UUID: AsyncStream<NetworkInterfaceState>.Continuation] = [:]
	private var incomingContinuations: [UUID: AsyncStream<IncomingPackageEvent>.Continuation] = [:]
	private var activeOutgoingChannel: (any FramedByteChannel)?
	private var isOutgoingChannelReady = false
	private var didCancelActiveOutgoingTransfer = false
	private var activeIncomingSession: IncomingPackageSession?

	init(
		identityStore: any DeviceIdentityStoring,
		advertiser: any PeerAdvertiserProtocol,
		browser: any PeerBrowserProtocol,
		transferClient: any PackageTransferSending,
		backgroundAssertion: any BackgroundTaskAsserting,
		recoveryWorker: NetworkInterfaceRecoveryWorker,
		statusBox: NativeSynchronizedNetworkStateBox,
		downloadsDirectoryURL: URL
	) {
		self.identityStore = identityStore
		self.advertiser = advertiser
		self.browser = browser
		self.transferClient = transferClient
		self.backgroundAssertion = backgroundAssertion
		self.recoveryWorker = recoveryWorker
		self.statusBox = statusBox
		self.downloadsDirectoryURL = downloadsDirectoryURL
		self.localIdentity = identityStore.loadOrCreateIdentity()
	}

	func currentIdentity() -> LocalDeviceIdentity {
		return localIdentity
	}

	func currentNetworkState() -> NetworkInterfaceState {
		return interfaceState
	}

	func updateAlias(_ updatedAlias: String) async throws {
		localIdentity = identityStore.updateDisplayAlias(updatedAlias)
		if isRunning {
			try await restartServices()
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws {
		localIdentity = identityStore.updateAvatarEmoji(updatedEmoji)
		if isRunning {
			try await restartServices()
		}
	}

	func resetIdentity() async throws {
		localIdentity = identityStore.regenerateIdentity()
		if isRunning {
			try await restartServices()
		}
	}

	func startServices() async throws {
		if isRunning {
			guard interfaceState.requiresRestartOnResume else { return }
			try await restartNetworkInterface()
			return
		}
		isRunning = true
		await startRecoveryWorkerMonitoring()
		serviceGeneration += 1
		let expectedGeneration = serviceGeneration
		publishInterfaceState(.starting)
		try await launchTransportOrPublishFailure(expectedGeneration: expectedGeneration)
	}

	func stopServices() async {
		guard isRunning else { return }
		serviceGeneration += 1
		isRunning = false
		await recoveryWorker.stopMonitoring()
		await advertiser.stopAdvertising()
		await browser.stopBrowsing()
		discoveredPeers = []
		broadcastCurrentPeers()
		publishInterfaceState(.stopped)
	}

	func restartNetworkInterface() async throws {
		await recoveryWorker.resetBackoffAndCancelPending()
		let wasStopped = !isRunning
		isRunning = true
		if wasStopped {
			await startRecoveryWorkerMonitoring()
		}
		serviceGeneration += 1
		let expectedGeneration = serviceGeneration
		publishInterfaceState(.starting)
		try await launchTransportOrPublishFailure(expectedGeneration: expectedGeneration)
	}

	func refreshDiscovery() async throws {
		guard isRunning else {
			try await startServices()
			return
		}
		guard interfaceState.isHealthy else {
			try await restartNetworkInterface()
			return
		}

		discoveredPeers = []
		broadcastCurrentPeers()
		await startBrowser(expectedGeneration: serviceGeneration)
	}

	func currentPeerSnapshot() -> [PeerBridgeModel] {
		return mergedPeerList()
	}

	func currentDiscoveredPeerSnapshot() -> [PeerBridgeModel] {
		return discoveredPeerList()
	}

	func registerPeerObserver(
		id: UUID,
		continuation: AsyncStream<[PeerBridgeModel]>.Continuation
	) {
		peerContinuations[id] = continuation
		continuation.yield(discoveredPeerList())
	}

	func removePeerObserver(id: UUID) {
		peerContinuations.removeValue(forKey: id)
	}

	func registerStatusObserver(
		id: UUID,
		continuation: AsyncStream<NetworkInterfaceState>.Continuation
	) {
		statusContinuations[id] = continuation
		continuation.yield(interfaceState)
	}

	func removeStatusObserver(id: UUID) {
		statusContinuations.removeValue(forKey: id)
	}

	func registerIncomingObserver(
		id: UUID,
		continuation: AsyncStream<IncomingPackageEvent>.Continuation
	) {
		incomingContinuations[id] = continuation
	}

	func removeIncomingObserver(id: UUID) {
		incomingContinuations.removeValue(forKey: id)
	}

	func setPeerTrust(peerIdentifier: String, isTrusted: Bool) throws {
		if let stored = storedTrustPeersById[peerIdentifier] {
			storedTrustPeersById[peerIdentifier] = PeerBridgeModel(
				id: stored.id,
				displayAlias: stored.displayAlias,
				fingerprintHex: stored.fingerprintHex,
				isTrusted: isTrusted,
				avatarEmoji: stored.avatarEmoji,
				deviceName: stored.deviceName,
				isOwnAccountDevice: stored.isOwnAccountDevice,
				isSaved: true
			)
		} else if let discovered = discoveredPeers.first(where: { $0.id == peerIdentifier }) {
			storedTrustPeersById[peerIdentifier] = PeerBridgeModel(
				id: discovered.id,
				displayAlias: discovered.displayAlias,
				fingerprintHex: discovered.fingerprintHex,
				isTrusted: isTrusted,
				avatarEmoji: discovered.avatarEmoji,
				deviceName: discovered.deviceName,
				isOwnAccountDevice: discovered.isOwnAccountDevice,
				isSaved: true
			)
		} else {
			throw CoreBridgeError.peerNotFound(peerIdentifier)
		}
		broadcastCurrentPeers()
	}

	func revokeCloudTrustSession() {
		for (peerId, peer) in storedTrustPeersById where peer.isTrusted {
			storedTrustPeersById[peerId] = PeerBridgeModel(
				id: peer.id,
				displayAlias: peer.displayAlias,
				fingerprintHex: peer.fingerprintHex,
				isTrusted: false,
				avatarEmoji: peer.avatarEmoji,
				deviceName: peer.deviceName,
				isOwnAccountDevice: peer.isOwnAccountDevice,
				isSaved: true
			)
		}

		broadcastCurrentPeers()
	}

	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) {
		storedTrustPeersById[identifier] = PeerBridgeModel(
			id: identifier,
			displayAlias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: avatarEmoji,
			deviceName: deviceName,
			isSaved: true
		)
		broadcastCurrentPeers()
	}

	func removePeer(identifier: String) -> Bool {
		let removed = storedTrustPeersById.removeValue(forKey: identifier) != nil
		broadcastCurrentPeers()
		return removed
	}

	func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		guard let endpoint = await browser.endpoint(forPeerId: peerIdentifier) else {
			throw CoreBridgeError.peerNotFound(peerIdentifier)
		}
		let channel = NetworkFramedChannel(endpoint: endpoint, parameters: makeAirShipTcpParameters())
		activeOutgoingChannel = channel
		isOutgoingChannelReady = false
		didCancelActiveOutgoingTransfer = false
		let backgroundToken = await backgroundAssertion.begin(name: "AirShipOutgoingTransfer")

		defer {
			clearOutgoingChannelIfMatching(channel)
			Task {
				await channel.close()
				await backgroundAssertion.end(backgroundToken)
			}
		}

		onProgress(TransferProgressUpdate(phase: .connecting))
		do {
			try await channel.connectAndAwaitReady()
			isOutgoingChannelReady = true
			try await transferClient.sendPackage(
				channel: channel,
				senderIdentity: localIdentity,
				items: items,
				onProgress: onProgress
			)
		} catch {
			if didCancelActiveOutgoingTransfer {
				throw CoreBridgeError.transferCancelled
			}
			throw error
		}
	}

	func cancelOutgoingTransfer() async {
		guard let channel = activeOutgoingChannel else { return }
		didCancelActiveOutgoingTransfer = true
		let shouldSendCancelFrame = isOutgoingChannelReady
		activeOutgoingChannel = nil
		isOutgoingChannelReady = false
		if shouldSendCancelFrame,
			let cancelFrame = try? encodeWireFrame(
				type: .transferError,
				payload: WireErrorPayload(
					message: TransferCancellationConstants.wireCancelledBySenderMessage)
			)
		{
			try? await channel.writeFrame(cancelFrame)
		}
		await channel.close()
	}

	private func clearOutgoingChannelIfMatching(_ channel: any FramedByteChannel) {
		guard let currentChannel = activeOutgoingChannel,
			(currentChannel as AnyObject) === (channel as AnyObject)
		else {
			return
		}
		activeOutgoingChannel = nil
		isOutgoingChannelReady = false
	}

	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		guard let session = activeIncomingSession, session.manifest.packageId == packageId else {
			throw CoreBridgeError.transferFailed("Incoming package session is no longer active")
		}
		let backgroundToken = await backgroundAssertion.begin(name: "AirShipIncomingTransfer")
		defer {
			Task { await backgroundAssertion.end(backgroundToken) }
		}
		return try await session.downloadItems(itemIds: itemIds, onProgress: onProgress)
	}

	func finishIncomingPackage(packageId: String) async {
		guard let session = activeIncomingSession, session.manifest.packageId == packageId else {
			return
		}
		activeIncomingSession = nil
		await session.finishSession()
	}

	func rejectIncomingPackage(packageId: String, reason: String) async {
		guard let session = activeIncomingSession, session.manifest.packageId == packageId else {
			return
		}
		activeIncomingSession = nil
		await session.rejectSession(reason: reason)
	}

	private func restartServices() async throws {
		try await restartNetworkInterface()
	}

	private func startRecoveryWorkerMonitoring() async {
		await recoveryWorker.startMonitoring { [weak self] attempt in
			try await self?.performAutomaticRecovery(attempt: attempt)
		}
	}

	private func performAutomaticRecovery(attempt: Int) async throws {
		guard isRunning else { return }
		serviceGeneration += 1
		let expectedGeneration = serviceGeneration
		publishInterfaceState(.reconnecting(attempt: attempt))
		try await launchTransportOrPublishFailure(expectedGeneration: expectedGeneration)
	}

	private func launchTransportOrPublishFailure(expectedGeneration: UInt64) async throws {
		do {
			try await relaunchTransport(expectedGeneration: expectedGeneration)
		} catch {
			let failedState = NetworkInterfaceState.failed(
				reason: error.localizedDescription,
				isRecoverable: true
			)
			publishInterfaceState(failedState)
			await recoveryWorker.handleInterfaceStateChange(failedState)
			throw error
		}
	}

	private func relaunchTransport(expectedGeneration: UInt64) async throws {
		await advertiser.stopAdvertising()
		await browser.stopBrowsing()
		guard serviceGeneration == expectedGeneration && isRunning else { return }

		try await advertiser.startAdvertising(
			identity: localIdentity,
			onIncomingChannel: { [weak self] channel in
				Task { await self?.acceptIncomingChannel(channel) }
			},
			onStateChange: { [weak self] updatedState in
				Task { await self?.handleAdvertiserState(updatedState, generation: expectedGeneration) }
			}
		)
		guard serviceGeneration == expectedGeneration && isRunning else { return }
		await startBrowser(expectedGeneration: expectedGeneration)
	}

	private func startBrowser(expectedGeneration: UInt64) async {
		await browser.startBrowsing(
			localUserNameId: localIdentity.userNameId,
			onPeersChanged: { [weak self] records in
				Task { await self?.handleDiscoveredRecords(records, generation: expectedGeneration) }
			},
			onFailure: { [weak self] failureState in
				Task { await self?.handleBrowserFailure(failureState, generation: expectedGeneration) }
			}
		)
	}

	private func handleAdvertiserState(_ updatedState: NetworkInterfaceState, generation: UInt64)
		async
	{
		guard generation == serviceGeneration else { return }
		guard isRunning || updatedState == .stopped else { return }
		publishInterfaceState(updatedState)
		await recoveryWorker.handleInterfaceStateChange(updatedState)
	}

	private func handleBrowserFailure(_ failureState: NetworkInterfaceState, generation: UInt64) async
	{
		guard generation == serviceGeneration && isRunning else { return }
		publishInterfaceState(failureState)
		await recoveryWorker.handleInterfaceStateChange(failureState)
	}

	private func publishInterfaceState(_ updatedState: NetworkInterfaceState) {
		interfaceState = updatedState
		statusBox.update(updatedState)
		for continuation in statusContinuations.values {
			continuation.yield(updatedState)
		}
	}

	private func handleDiscoveredRecords(_ records: [DiscoveredPeerRecord], generation: UInt64) {
		guard generation == serviceGeneration else { return }
		discoveredPeers = records.map { $0.peerModel }
		broadcastCurrentPeers()
	}

	private func resolvedDiscoveredPeersById() -> [String: PeerBridgeModel] {
		var peersById: [String: PeerBridgeModel] = [:]
		for peer in discoveredPeers {
			let stored = storedTrustPeersById[peer.id]
			let trustFlag = stored?.isTrusted ?? peer.isTrusted
			let deviceName = peer.deviceName.isEmpty ? (stored?.deviceName ?? "") : peer.deviceName
			peersById[peer.id] = PeerBridgeModel(
				id: peer.id,
				displayAlias: peer.displayAlias,
				fingerprintHex: peer.fingerprintHex,
				isTrusted: trustFlag,
				avatarEmoji: peer.avatarEmoji,
				deviceName: deviceName,
				isOwnAccountDevice: peer.isOwnAccountDevice || (stored?.isOwnAccountDevice ?? false),
				isSaved: stored != nil
			)
		}
		return peersById
	}

	private func discoveredPeerList() -> [PeerBridgeModel] {
		let peersById = resolvedDiscoveredPeersById()
		return peersById.values.sorted { leftPeer, rightPeer in
			leftPeer.displayAlias.localizedCaseInsensitiveCompare(rightPeer.displayAlias)
				== .orderedAscending
		}
	}

	private func mergedPeerList() -> [PeerBridgeModel] {
		var peersById = resolvedDiscoveredPeersById()
		for (identifier, storedPeer) in storedTrustPeersById where peersById[identifier] == nil {
			peersById[identifier] = storedPeer
		}
		return peersById.values.sorted { leftPeer, rightPeer in
			leftPeer.displayAlias.localizedCaseInsensitiveCompare(rightPeer.displayAlias)
				== .orderedAscending
		}
	}

	private func broadcastCurrentPeers() {
		let snapshot = discoveredPeerList()
		for continuation in peerContinuations.values {
			continuation.yield(snapshot)
		}
	}

	private func acceptIncomingChannel(_ channel: any FramedByteChannel) async {
		if activeIncomingSession != nil {
			if let rejectFrame = try? encodeWireFrame(
				type: .transferRejected,
				payload: WireReasonPayload(reason: "Recipient is busy with another transfer")
			) {
				try? await channel.writeFrame(rejectFrame)
			}
			await channel.close()
			return
		}

		do {
			let (session, offer) = try await IncomingPackageSession.open(
				channel: channel,
				downloadsDirectoryURL: downloadsDirectoryURL,
				onClosed: { [weak self] packageId, senderAlias, closeReason in
					Task {
						await self?.handleIncomingSessionClosed(
							packageId: packageId,
							senderAlias: senderAlias,
							reason: closeReason
						)
					}
				}
			)
			activeIncomingSession = session
			broadcastIncomingEvent(.offerReceived(offer))
		} catch {
			await channel.close()
		}
	}

	private func handleIncomingSessionClosed(
		packageId: String,
		senderAlias: String,
		reason: IncomingSessionCloseReason
	) {
		if activeIncomingSession?.manifest.packageId == packageId {
			activeIncomingSession = nil
		}
		if reason == .cancelledBySender {
			broadcastIncomingEvent(.cancelledBySender(packageId: packageId, senderAlias: senderAlias))
		}
	}

	private func broadcastIncomingEvent(_ event: IncomingPackageEvent) {
		for continuation in incomingContinuations.values {
			continuation.yield(event)
		}
	}
}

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
