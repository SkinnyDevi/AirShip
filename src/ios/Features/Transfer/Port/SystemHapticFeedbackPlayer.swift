import AirShipDomain
import Foundation

#if canImport(UIKit)
	import UIKit
#endif

@MainActor
public final class SystemHapticFeedbackPlayer: HapticFeedbackPlaying {
	#if canImport(UIKit)
		private let notificationGenerator = UINotificationFeedbackGenerator()
	#endif

	public init() {}

	public func playPackageReceivedFeedback() {
		#if canImport(UIKit)
			notificationGenerator.prepare()
			notificationGenerator.notificationOccurred(.success)
		#endif
	}
}
