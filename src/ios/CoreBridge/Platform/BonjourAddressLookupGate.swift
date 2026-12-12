import AirShipDomain
import Foundation
import dnssd

internal final class AddressLookupGate: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<String, Error>?
	private var serviceRef: DNSServiceRef?
	private var fallbackIpv6: String?
	private var isCompleted = false

	func attach(continuation: CheckedContinuation<String, Error>, serviceRef: DNSServiceRef) {
		let shouldDeallocate = lock.withLock { () -> Bool in
			if isCompleted {
				return true
			}

			self.continuation = continuation
			self.serviceRef = serviceRef
			return false
		}

		if shouldDeallocate {
			DNSServiceRefDeallocate(serviceRef)
		}
	}

	func recordCandidateAddress(_ address: String, isIpv4: Bool, moreComing: Bool) {
		if isIpv4 {
			finish(with: .success(address))
			return
		}

		lock.withLock {
			if fallbackIpv6 == nil {
				fallbackIpv6 = address
			}
		}

		if !moreComing {
			finishWithFallbackOrError()
		}
	}

	func finishWithFallbackOrError() {
		let candidate = lock.withLock { fallbackIpv6 }
		if let candidate {
			finish(with: .success(candidate))
			return
		}

		finish(with: .failure(CoreBridgeError.networkUnavailable))
	}

	func finish(with result: Result<String, Error>) {
		let (pendingContinuation, pendingRef) = lock.withLock {
			() -> (CheckedContinuation<String, Error>?, DNSServiceRef?) in
			guard !isCompleted else { return (nil, nil) }
			isCompleted = true
			let cont = continuation
			let ref = serviceRef
			continuation = nil
			serviceRef = nil
			return (cont, ref)
		}

		if let pendingRef {
			DNSServiceRefDeallocate(pendingRef)
		}

		if let pendingContinuation {
			pendingContinuation.resume(with: result)
		}
	}
}
