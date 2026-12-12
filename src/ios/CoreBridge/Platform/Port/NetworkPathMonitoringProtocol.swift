import Foundation

public protocol NetworkPathMonitoring: Sendable {
	func startMonitoring(onEvent: @escaping @Sendable (NetworkPathEvent) -> Void) async
	func stopMonitoring() async
}
