import Foundation

public protocol CameraAccessAuthorizing: Sendable {
	func requestCameraAccess() async -> CameraAuthorizationResult
}
