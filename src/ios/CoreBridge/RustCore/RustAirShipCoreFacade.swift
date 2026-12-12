import AirShipDomain
import Foundation
import Synchronization

public typealias RustAirShipCoreBridge = RustAirShipCoreFacade

private final class AtomicSnapshot<Value: Sendable>: Sendable {
	private let storage: Mutex<Value>

	init(_ initialValue: Value) {
		self.storage = Mutex(initialValue)
	}

	func read() -> Value {
		storage.withLock { $0 }
	}

	func write(_ updatedValue: Value) {
		storage.withLock { $0 = updatedValue }
	}
}

private func seedInitialIdentity(
	from rustCore: any RustCoreControlling,
	defaultAlias: String,
	defaultDeviceName: String
) -> LocalDeviceIdentity {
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
	return initialIdentity
}

public final class RustAirShipCoreFacade: AirShipCoreBridgeProtocol, Sendable {
	private let identitySnapshot: AtomicSnapshot<LocalDeviceIdentity>
	private let statusSnapshot: AtomicSnapshot<NetworkInterfaceState>
	private let peerSynchronizer: PeerDirectorySynchronizer
	private let transferCoordinator: TransferSessionCoordinator
	private let transportCoordinator: NetworkTransportCoordinator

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
		let initialIdentity = seedInitialIdentity(
			from: rustCore,
			defaultAlias: defaultAlias,
			defaultDeviceName: defaultDeviceName
		)
		let ffiQueue = DispatchQueue(
			label: "com.skdvcsm.airship.rust.ffi",
			qos: .userInitiated,
			attributes: .concurrent
		)
		let identityBox = AtomicSnapshot(initialIdentity)
		let statusBox = AtomicSnapshot<NetworkInterfaceState>(.starting)
		let peerSync = PeerDirectorySynchronizer(
			rustCore: rustCore,
			browser: browser,
			ffiQueue: ffiQueue
		)
		let transferCoord = TransferSessionCoordinator(
			rustCore: rustCore,
			endpointResolver: endpointResolver,
			backgroundAssertion: backgroundAssertion,
			ffiQueue: ffiQueue
		)
		let recoveryWorker = NetworkInterfaceRecoveryWorker(
			policy: recoveryPolicy,
			pathMonitor: pathMonitor,
			delayScheduler: recoveryDelayScheduler
		)

		self.identitySnapshot = identityBox
		self.statusSnapshot = statusBox
		self.peerSynchronizer = peerSync
		self.transferCoordinator = transferCoord
		self.transportCoordinator = NetworkTransportCoordinator(
			rustCore: rustCore,
			portAdvertiser: portAdvertiser,
			peerSynchronizer: peerSync,
			transferCoordinator: transferCoord,
			recoveryWorker: recoveryWorker,
			onStateUpdated: { statusBox.write($0) },
			onIdentityUpdated: { identityBox.write($0) },
			defaultAlias: defaultAlias,
			bindHost: bindHost,
			ffiQueue: ffiQueue,
			initialIdentity: initialIdentity
		)
	}

	// MARK: - LocalIdentityPort

	public var identityStream: AsyncStream<LocalDeviceIdentity> {
		let subscriptionId = UUID()
		let transport = transportCoordinator
		return AsyncStream { continuation in
			Task { await transport.registerIdentityObserver(id: subscriptionId, continuation: continuation) }
			continuation.onTermination = { _ in
				Task { await transport.removeIdentityObserver(id: subscriptionId) }
			}
		}
	}

	public func currentIdentity() -> LocalDeviceIdentity {
		identitySnapshot.read()
	}

	public func getLocalUserNameId() -> String { currentIdentity().userNameId }
	public func getLocalDisplayAlias() -> String { currentIdentity().displayAlias }
	public func getLocalAvatarEmoji() -> String { currentIdentity().avatarEmoji }
	public func getLocalDeviceName() -> String { currentIdentity().deviceName }
	public func getLocalFingerprint() -> String { currentIdentity().fingerprintHex }
	public func getLocalPublicKeyBase64() -> String {
		currentIdentity().publicKeyBytes.base64EncodedString()
	}

	public func updateLocalAlias(_ updatedAlias: String) async throws {
		try await transportCoordinator.updateAlias(updatedAlias)
	}

	public func updateLocalAvatarEmoji(_ updatedEmoji: String) async throws {
		try await transportCoordinator.updateAvatarEmoji(updatedEmoji)
	}

	public func updateLocalDeviceName(_ updatedDeviceName: String) async throws {
		try await transportCoordinator.updateDeviceName(updatedDeviceName)
	}

	public func resetLocalIdentity() async throws {
		try await transportCoordinator.resetIdentity()
	}

	// MARK: - NetworkTransportPort

	public func getNetworkStatusDescription() -> String {
		statusSnapshot.read().statusDescription
	}

	public func startBroadcasting() async throws {
		try await transportCoordinator.startServices()
	}

	public func stopBroadcasting() async throws {
		await transportCoordinator.stopServices()
	}

	public func restartNetworkInterface() async throws {
		try await transportCoordinator.restartNetworkInterface()
	}

	public func refreshDiscovery() async throws {
		try await transportCoordinator.refreshDiscovery()
	}

	public func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState> {
		let subscriptionId = UUID()
		let transport = transportCoordinator
		return AsyncStream { continuation in
			Task { await transport.registerStatusObserver(id: subscriptionId, continuation: continuation) }
			continuation.onTermination = { _ in
				Task { await transport.removeStatusObserver(id: subscriptionId) }
			}
		}
	}

	// MARK: - PeerDirectoryPort

	public func listPeers() async throws -> [PeerBridgeModel] {
		try await peerSynchronizer.currentPeerSnapshot()
	}

	public func listDiscoveredPeers() async throws -> [PeerBridgeModel] {
		try await peerSynchronizer.currentDiscoveredPeerSnapshot()
	}

	public func observeDiscoveredPeers() -> AsyncStream<[PeerBridgeModel]> {
		let subscriptionId = UUID()
		let peerSync = peerSynchronizer
		return AsyncStream { continuation in
			Task { await peerSync.registerPeerObserver(id: subscriptionId, continuation: continuation) }
			continuation.onTermination = { _ in
				Task { await peerSync.removePeerObserver(id: subscriptionId) }
			}
		}
	}

	public func setPeerTrust(peerIdentifier: String, isTrusted: Bool) async throws {
		try await peerSynchronizer.setPeerTrust(peerIdentifier: peerIdentifier, isTrusted: isTrusted)
	}

	public func revokeCloudTrustSession() async throws {
		try await peerSynchronizer.revokeCloudTrustSession()
	}

	public func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) async throws {
		let peer = PeerBridgeModel(
			id: identifier,
			displayAlias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: avatarEmoji,
			deviceName: deviceName,
			isSaved: true
		)
		try await peerSynchronizer.addPeer(peer)
	}

	public func removePeer(identifier: String) async throws -> Bool {
		try await peerSynchronizer.removePeer(identifier: identifier)
	}

	// MARK: - PackageSenderPort

	public func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		guard let endpoint = await peerSynchronizer.endpoint(forPeerId: peerIdentifier) else {
			throw CoreBridgeError.peerNotFound(peerIdentifier)
		}
		try await transferCoordinator.sendPackage(
			endpoint: endpoint,
			items: items,
			onProgress: onProgress
		)
	}

	public func cancelOutgoingTransfer() async {
		await transferCoordinator.cancelOutgoingTransfer()
	}

	// MARK: - PackageReceiverPort

	public func observeIncomingPackageEvents() -> AsyncStream<IncomingPackageEvent> {
		let subscriptionId = UUID()
		let transfer = transferCoordinator
		return AsyncStream { continuation in
			Task {
				await transfer.registerIncomingObserver(id: subscriptionId, continuation: continuation)
			}
			continuation.onTermination = { _ in
				Task { await transfer.removeIncomingObserver(id: subscriptionId) }
			}
		}
	}

	public func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		try await transferCoordinator.downloadItems(
			packageId: packageId,
			itemIds: itemIds,
			onProgress: onProgress
		)
	}

	public func finishIncomingPackage(packageId: String) async {
		await transferCoordinator.finishPackage(packageId: packageId)
	}

	public func rejectIncomingPackage(packageId: String, reason: String) async {
		await transferCoordinator.rejectPackage(packageId: packageId, reason: reason)
	}
}
