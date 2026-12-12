import AirShipCoreBindings
import AirShipDomain
import Foundation

internal final class RustTransferProgressCallbackBridge: FfiTransferProgressCallback,
	@unchecked Sendable
{
	private let onProgressHandler: @Sendable (TransferProgressUpdate) -> Void

	init(onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void) {
		self.onProgressHandler = onProgress
	}

	func onProgress(phase: FfiTransferProgressPhase) {
		onProgressHandler(mapFfiProgressPhase(phase))
	}
}

internal final class RustIncomingEventCallbackBridge: FfiIncomingEventCallback, @unchecked Sendable
{
	private let onEventHandler: @Sendable (IncomingPackageEvent) -> Void

	init(onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void) {
		self.onEventHandler = onEvent
	}

	func onEvent(event: FfiIncomingPackageEvent) {
		onEventHandler(mapFfiIncomingEvent(event))
	}
}
