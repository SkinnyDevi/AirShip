import AirShipDomain
import Foundation

#if canImport(UIKit)
	import UIKit
#endif

/// The default implementation of `BackgroundTaskAsserting` for iOS, which uses `UIApplication` to manage background tasks.
public final class BackgroundTransferAssertion: BackgroundTaskAsserting, @unchecked Sendable {
	public init() {}

	public func begin(name: String) async -> BackgroundTaskToken {
		#if canImport(UIKit)
			return await MainActor.run {
				let taskId = UIApplication.shared.beginBackgroundTask(withName: name) {
					// Expiration handled cleanly by system; active sockets will close if OS suspends.
				}
				return BackgroundTaskToken(rawIdentifier: taskId.rawValue)
			}
		#else
			return BackgroundTaskToken(rawIdentifier: 0)
		#endif
	}

	public func end(_ token: BackgroundTaskToken) async {
		#if canImport(UIKit)
			await MainActor.run {
				let taskId = UIBackgroundTaskIdentifier(rawValue: token.rawIdentifier)
				guard taskId != .invalid else { return }
				UIApplication.shared.endBackgroundTask(taskId)
			}
		#endif
	}
}
