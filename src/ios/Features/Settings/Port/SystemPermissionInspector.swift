import AirShipDomain
import AVFoundation
import CoreBluetooth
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

private func mapBluetoothAuthorizationStatus(_ authorizationStatus: CBManagerAuthorization)
	-> AppPermissionStatus
{
	switch authorizationStatus {
	case .allowedAlways:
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

private final class BluetoothAccessRequester: NSObject, CBCentralManagerDelegate,
	@unchecked Sendable
{
	private let lock = NSLock()
	private let delegateQueue = DispatchQueue(label: "com.skdvcsm.airship.bluetooth.permission")
	private var continuation: CheckedContinuation<AppPermissionStatus, Never>?
	private var centralClient: CBCentralManager?

	func requestAuthorization() async -> AppPermissionStatus {
		await withCheckedContinuation { continuation in
			storeContinuationAndStart(continuation)
		}
	}

	func centralManagerDidUpdateState(_ central: CBCentralManager) {
		finishRequest(with: mapBluetoothAuthorizationStatus(CBManager.authorization))
	}

	private func storeContinuationAndStart(
		_ pendingContinuation: CheckedContinuation<AppPermissionStatus, Never>
	) {
		lock.withLock {
			continuation = pendingContinuation
			centralClient = CBCentralManager(
				delegate: self,
				queue: delegateQueue,
				options: [CBCentralManagerOptionShowPowerAlertKey: false]
			)
		}
	}

	private func finishRequest(with resolvedStatus: AppPermissionStatus) {
		let pendingContinuation: CheckedContinuation<AppPermissionStatus, Never>? = lock.withLock {
			let activeContinuation = continuation
			continuation = nil
			centralClient = nil
			return activeContinuation
		}
		pendingContinuation?.resume(returning: resolvedStatus)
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
		case .bluetooth:
			return mapBluetoothAuthorizationStatus(CBManager.authorization)
		case .localNetworkDiscovery:
			return mapLocalNetworkStateToPermissionStatus(localNetworkStatusProvider())
		}
	}

	public func requestAccess(for kind: AppPermissionKind) async -> AppPermissionStatus {
		switch kind {
		case .camera:
			return await requestCameraAuthorization()
		case .bluetooth:
			return await requestBluetoothAuthorization()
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

	private func requestBluetoothAuthorization() async -> AppPermissionStatus {
		let current = mapBluetoothAuthorizationStatus(CBManager.authorization)
		guard current == .notDetermined else { return current }
		let requester = BluetoothAccessRequester()
		return await requester.requestAuthorization()
	}
}

public struct ApplicationSystemSettingsOpener: SystemSettingsOpening {
	public init() {}

	@MainActor
	public func openApplicationSettings() -> Bool {
		#if canImport(UIKit)
			guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else {
				return false
			}
			guard UIApplication.shared.canOpenURL(settingsURL) else {
				return false
			}
			UIApplication.shared.open(settingsURL)
			return true
		#else
			return false
		#endif
	}

	@MainActor
	public func openFilesFolder(at directoryURL: URL) -> Bool {
		#if canImport(UIKit)
			try? FileManager.default.createDirectory(
				at: directoryURL, withIntermediateDirectories: true)
			// The Files app resolves `shareddocuments://` URLs to folders inside this app's container.
			let filesURLString = directoryURL.absoluteString.replacingOccurrences(
				of: "file://", with: "shareddocuments://")
			guard let filesURL = URL(string: filesURLString) else {
				return false
			}
			UIApplication.shared.open(filesURL)
			return true
		#else
			return false
		#endif
	}
}
