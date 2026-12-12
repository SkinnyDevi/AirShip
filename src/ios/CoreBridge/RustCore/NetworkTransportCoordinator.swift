import AirShipDomain
import Foundation

internal actor NetworkTransportCoordinator {
	private let rustCore: any RustCoreControlling
	private let portAdvertiser: any BonjourPortAdvertising
	private let peerSynchronizer: PeerDirectorySynchronizer
	private let transferCoordinator: TransferSessionCoordinator
	private let recoveryWorker: NetworkInterfaceRecoveryWorker
	private let onStateUpdated: @Sendable (NetworkInterfaceState) -> Void
	private let onIdentityUpdated: @Sendable (LocalDeviceIdentity) -> Void
	private let defaultAlias: String
	private let bindHost: String
	private let ffiQueue: DispatchQueue

	private var localIdentity: LocalDeviceIdentity
	private var interfaceState: NetworkInterfaceState = .starting
	private var isRunning = false
	private var serviceGeneration: UInt64 = 0
	private var statusContinuations: [UUID: AsyncStream<NetworkInterfaceState>.Continuation] = [:]
	private var identityContinuations: [UUID: AsyncStream<LocalDeviceIdentity>.Continuation] = [:]

	init(
		rustCore: any RustCoreControlling,
		portAdvertiser: any BonjourPortAdvertising,
		peerSynchronizer: PeerDirectorySynchronizer,
		transferCoordinator: TransferSessionCoordinator,
		recoveryWorker: NetworkInterfaceRecoveryWorker,
		onStateUpdated: @escaping @Sendable (NetworkInterfaceState) -> Void,
		onIdentityUpdated: @escaping @Sendable (LocalDeviceIdentity) -> Void,
		defaultAlias: String,
		bindHost: String,
		ffiQueue: DispatchQueue,
		initialIdentity: LocalDeviceIdentity
	) {
		self.rustCore = rustCore
		self.portAdvertiser = portAdvertiser
		self.peerSynchronizer = peerSynchronizer
		self.transferCoordinator = transferCoordinator
		self.recoveryWorker = recoveryWorker
		self.onStateUpdated = onStateUpdated
		self.onIdentityUpdated = onIdentityUpdated
		self.defaultAlias = defaultAlias
		self.bindHost = bindHost
		self.ffiQueue = ffiQueue
		self.localIdentity = initialIdentity
	}

	func registerIdentityObserver(
		id: UUID,
		continuation: AsyncStream<LocalDeviceIdentity>.Continuation
	) {
		identityContinuations[id] = continuation
		continuation.yield(localIdentity)
	}

	func removeIdentityObserver(id: UUID) {
		identityContinuations.removeValue(forKey: id)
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

	func updateAlias(_ updatedAlias: String) async throws {
		let updated = try rustCore.updateLocalAlias(updatedAlias)
		await applyIdentityChange(updated)
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws {
		let updated = try rustCore.updateLocalAvatarEmoji(updatedEmoji)
		await applyIdentityChange(updated)
	}

	func updateDeviceName(_ updatedDeviceName: String) async throws {
		let updated = try rustCore.updateLocalDeviceName(updatedDeviceName)
		await applyIdentityChange(updated)
	}

	func resetIdentity() async throws {
		let updated = try rustCore.resetLocalIdentity(defaultAlias: defaultAlias)
		await applyIdentityChange(updated)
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
		await peerSynchronizer.stopBrowsing(clearDiscovered: true)
		let core = rustCore
		_ = try? await runBlockingFfi(on: ffiQueue) { try core.stopListening() }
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
		await peerSynchronizer.clearDiscoveredPeers()
		await startBrowsing(expectedGeneration: serviceGeneration)
	}

	private func applyIdentityChange(_ updated: LocalDeviceIdentity) async {
		localIdentity = updated
		onIdentityUpdated(updated)
		for continuation in identityContinuations.values {
			continuation.yield(updated)
		}
		if isRunning {
			try? await restartNetworkInterface()
		}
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
		await peerSynchronizer.stopBrowsing(clearDiscovered: false)
		let core = rustCore
		let targetHost = bindHost
		_ = try? await runBlockingFfi(on: ffiQueue) { try core.stopListening() }
		guard serviceGeneration == expectedGeneration && isRunning else { return }

		let transfer = transferCoordinator
		let assignedPort = try await runBlockingFfi(on: ffiQueue) {
			try core.startListening(bindHost: targetHost, port: 0) { event in
				Task { await transfer.broadcastIncomingEvent(event) }
			}
		}
		guard serviceGeneration == expectedGeneration && isRunning else { return }

		try await portAdvertiser.startAdvertising(identity: localIdentity, port: assignedPort) {
			[weak self] updatedState in
			Task { await self?.handleAdvertiserState(updatedState, generation: expectedGeneration) }
		}
		guard serviceGeneration == expectedGeneration && isRunning else { return }
		await startBrowsing(expectedGeneration: expectedGeneration)
	}

	private func startBrowsing(expectedGeneration: UInt64) async {
		await peerSynchronizer.startBrowsing(
			localUserNameId: localIdentity.userNameId,
			generation: expectedGeneration,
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
		onStateUpdated(updatedState)
		for continuation in statusContinuations.values {
			continuation.yield(updatedState)
		}
	}
}
