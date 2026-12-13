import AirShipDomain
import AVFoundation
import Foundation

#if canImport(UIKit)
	import UIKit
#endif

private func mapCameraAuthorizationStatus(_ authorizationStatus: AVAuthorizationStatus)
	-> AppPermissionStatus
{
	switch authorizationStatus {
	case .authorized:
		return .authorized
	case .notDetermined:
		return .notDetermined
	case .denied:
		return .denied
	case .restricted:
		return .restricted
	@unknown default:
		return .denied
	}
}

public final class SystemPermissionInspector: PermissionStatusInspecting, @unchecked Sendable {
	private let localNetworkStatusProvider: @Sendable () -> NetworkInterfaceState

	public init(
		localNetworkStatusProvider: @escaping @Sendable () -> NetworkInterfaceState = { .starting }
	) {
		self.localNetworkStatusProvider = localNetworkStatusProvider
	}

	public func currentStatus(for kind: AppPermissionKind) async -> AppPermissionStatus {
		switch kind {
		case .camera:
			return await currentCameraStatus()
		case .files, .language:
			return .authorized
		case .localNetworkDiscovery:
			return mapLocalNetworkStateToPermissionStatus(localNetworkStatusProvider())
		}
	}

	public func requestAccess(for kind: AppPermissionKind) async -> AppPermissionStatus {
		switch kind {
		case .camera:
			return await requestCameraAuthorization()
		case .files, .localNetworkDiscovery, .language:
			return await currentStatus(for: kind)
		}
	}

	private func currentCameraStatus() async -> AppPermissionStatus {
		#if canImport(UIKit)
			let isCameraAvailable = await MainActor.run {
				UIImagePickerController.isSourceTypeAvailable(.camera)
			}
			guard isCameraAvailable else { return .unavailable }
			return mapCameraAuthorizationStatus(AVCaptureDevice.authorizationStatus(for: .video))
		#else
			return .unavailable
		#endif
	}

	private func requestCameraAuthorization() async -> AppPermissionStatus {
		let current = await currentCameraStatus()
		guard current == .notDetermined else { return current }
		let isGranted = await AVCaptureDevice.requestAccess(for: .video)
		return isGranted ? .authorized : .denied
	}
}
