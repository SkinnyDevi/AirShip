import AirShipDomain
import AirShipCoreBindings
import Foundation

#if canImport(UIKit)
	import UIKit
#endif

internal func runBlockingFfi<T: Sendable>(
	on queue: DispatchQueue,
	operation: @escaping @Sendable () throws -> T
) async throws -> T {
	try await withCheckedThrowingContinuation { continuation in
		queue.async {
			do {
				continuation.resume(returning: try operation())
			} catch {
				continuation.resume(throwing: error)
			}
		}
	}
}

public protocol RustCoreControlling: Sendable {
	func getLocalIdentity() throws -> LocalDeviceIdentity
	func updateLocalAlias(_ updatedAlias: String) throws -> LocalDeviceIdentity
	func updateLocalAvatarEmoji(_ updatedEmoji: String) throws -> LocalDeviceIdentity
	func updateLocalDeviceName(_ updatedDeviceName: String) throws -> LocalDeviceIdentity
	func resetLocalIdentity(defaultAlias: String) throws -> LocalDeviceIdentity
	func startListening(
		bindHost: String,
		port: UInt16,
		onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void
	) throws -> UInt16
	func stopListening() throws
	func listAllPeers() throws -> [PeerBridgeModel]
	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws
	func setPeerTrustStatus(peerIdentifier: String, isTrusted: Bool) throws
	func removePeer(identifier: String) throws -> Bool
	func sendPackage(
		host: String,
		port: UInt16,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws
	func cancelOutgoingTransfer()
	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws -> [DownloadedItemResult]
	func finishIncomingPackage(packageId: String) throws
	func rejectIncomingPackage(packageId: String, reason: String) throws
}

public func defaultRustCoreStorageDirectoryURL() -> URL {
	let fileManager = FileManager.default
	let appSupport =
		fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
		?? fileManager.temporaryDirectory
	return appSupport.appendingPathComponent("AirShip", isDirectory: true)
}

public func defaultRustDeviceAlias() -> String {
	#if canImport(UIKit)
		let rawDeviceName = resolveCurrentDeviceName()
		let trimmedName = rawDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmedName.isEmpty ? "iPhone" : trimmedName
	#else
		let hostName = Host.current().localizedName ?? "Mac"
		let trimmedHost = hostName.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmedHost.isEmpty ? "AirShip Mac" : trimmedHost
	#endif
}

public func defaultRustDeviceName() -> String {
	#if canImport(UIKit)
		let environment = ProcessInfo.processInfo.environment
		return resolveAppleDeviceDisplayName(
			hardwareIdentifier: currentHardwareMachineIdentifier(),
			simulatorModelIdentifier: environment["SIMULATOR_MODEL_IDENTIFIER"],
			simulatorDeviceName: environment["SIMULATOR_DEVICE_NAME"],
			fallbackModel: resolveCurrentDeviceModel()
		)
	#else
		let hostName = Host.current().localizedName ?? "Mac"
		let trimmedHost = hostName.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmedHost.isEmpty ? "Mac" : trimmedHost
	#endif
}

#if canImport(UIKit)
	private func resolveCurrentDeviceName() -> String {
		if Thread.isMainThread {
			return MainActor.assumeIsolated { UIDevice.current.name }
		}
		return DispatchQueue.main.sync {
			UIDevice.current.name
		}
	}

	private func resolveCurrentDeviceModel() -> String {
		if Thread.isMainThread {
			return MainActor.assumeIsolated { UIDevice.current.model }
		}
		return DispatchQueue.main.sync {
			UIDevice.current.model
		}
	}
#endif

private func executeMapped<T>(_ operation: () throws -> T) throws -> T {
	do {
		return try operation()
	} catch {
		throw mapFfiError(error)
	}
}

public final class RustCoreControllerAdapter: RustCoreControlling, @unchecked Sendable {
	private let controller: AirShipCoreController

	public init(
		storageDirectoryURL: URL,
		downloadsDirectoryURL: URL,
		defaultAlias: String
	) throws {
		self.controller = try executeMapped {
			try AirShipCoreController(
				storageDirectory: storageDirectoryURL.path,
				downloadsDirectory: downloadsDirectoryURL.path,
				defaultAlias: defaultAlias
			)
		}
	}

	public func getLocalIdentity() throws -> LocalDeviceIdentity {
		return try executeMapped {
			mapFfiIdentity(try controller.getLocalIdentity())
		}
	}

	public func updateLocalAlias(_ updatedAlias: String) throws -> LocalDeviceIdentity {
		return try executeMapped {
			mapFfiIdentity(try controller.updateLocalAlias(updatedAlias: updatedAlias))
		}
	}

	public func updateLocalAvatarEmoji(_ updatedEmoji: String) throws -> LocalDeviceIdentity {
		return try executeMapped {
			mapFfiIdentity(try controller.updateLocalAvatarEmoji(updatedEmoji: updatedEmoji))
		}
	}

	public func updateLocalDeviceName(_ updatedDeviceName: String) throws -> LocalDeviceIdentity {
		return try executeMapped {
			mapFfiIdentity(
				try controller.updateLocalDeviceName(updatedDeviceName: updatedDeviceName)
			)
		}
	}

	public func resetLocalIdentity(defaultAlias: String) throws -> LocalDeviceIdentity {
		return try executeMapped {
			mapFfiIdentity(try controller.resetLocalIdentity(defaultAlias: defaultAlias))
		}
	}

	public func startListening(
		bindHost: String,
		port: UInt16,
		onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void
	) throws -> UInt16 {
		let callbackBridge = RustIncomingEventCallbackBridge(onEvent: onEvent)
		return try executeMapped {
			try controller.startListening(
				bindHost: bindHost,
				port: port,
				eventCallback: callbackBridge
			)
		}
	}

	public func stopListening() throws {
		try executeMapped {
			try controller.stopListening()
		}
	}

	public func listAllPeers() throws -> [PeerBridgeModel] {
		return try executeMapped {
			try controller.listAllPeers().map(mapFfiPeer)
		}
	}

	public func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws {
		try executeMapped {
			try controller.addPeer(
				peerIdentifier: identifier,
				displayAlias: alias,
				fingerprintHex: fingerprintHex,
				isTrusted: isTrusted,
				avatarEmoji: avatarEmoji,
				deviceName: deviceName
			)
		}
	}

	public func setPeerTrustStatus(peerIdentifier: String, isTrusted: Bool) throws {
		try executeMapped {
			try controller.setPeerTrustStatus(peerIdentifier: peerIdentifier, isTrusted: isTrusted)
		}
	}

	public func removePeer(identifier: String) throws -> Bool {
		return try executeMapped {
			try controller.removePeer(peerIdentifier: identifier)
		}
	}

	public func sendPackage(
		host: String,
		port: UInt16,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws {
		let mappedItems = items.map(mapOutgoingTransferItem)
		let callbackBridge = RustTransferProgressCallbackBridge(onProgress: onProgress)
		try executeMapped {
			try controller.sendPackage(
				host: host,
				port: port,
				items: mappedItems,
				progressCallback: callbackBridge
			)
		}
	}

	public func cancelOutgoingTransfer() {
		controller.cancelOutgoingTransfer()
	}

	public func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws -> [DownloadedItemResult] {
		let callbackBridge = RustTransferProgressCallbackBridge(onProgress: onProgress)
		return try executeMapped {
			try controller.downloadIncomingItems(
				packageId: packageId,
				itemIds: itemIds,
				progressCallback: callbackBridge
			)
			.map(mapFfiDownloadedResult)
		}
	}

	public func finishIncomingPackage(packageId: String) throws {
		try executeMapped {
			try controller.finishIncomingPackage(packageId: packageId)
		}
	}

	public func rejectIncomingPackage(packageId: String, reason: String) throws {
		try executeMapped {
			try controller.rejectIncomingPackage(packageId: packageId, reason: reason)
		}
	}
}

internal final class FallbackUnavailableRustCore: RustCoreControlling, @unchecked Sendable {
	private let initializationError: CoreBridgeError
	private let fallbackIdentity = LocalDeviceIdentity(
		userNameId: "USER_UNAVAILABLE",
		displayAlias: "AirShip",
		fingerprintHex: String(repeating: "0", count: 64),
		publicKeyBytes: Data()
	)

	init(error: Error) {
		self.initializationError = mapFfiError(error)
	}

	func getLocalIdentity() throws -> LocalDeviceIdentity { fallbackIdentity }
	func updateLocalAlias(_ updatedAlias: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func updateLocalAvatarEmoji(_ updatedEmoji: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func updateLocalDeviceName(_ updatedDeviceName: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func resetLocalIdentity(defaultAlias: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func startListening(
		bindHost: String,
		port: UInt16,
		onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void
	) throws -> UInt16 {
		throw initializationError
	}
	func stopListening() throws {}
	func listAllPeers() throws -> [PeerBridgeModel] { [] }
	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws {
		throw initializationError
	}
	func setPeerTrustStatus(peerIdentifier: String, isTrusted: Bool) throws {
		throw initializationError
	}
	func removePeer(identifier: String) throws -> Bool { throw initializationError }
	func sendPackage(
		host: String,
		port: UInt16,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws {
		throw initializationError
	}
	func cancelOutgoingTransfer() {}
	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws -> [DownloadedItemResult] {
		throw initializationError
	}
	func finishIncomingPackage(packageId: String) throws {}
	func rejectIncomingPackage(packageId: String, reason: String) throws {}
}
