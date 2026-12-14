import AirShipDomain
@preconcurrency import FirebaseAuth
@preconcurrency import FirebaseFirestore
import Foundation
import Network

internal final class FirebaseNetworkReachabilityMonitor: @unchecked Sendable {
	internal static let shared = FirebaseNetworkReachabilityMonitor()

	private let lock = NSLock()
	private let monitor = NWPathMonitor()
	private let queue = DispatchQueue(label: "com.airship.firebase.reachability")
	private var isPathSatisfied: Bool?

	private init() {
		monitor.pathUpdateHandler = { [weak self] path in
			self?.updatePathStatus(path.status == .satisfied)
		}
		monitor.start(queue: queue)
	}

	internal func ensureOnline() throws {
		let satisfied = lock.withLock { isPathSatisfied }
		if satisfied == false {
			throw AuthError.networkUnavailable
		}
	}

	private func updatePathStatus(_ satisfied: Bool) {
		lock.withLock {
			isPathSatisfied = satisfied
		}
	}
}

private let networkURLErrorCodes: Set<Int> = [
	NSURLErrorNotConnectedToInternet,
	NSURLErrorTimedOut,
	NSURLErrorNetworkConnectionLost,
	NSURLErrorCannotConnectToHost,
	NSURLErrorCannotFindHost,
	NSURLErrorDNSLookupFailed,
	NSURLErrorDataNotAllowed,
	NSURLErrorInternationalRoamingOff,
	NSURLErrorCannotLoadFromNetwork,
]

internal func isFirebaseNetworkError(_ error: Error) -> Bool {
	if let authError = error as? AuthError, authError == .networkUnavailable {
		return true
	}

	let nsError = error as NSError
	if nsError.domain == NSURLErrorDomain, networkURLErrorCodes.contains(nsError.code) {
		return true
	}

	if nsError.domain == FirestoreErrorDomain,
		let code = FirestoreErrorCode.Code(rawValue: nsError.code),
		code == .unavailable || code == .deadlineExceeded
	{
		return true
	}

	if nsError.domain == AuthErrorDomain,
		let code = AuthErrorCode(rawValue: nsError.code),
		code == .networkError
	{
		return true
	}

	if let underlyingError = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
		return isFirebaseNetworkError(underlyingError)
	}

	return false
}

internal func runFirebaseRequest<T: Sendable>(
	timeout: Duration = CloudRequestDefaults.requestTimeout,
	operation: @escaping @Sendable () async throws -> T
) async throws -> T {
	try FirebaseNetworkReachabilityMonitor.shared.ensureOnline()
	do {
		return try await withCloudRequestTimeout(timeout) {
			try await operation()
		}
	} catch {
		if isFirebaseNetworkError(error) {
			throw AuthError.networkUnavailable
		}
		throw error
	}
}
