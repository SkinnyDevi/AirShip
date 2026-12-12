import AirShipDomain
import Foundation

public final class FakeLocalIdentityPort: LocalIdentityPort, @unchecked Sendable {
	private let lock = NSLock()
	private var identity: LocalDeviceIdentity
	private var continuations: [UUID: AsyncStream<LocalDeviceIdentity>.Continuation] = [:]

	public init(
		userNameId: String = "USER_FAKE_LOCAL",
		displayAlias: String = "Fake Device",
		fingerprintHex: String = String(repeating: "a", count: 64),
		publicKeyBytes: Data = Data(repeating: 0x11, count: 32),
		avatarEmoji: String = "😊",
		deviceName: String = "Fake iPhone"
	) {
		self.identity = LocalDeviceIdentity(
			userNameId: userNameId,
			displayAlias: displayAlias,
			fingerprintHex: fingerprintHex,
			publicKeyBytes: publicKeyBytes,
			avatarEmoji: avatarEmoji,
			deviceName: deviceName
		)
	}

	public var identityStream: AsyncStream<LocalDeviceIdentity> {
		let id = UUID()
		let snapshot = currentIdentity()
		return AsyncStream { continuation in
			lock.withLock { continuations[id] = continuation }
			continuation.yield(snapshot)
			continuation.onTermination = { [weak self] _ in
				self?.removeContinuation(id: id)
			}
		}
	}

	public func currentIdentity() -> LocalDeviceIdentity {
		lock.withLock { identity }
	}

	public func updateAlias(_ updatedAlias: String) async throws {
		let updated = lock.withLock { () -> LocalDeviceIdentity in
			identity = LocalDeviceIdentity(
				userNameId: identity.userNameId,
				displayAlias: updatedAlias,
				fingerprintHex: identity.fingerprintHex,
				publicKeyBytes: identity.publicKeyBytes,
				avatarEmoji: identity.avatarEmoji,
				deviceName: identity.deviceName
			)
			return identity
		}
		broadcast(updated)
	}

	public func updateAvatarEmoji(_ updatedEmoji: String) async throws {
		let updated = lock.withLock { () -> LocalDeviceIdentity in
			identity = LocalDeviceIdentity(
				userNameId: identity.userNameId,
				displayAlias: identity.displayAlias,
				fingerprintHex: identity.fingerprintHex,
				publicKeyBytes: identity.publicKeyBytes,
				avatarEmoji: updatedEmoji,
				deviceName: identity.deviceName
			)
			return identity
		}
		broadcast(updated)
	}

	public func updateDeviceName(_ updatedDeviceName: String) async throws {
		let updated = lock.withLock { () -> LocalDeviceIdentity in
			identity = LocalDeviceIdentity(
				userNameId: identity.userNameId,
				displayAlias: identity.displayAlias,
				fingerprintHex: identity.fingerprintHex,
				publicKeyBytes: identity.publicKeyBytes,
				avatarEmoji: identity.avatarEmoji,
				deviceName: updatedDeviceName
			)
			return identity
		}
		broadcast(updated)
	}

	public func resetIdentity() async throws {
		let updated = lock.withLock { () -> LocalDeviceIdentity in
			identity = LocalDeviceIdentity(
				userNameId: "USER_RESET_\(UUID().uuidString.prefix(8))",
				displayAlias: identity.displayAlias,
				fingerprintHex: String(repeating: "f", count: 64),
				publicKeyBytes: Data(repeating: 0x22, count: 32),
				avatarEmoji: identity.avatarEmoji,
				deviceName: identity.deviceName
			)
			return identity
		}
		broadcast(updated)
	}

	private func broadcast(_ updated: LocalDeviceIdentity) {
		let active = lock.withLock { Array(continuations.values) }
		active.forEach { $0.yield(updated) }
	}

	private func removeContinuation(id: UUID) {
		lock.withLock { _ = continuations.removeValue(forKey: id) }
	}
}

public final class FakeNetworkTransportPort: NetworkTransportPort, @unchecked Sendable {
	private let lock = NSLock()
	private var state: NetworkInterfaceState
	private var continuations: [UUID: AsyncStream<NetworkInterfaceState>.Continuation] = [:]
	public private(set) var startCount = 0
	public private(set) var stopCount = 0
	public private(set) var restartCount = 0
	public private(set) var refreshDiscoveryCount = 0

	public init(initialState: NetworkInterfaceState = .active) {
		self.state = initialState
	}

	public var networkStateStream: AsyncStream<NetworkInterfaceState> {
		let id = UUID()
		let snapshot = lock.withLock { state }
		return AsyncStream { continuation in
			lock.withLock { continuations[id] = continuation }
			continuation.yield(snapshot)
			continuation.onTermination = { [weak self] _ in
				self?.removeContinuation(id: id)
			}
		}
	}

	public func currentNetworkStatusDescription() -> String {
		lock.withLock { state.statusDescription }
	}

	public func start() async throws {
		lock.withLock {
			startCount += 1
			state = .active
		}
		broadcast(.active)
	}

	public func stop() async throws {
		lock.withLock {
			stopCount += 1
			state = .stopped
		}
		broadcast(.stopped)
	}

	public func restart() async throws {
		lock.withLock {
			restartCount += 1
			state = .active
		}
		broadcast(.active)
	}

	public func refreshDiscovery() async throws {
		lock.withLock { refreshDiscoveryCount += 1 }
	}

	public func handleAppForegrounded() async throws {
		try await start()
	}

	private func broadcast(_ updated: NetworkInterfaceState) {
		let active = lock.withLock { Array(continuations.values) }
		active.forEach { $0.yield(updated) }
	}

	private func removeContinuation(id: UUID) {
		lock.withLock { _ = continuations.removeValue(forKey: id) }
	}
}

public final class FakePeerDirectoryPort: PeerDirectoryPort, @unchecked Sendable {
	private let lock = NSLock()
	private var storedPeers: [Peer]
	private var discoveredPeers: [Peer]
	private var continuations: [UUID: AsyncStream<[Peer]>.Continuation] = [:]
	public private(set) var revokeCloudTrustCount = 0

	public init(storedPeers: [Peer] = [], discoveredPeers: [Peer] = []) {
		self.storedPeers = storedPeers
		self.discoveredPeers = discoveredPeers
	}

	public var peersStream: AsyncStream<[Peer]> {
		let id = UUID()
		let snapshot = lock.withLock { discoveredPeers }
		return AsyncStream { continuation in
			lock.withLock { continuations[id] = continuation }
			continuation.yield(snapshot)
			continuation.onTermination = { [weak self] _ in
				self?.removeContinuation(id: id)
			}
		}
	}

	public func listPeers() async throws -> [Peer] {
		lock.withLock { storedPeers + discoveredPeers.filter { discovered in
			!storedPeers.contains(where: { $0.id == discovered.id })
		}}
	}

	public func listDiscoveredPeers() async throws -> [Peer] {
		lock.withLock { discoveredPeers }
	}

	public func addPeer(_ peer: Peer) async throws {
		lock.withLock {
			storedPeers.removeAll { $0.id == peer.id }
			storedPeers.append(peer)
		}
	}

	public func removePeer(id: String) async throws -> Bool {
		lock.withLock {
			let before = storedPeers.count
			storedPeers.removeAll { $0.id == id }
			return storedPeers.count < before
		}
	}

	public func setPeerTrust(id: String, isTrusted: Bool) async throws {
		lock.withLock {
			if let index = storedPeers.firstIndex(where: { $0.id == id }) {
				let existing = storedPeers[index]
				storedPeers[index] = Peer(
					id: existing.id,
					displayAlias: existing.displayAlias,
					fingerprintHex: existing.fingerprintHex,
					isTrusted: isTrusted,
					avatarEmoji: existing.avatarEmoji,
					deviceName: existing.deviceName,
					isOwnAccountDevice: existing.isOwnAccountDevice,
					isSaved: true
				)
			} else if let discovered = discoveredPeers.first(where: { $0.id == id }) {
				storedPeers.append(
					Peer(
						id: discovered.id,
						displayAlias: discovered.displayAlias,
						fingerprintHex: discovered.fingerprintHex,
						isTrusted: isTrusted,
						avatarEmoji: discovered.avatarEmoji,
						deviceName: discovered.deviceName,
						isOwnAccountDevice: discovered.isOwnAccountDevice,
						isSaved: true
					)
				)
			}
		}
	}

	public func revokeCloudTrustSession() async throws {
		lock.withLock {
			revokeCloudTrustCount += 1
			storedPeers.removeAll()
		}
	}

	private func removeContinuation(id: UUID) {
		lock.withLock { _ = continuations.removeValue(forKey: id) }
	}
}

public final class FakePackageSenderPort: PackageSenderPort, @unchecked Sendable {
	private let lock = NSLock()
	public private(set) var sentPackages: [(peerId: String, items: [OutgoingTransferItem])] = []
	public private(set) var cancelCount = 0

	public init() {}

	public func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		lock.withLock {
			sentPackages.append((peerIdentifier, items))
		}
		onProgress(TransferProgressUpdate(phase: .completed))
	}

	public func cancelOutgoingTransfer() async {
		lock.withLock { cancelCount += 1 }
	}
}

public final class FakePackageReceiverPort: PackageReceiverPort, @unchecked Sendable {
	private let lock = NSLock()
	private var continuations: [UUID: AsyncStream<IncomingPackageEvent>.Continuation] = [:]
	public private(set) var downloadedItemIds: [String] = []
	public private(set) var finishedPackageIds: [String] = []
	public private(set) var rejectedPackageIds: [String] = []

	public init() {}

	public var incomingPackageEvents: AsyncStream<IncomingPackageEvent> {
		let id = UUID()
		return AsyncStream { continuation in
			lock.withLock { continuations[id] = continuation }
			continuation.onTermination = { [weak self] _ in
				self?.removeContinuation(id: id)
			}
		}
	}

	public func emit(_ event: IncomingPackageEvent) {
		let active = lock.withLock { Array(continuations.values) }
		active.forEach { $0.yield(event) }
	}

	public func downloadItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		lock.withLock { downloadedItemIds.append(contentsOf: itemIds) }
		onProgress(TransferProgressUpdate(phase: .completed))
		return itemIds.map { DownloadedItemResult(itemId: $0, savedFileURL: nil, textContent: "ok") }
	}

	public func finishPackage(packageId: String) async {
		lock.withLock { finishedPackageIds.append(packageId) }
	}

	public func rejectPackage(packageId: String, reason: String) async {
		lock.withLock { rejectedPackageIds.append(packageId) }
	}

	private func removeContinuation(id: UUID) {
		lock.withLock { _ = continuations.removeValue(forKey: id) }
	}
}
