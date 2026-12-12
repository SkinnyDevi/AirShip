import AirShipDomain
import Foundation
import Network

internal actor TransferSessionCoordinator {
	private let rustCore: any RustCoreControlling
	private let endpointResolver: any PeerEndpointResolving
	private let backgroundAssertion: any BackgroundTaskAsserting
	private let ffiQueue: DispatchQueue

	private var incomingContinuations: [UUID: AsyncStream<IncomingPackageEvent>.Continuation] = [:]

	init(
		rustCore: any RustCoreControlling,
		endpointResolver: any PeerEndpointResolving,
		backgroundAssertion: any BackgroundTaskAsserting,
		ffiQueue: DispatchQueue
	) {
		self.rustCore = rustCore
		self.endpointResolver = endpointResolver
		self.backgroundAssertion = backgroundAssertion
		self.ffiQueue = ffiQueue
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

	func broadcastIncomingEvent(_ event: IncomingPackageEvent) {
		for continuation in incomingContinuations.values {
			continuation.yield(event)
		}
	}

	func sendPackage(
		endpoint: NWEndpoint,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws {
		let resolved = try await endpointResolver.resolve(endpoint: endpoint)
		let backgroundToken = await backgroundAssertion.begin(name: "AirShipOutgoingTransfer")
		defer {
			let assertion = backgroundAssertion
			Task { await assertion.end(backgroundToken) }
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

	func downloadItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		let backgroundToken = await backgroundAssertion.begin(name: "AirShipIncomingTransfer")
		defer {
			let assertion = backgroundAssertion
			Task { await assertion.end(backgroundToken) }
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

	func finishPackage(packageId: String) async {
		let core = rustCore
		_ = try? await runBlockingFfi(on: ffiQueue) {
			try core.finishIncomingPackage(packageId: packageId)
		}
	}

	func rejectPackage(packageId: String, reason: String) async {
		let core = rustCore
		_ = try? await runBlockingFfi(on: ffiQueue) {
			try core.rejectIncomingPackage(packageId: packageId, reason: reason)
		}
	}
}
