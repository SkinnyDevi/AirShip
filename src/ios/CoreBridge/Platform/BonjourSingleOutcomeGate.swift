import Foundation
import dnssd

internal final class SingleOutcomeGate<Value: Sendable>: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<Value, Error>?
	private var serviceRef: DNSServiceRef?
	private var isCompleted = false

	func attach(continuation: CheckedContinuation<Value, Error>, serviceRef: DNSServiceRef) {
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

	func finish(with result: Result<Value, Error>) {
		let (pendingContinuation, pendingRef) = lock.withLock {
			() -> (CheckedContinuation<Value, Error>?, DNSServiceRef?) in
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
