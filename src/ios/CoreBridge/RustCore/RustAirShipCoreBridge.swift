import Foundation
import Network

private final class SynchronizedNetworkStateBox: @unchecked Sendable {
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

private func runBlockingFfi<T: Sendable>(
	on queue: DispatchQueue,
	operation: @escaping @Sendable () throws -> T
) async throws -> T {
	return try await withCheckedThrowingContinuation { continuation in
		queue.async {
			do {
				continuation.resume(returning: try operation())
			} catch {
				continuation.resume(throwing: error)
			}
		}
	}
}

private func sortedPeersByAlias(_ peers: some Sequence<PeerBridgeModel>) -> [PeerBridgeModel] {
	return peers.sorted { leftPeer, rightPeer in
		leftPeer.displayAlias.localizedCaseInsensitiveCompare(rightPeer.displayAlias)
			== .orderedAscending
	}
}

private func resolvedDiscoveredPeersById(
	discoveredPeers: [PeerBridgeModel],
	storedPeers: [PeerBridgeModel]
) -> [String: PeerBridgeModel] {
	let storedById = Dictionary(
		storedPeers.map { ($0.id, $0) },
		uniquingKeysWith: { _, latest in latest }
	)

	var peersById: [String: PeerBridgeModel] = [:]
	for peer in discoveredPeers {
		let stored = storedById[peer.id]
		let isTrusted = stored?.isTrusted ?? peer.isTrusted
		let resolvedDeviceName =
			peer.deviceName.isEmpty ? (stored?.deviceName ?? "") : peer.deviceName
		peersById[peer.id] = PeerBridgeModel(
			id: peer.id,
			displayAlias: peer.displayAlias,
			fingerprintHex: peer.fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: peer.avatarEmoji,
			deviceName: resolvedDeviceName,
			isOwnAccountDevice: peer.isOwnAccountDevice || (stored?.isOwnAccountDevice ?? false),
			isSaved: stored != nil
		)
	}

	return peersById
}

private func mergeDiscoveredPeers(
	discoveredPeers: [PeerBridgeModel],
	storedPeers: [PeerBridgeModel]
) -> [PeerBridgeModel] {
	let peersById = resolvedDiscoveredPeersById(
		discoveredPeers: discoveredPeers,
		storedPeers: storedPeers
	)
	return sortedPeersByAlias(peersById.values)
}

private func mergePeers(
	discoveredPeers: [PeerBridgeModel],
	storedPeers: [PeerBridgeModel]
) -> [PeerBridgeModel] {
	var peersById = resolvedDiscoveredPeersById(
		discoveredPeers: discoveredPeers,
		storedPeers: storedPeers
	)

	for storedPeer in storedPeers where peersById[storedPeer.id] == nil {
		peersById[storedPeer.id] = PeerBridgeModel(
			id: storedPeer.id,
			displayAlias: storedPeer.displayAlias,
			fingerprintHex: storedPeer.fingerprintHex,
			isTrusted: storedPeer.isTrusted,
			avatarEmoji: storedPeer.avatarEmoji,
			deviceName: storedPeer.deviceName,
			isOwnAccountDevice: storedPeer.isOwnAccountDevice,
			isSaved: true
		)
	}

	return sortedPeersByAlias(peersById.values)
}

private let placeholderFingerprintHex = String(repeating: "0", count: 64)

private func refreshedStoredPeerFingerprint(
	storedFingerprint: String,
	discoveredFingerprint: String
) -> String? {
	let trimmedStored = storedFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
	let trimmedDiscovered = discoveredFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
	if trimmedStored.caseInsensitiveCompare(trimmedDiscovered) == .orderedSame {
		return trimmedStored
	}

	let isPlaceholder = trimmedStored == placeholderFingerprintHex || trimmedStored.isEmpty
	guard isPlaceholder, trimmedDiscovered.count == 64 else {
		return nil
	}

	return trimmedDiscovered
}

private struct StoredPeerMetadataUpdate {
	let alias: String
	let fingerprintHex: String
	let avatarEmoji: String
	let deviceName: String
}

private func resolvedPeerMetadataUpdate(
	storedPeer: PeerBridgeModel,
	discoveredPeer: PeerBridgeModel
) -> StoredPeerMetadataUpdate? {
	let trimmedAlias = discoveredPeer.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
	let isMeaningfulAlias =
		!trimmedAlias.isEmpty
		&& trimmedAlias.caseInsensitiveCompare(discoveredPeer.id) != .orderedSame
	let nextAlias = isMeaningfulAlias ? trimmedAlias : storedPeer.displayAlias
	let nextEmoji = resolvedPeerAvatarEmoji(discoveredPeer.avatarEmoji)
	let nextDeviceName =
		discoveredPeer.deviceName.isEmpty ? storedPeer.deviceName : discoveredPeer.deviceName
	let hasChanged =
		nextAlias != storedPeer.displayAlias
		|| nextEmoji != storedPeer.avatarEmoji
		|| nextDeviceName != storedPeer.deviceName

	guard hasChanged else {
		return nil
	}

	guard
		let resolvedFingerprint = refreshedStoredPeerFingerprint(
			storedFingerprint: storedPeer.fingerprintHex,
			discoveredFingerprint: discoveredPeer.fingerprintHex
		)
	else {
		return nil
	}

	return StoredPeerMetadataUpdate(
		alias: nextAlias,
		fingerprintHex: resolvedFingerprint,
		avatarEmoji: nextEmoji,
		deviceName: nextDeviceName
	)
}

private actor RustCoreBridgeCoordinator {
	private let rustCore: any RustCoreControlling
	private let portAdvertiser: any BonjourPortAdvertising
	private let browser: any PeerBrowserProtocol
	private let endpointResolver: any PeerEndpointResolving
	private let backgroundAssertion: any BackgroundTaskAsserting
	private let recoveryWorker: NetworkInterfaceRecoveryWorker
	private let statusBox: SynchronizedNetworkStateBox
	private let defaultAlias: String
	private let bindHost: String
	private let ffiQueue = DispatchQueue(
		label: "com.skdvcsm.airship.rust.ffi",
		qos: .userInitiated,
		attributes: .concurrent
	)

	private var localIdentity: LocalDeviceIdentity
	private var interfaceState: NetworkInterfaceState = .starting
	private var isRunning = false
	private var serviceGeneration: UInt64 = 0
	private var discoveredPeers: [PeerBridgeModel] = []
	private var storedPeers: [PeerBridgeModel] = []
	private var peerContinuations: [UUID: AsyncStream<[PeerBridgeModel]>.Continuation] = [:]
	private var statusContinuations: [UUID: AsyncStream<NetworkInterfaceState>.Continuation] = [:]
	private var incomingContinuations: [UUID: AsyncStream<IncomingPackageEvent>.Continuation] = [:]

	init(
		rustCore: any RustCoreControlling,
		portAdvertiser: any BonjourPortAdvertising,
		browser: any PeerBrowserProtocol,
		endpointResolver: any PeerEndpointResolving,
		backgroundAssertion: any BackgroundTaskAsserting,
		recoveryWorker: NetworkInterfaceRecoveryWorker,
		statusBox: SynchronizedNetworkStateBox,
		defaultAlias: String,
		bindHost: String,
		initialIdentity: LocalDeviceIdentity
	) {
		self.rustCore = rustCore
		self.portAdvertiser = portAdvertiser
		self.browser = browser
		self.endpointResolver = endpointResolver
		self.backgroundAssertion = backgroundAssertion
		self.recoveryWorker = recoveryWorker
		self.statusBox = statusBox
		self.defaultAlias = defaultAlias
		self.bindHost = bindHost
		self.localIdentity = initialIdentity
		self.storedPeers = (try? rustCore.listAllPeers()) ?? []
	}

	func currentIdentity() -> LocalDeviceIdentity {
		return localIdentity
	}

	func updateAlias(_ updatedAlias: String) async throws {
		localIdentity = try rustCore.updateLocalAlias(updatedAlias)
		if isRunning {
			try await restartNetworkInterface()
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws {
		localIdentity = try rustCore.updateLocalAvatarEmoji(updatedEmoji)
		if isRunning {
			try await restartNetworkInterface()
		}
	}

	func updateDeviceName(_ updatedDeviceName: String) async throws {
		localIdentity = try rustCore.updateLocalDeviceName(updatedDeviceName)
		if isRunning {
			try await restartNetworkInterface()
		}
	}

	func resetIdentity() async throws {
		localIdentity = try rustCore.resetLocalIdentity(defaultAlias: defaultAlias)
		if isRunning {
			try await restartNetworkInterface()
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
		publishInterfaceState(.starting)
		try await launchTransportOrPublishFailure(expectedGeneration: serviceGeneration)
	}

	func stopServices() async {
		guard isRunning else { return }
		serviceGeneration += 1
		isRunning = false
		await recoveryWorker.stopMonitoring()
		await portAdvertiser.stopAdvertising()
		await browser.stopBrowsing()
		let core = rustCore
		_ = try? await runBlockingFfi(on: ffiQueue) { try core.stopListening() }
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
		publishInterfaceState(.starting)
		try await launchTransportOrPublishFailure(expectedGeneration: serviceGeneration)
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

	func currentPeerSnapshot() throws -> [PeerBridgeModel] {
		storedPeers = try rustCore.listAllPeers()
		return mergePeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
	}

	func currentDiscoveredPeerSnapshot() throws -> [PeerBridgeModel] {
		storedPeers = try rustCore.listAllPeers()
		return mergeDiscoveredPeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
	}

	func registerPeerObserver(
		id: UUID,
		continuation: AsyncStream<[PeerBridgeModel]>.Continuation
	) {
		peerContinuations[id] = continuation
		continuation.yield(
			mergeDiscoveredPeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
		)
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
		do {
			try rustCore.setPeerTrustStatus(peerIdentifier: peerIdentifier, isTrusted: isTrusted)
		} catch CoreBridgeError.peerNotFound {
			guard let discovered = discoveredPeers.first(where: { $0.id == peerIdentifier }) else {
				throw CoreBridgeError.peerNotFound(peerIdentifier)
			}

			try rustCore.addPeer(
				identifier: discovered.id,
				alias: discovered.displayAlias,
				fingerprintHex: discovered.fingerprintHex,
				isTrusted: isTrusted,
				avatarEmoji: discovered.avatarEmoji,
				deviceName: discovered.deviceName
			)
		}
		try reloadAndBroadcastStoredPeers()
	}

	func revokeCloudTrustSession() async throws {
		let core = rustCore
		let updatedPeers = try await runBlockingFfi(on: ffiQueue) {
			let currentPeers = try core.listAllPeers()
			for peer in currentPeers where peer.isTrusted {
				try core.setPeerTrustStatus(peerIdentifier: peer.id, isTrusted: false)
			}

			return try core.listAllPeers()
		}

		storedPeers = updatedPeers
		broadcastCurrentPeers()
	}

	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws {
		try rustCore.addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: avatarEmoji,
			deviceName: deviceName
		)
		try reloadAndBroadcastStoredPeers()
	}

	func removePeer(identifier: String) throws -> Bool {
		let removed = try rustCore.removePeer(identifier: identifier)
		try reloadAndBroadcastStoredPeers()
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

		let resolved = try await endpointResolver.resolve(endpoint: endpoint)
		let backgroundToken = await backgroundAssertion.begin(name: "AirShipOutgoingTransfer")
		defer {
			Task { await backgroundAssertion.end(backgroundToken) }
		}

		let core = rustCore
		try await runBlockingFfi(on: ffiQueue) {
			try core.sendPackage(
				host: resolved.host,
				port: resolved.port,
				items: items,
				onProgress: onProgress
			)
		}
	}

	func cancelOutgoingTransfer() {
		rustCore.cancelOutgoingTransfer()
	}

	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		let backgroundToken = await backgroundAssertion.begin(name: "AirShipIncomingTransfer")
		defer {
			Task { await backgroundAssertion.end(backgroundToken) }
		}

		let core = rustCore
		return try await runBlockingFfi(on: ffiQueue) {
			try core.downloadIncomingItems(
				packageId: packageId,
				itemIds: itemIds,
				onProgress: onProgress
			)
		}
	}

	func finishIncomingPackage(packageId: String) async {
		let core = rustCore
		_ = try? await runBlockingFfi(on: ffiQueue) {
			try core.finishIncomingPackage(packageId: packageId)
		}
	}

	func rejectIncomingPackage(packageId: String, reason: String) async {
		let core = rustCore
		_ = try? await runBlockingFfi(on: ffiQueue) {
			try core.rejectIncomingPackage(packageId: packageId, reason: reason)
		}
	}

	private func reloadAndBroadcastStoredPeers() throws {
		storedPeers = try rustCore.listAllPeers()
		broadcastCurrentPeers()
	}

	private func startRecoveryWorkerMonitoring() async {
		await recoveryWorker.startMonitoring { [weak self] attempt in
			try await self?.performAutomaticRecovery(attempt: attempt)
		}
	}

	private func performAutomaticRecovery(attempt: Int) async throws {
		guard isRunning else { return }
		serviceGeneration += 1
		publishInterfaceState(.reconnecting(attempt: attempt))
		try await launchTransportOrPublishFailure(expectedGeneration: serviceGeneration)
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
		await portAdvertiser.stopAdvertising()
		await browser.stopBrowsing()
		let core = rustCore
		let targetHost = bindHost
		_ = try? await runBlockingFfi(on: ffiQueue) { try core.stopListening() }
		guard serviceGeneration == expectedGeneration && isRunning else { return }

		let incomingHandler: @Sendable (IncomingPackageEvent) -> Void = { [weak self] event in
			Task { await self?.broadcastIncomingEvent(event) }
		}
		let assignedPort = try await runBlockingFfi(on: ffiQueue) {
			try core.startListening(bindHost: targetHost, port: 0, onEvent: incomingHandler)
		}
		guard serviceGeneration == expectedGeneration && isRunning else { return }

		try await portAdvertiser.startAdvertising(identity: localIdentity, port: assignedPort) {
			[weak self] updatedState in
			Task { await self?.handleAdvertiserState(updatedState, generation: expectedGeneration) }
		}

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

	private func handleAdvertiserState(
		_ updatedState: NetworkInterfaceState,
		generation: UInt64
	) async {
		guard generation == serviceGeneration else { return }
		guard isRunning || updatedState == .stopped else { return }
		publishInterfaceState(updatedState)
		await recoveryWorker.handleInterfaceStateChange(updatedState)
	}

	private func handleBrowserFailure(
		_ failureState: NetworkInterfaceState,
		generation: UInt64
	) async {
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

	private func handleDiscoveredRecords(
		_ records: [DiscoveredPeerRecord],
		generation: UInt64
	) {
		guard generation == serviceGeneration else { return }
		discoveredPeers = records.map(\.peerModel)
		refreshStoredAliasesFromDiscovery()
		broadcastCurrentPeers()
	}

	private func refreshStoredAliasesFromDiscovery() {
		let discoveredById = Dictionary(
			discoveredPeers.map { ($0.id, $0) },
			uniquingKeysWith: { first, _ in first }
		)
		var didUpdateStoredPeers = false
		for storedPeer in storedPeers {
			if applyDiscoveredAliasUpdate(to: storedPeer, discoveredById: discoveredById) {
				didUpdateStoredPeers = true
			}
		}

		if didUpdateStoredPeers {
			storedPeers = (try? rustCore.listAllPeers()) ?? storedPeers
		}
	}

	private func applyDiscoveredAliasUpdate(
		to storedPeer: PeerBridgeModel,
		discoveredById: [String: PeerBridgeModel]
	) -> Bool {
		guard let discovered = discoveredById[storedPeer.id],
			let update = resolvedPeerMetadataUpdate(storedPeer: storedPeer, discoveredPeer: discovered)
		else {
			return false
		}

		do {
			try rustCore.addPeer(
				identifier: storedPeer.id,
				alias: update.alias,
				fingerprintHex: update.fingerprintHex,
				isTrusted: storedPeer.isTrusted,
				avatarEmoji: update.avatarEmoji,
				deviceName: update.deviceName
			)

			return true
		} catch {
			return false
		}
	}

	private func broadcastCurrentPeers() {
		let snapshot = mergeDiscoveredPeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
		for continuation in peerContinuations.values {
			continuation.yield(snapshot)
		}
	}

	private func broadcastIncomingEvent(_ event: IncomingPackageEvent) {
		for continuation in incomingContinuations.values {
			continuation.yield(event)
		}
	}
}

public final class RustAirShipCoreBridge: AirShipCoreBridgeProtocol, @unchecked Sendable {
	private let coordinator: RustCoreBridgeCoordinator
	private let cachedIdentityLock = NSLock()
	private let statusBox: SynchronizedNetworkStateBox
	private var cachedIdentity: LocalDeviceIdentity

	public convenience init() {
		let defaultAlias = defaultRustDeviceAlias()
		let core: any RustCoreControlling
		do {
			core = try RustCoreControllerAdapter(
				storageDirectoryURL: defaultRustCoreStorageDirectoryURL(),
				downloadsDirectoryURL: defaultReceivedDownloadsDirectoryURL(),
				defaultAlias: defaultAlias
			)
		} catch {
			core = FallbackUnavailableRustCore(error: error)
		}

		self.init(rustCore: core, defaultAlias: defaultAlias)
	}

	public convenience init(
		storageDirectoryURL: URL,
		downloadsDirectoryURL: URL,
		defaultAlias: String = defaultRustDeviceAlias(),
		defaultDeviceName: String = defaultRustDeviceName(),
		portAdvertiser: any BonjourPortAdvertising = BonjourPortAdvertiser(),
		browser: any PeerBrowserProtocol = BonjourPeerBrowser(),
		endpointResolver: any PeerEndpointResolving = BonjourEndpointResolver(),
		backgroundAssertion: any BackgroundTaskAsserting = BackgroundTransferAssertion(),
		pathMonitor: any NetworkPathMonitoring = LiveNetworkPathMonitor(),
		recoveryDelayScheduler: any RecoveryDelayScheduling = LiveRecoveryDelayScheduler(),
		recoveryPolicy: NetworkRecoveryPolicy = .standard,
		bindHost: String = "0.0.0.0"
	) throws {
		let core = try RustCoreControllerAdapter(
			storageDirectoryURL: storageDirectoryURL,
			downloadsDirectoryURL: downloadsDirectoryURL,
			defaultAlias: defaultAlias
		)
		self.init(
			rustCore: core,
			defaultAlias: defaultAlias,
			defaultDeviceName: defaultDeviceName,
			portAdvertiser: portAdvertiser,
			browser: browser,
			endpointResolver: endpointResolver,
			backgroundAssertion: backgroundAssertion,
			pathMonitor: pathMonitor,
			recoveryDelayScheduler: recoveryDelayScheduler,
			recoveryPolicy: recoveryPolicy,
			bindHost: bindHost
		)
	}

	public init(
		rustCore: any RustCoreControlling,
		defaultAlias: String = defaultRustDeviceAlias(),
		defaultDeviceName: String = defaultRustDeviceName(),
		portAdvertiser: any BonjourPortAdvertising = BonjourPortAdvertiser(),
		browser: any PeerBrowserProtocol = BonjourPeerBrowser(),
		endpointResolver: any PeerEndpointResolving = BonjourEndpointResolver(),
		backgroundAssertion: any BackgroundTaskAsserting = BackgroundTransferAssertion(),
		pathMonitor: any NetworkPathMonitoring = LiveNetworkPathMonitor(),
		recoveryDelayScheduler: any RecoveryDelayScheduling = LiveRecoveryDelayScheduler(),
		recoveryPolicy: NetworkRecoveryPolicy = .standard,
		bindHost: String = "0.0.0.0"
	) {
		var initialIdentity =
			(try? rustCore.getLocalIdentity())
			?? LocalDeviceIdentity(
				userNameId: "USER_UNAVAILABLE",
				displayAlias: defaultAlias,
				fingerprintHex: String(repeating: "0", count: 64),
				publicKeyBytes: Data()
			)
		let seedDeviceName = resolvedPeerDeviceName(defaultDeviceName)
		if isGenericFallbackDeviceName(initialIdentity.deviceName),
			!seedDeviceName.isEmpty,
			seedDeviceName != initialIdentity.deviceName,
			let seededIdentity = try? rustCore.updateLocalDeviceName(seedDeviceName)
		{
			initialIdentity = seededIdentity
		}
		let sharedStatusBox = SynchronizedNetworkStateBox(initialValue: .starting)
		let worker = NetworkInterfaceRecoveryWorker(
			policy: recoveryPolicy,
			pathMonitor: pathMonitor,
			delayScheduler: recoveryDelayScheduler
		)

		self.cachedIdentity = initialIdentity
		self.statusBox = sharedStatusBox
		self.coordinator = RustCoreBridgeCoordinator(
			rustCore: rustCore,
			portAdvertiser: portAdvertiser,
			browser: browser,
			endpointResolver: endpointResolver,
			backgroundAssertion: backgroundAssertion,
			recoveryWorker: worker,
			statusBox: sharedStatusBox,
			defaultAlias: defaultAlias,
			bindHost: bindHost,
			initialIdentity: initialIdentity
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

	public func updateLocalDeviceName(_ updatedDeviceName: String) async throws {
		try await coordinator.updateDeviceName(updatedDeviceName)
		let refreshed = await coordinator.currentIdentity()
		cachedIdentityLock.withLock { cachedIdentity = refreshed }
	}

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
		return try await coordinator.currentPeerSnapshot()
	}

	public func listDiscoveredPeers() async throws -> [PeerBridgeModel] {
		return try await coordinator.currentDiscoveredPeerSnapshot()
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
		try await coordinator.revokeCloudTrustSession()
	}

	public func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) async throws {
		try await coordinator.addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: avatarEmoji,
			deviceName: deviceName
		)
	}

	public func removePeer(identifier: String) async throws -> Bool {
		return try await coordinator.removePeer(identifier: identifier)
	}

	public func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		try await coordinator.sendPackage(to: peerIdentifier, items: items, onProgress: onProgress)
	}

	public func cancelOutgoingTransfer() async {
		await coordinator.cancelOutgoingTransfer()
	}

	public func observeIncomingPackageEvents() -> AsyncStream<IncomingPackageEvent> {
		let subscriptionId = UUID()
		return AsyncStream { continuation in
			Task {
				await coordinator.registerIncomingObserver(
					id: subscriptionId,
					continuation: continuation
				)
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
