import Foundation
import XCTest

@testable import AirShipDomain

private final class ContinuationHolder: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<String, Never>?

	func store(_ continuation: CheckedContinuation<String, Never>) {
		lock.withLock {
			self.continuation = continuation
		}
	}

	func resumeIfNeeded() {
		let pending = lock.withLock { () -> CheckedContinuation<String, Never>? in
			let current = continuation
			continuation = nil
			return current
		}
		pending?.resume(returning: "cleanup")
	}
}

final class CloudRequestTimeoutTests: XCTestCase {
	func testWithCloudRequestTimeoutReturnsResultWhenOperationCompletesInTime() async throws {
		let value = try await withCloudRequestTimeout(.seconds(1)) {
			"completed"
		}
		XCTAssertEqual(value, "completed")
	}

	func testWithCloudRequestTimeoutThrowsNetworkUnavailablePromptlyWhenOperationHangs() async {
		let holder = ContinuationHolder()
		addTeardownBlock {
			holder.resumeIfNeeded()
		}

		let start = ContinuousClock.now
		do {
			_ = try await withCloudRequestTimeout(.milliseconds(50)) {
				await withCheckedContinuation { continuation in
					holder.store(continuation)
				}
			}
			XCTFail("Expected AuthError.networkUnavailable to be thrown")
		} catch let error as AuthError {
			XCTAssertEqual(error, .networkUnavailable)
		} catch {
			XCTFail("Unexpected error: \(error)")
		}

		let elapsed = ContinuousClock.now - start
		XCTAssertLessThan(elapsed, .seconds(1))
	}

	func testWithCloudRequestTimeoutPropagatesNonTimeoutErrors() async {
		do {
			_ = try await withCloudRequestTimeout(.seconds(1)) { () -> String in
				throw AuthError.invalidCredentials
			}
			XCTFail("Expected AuthError.invalidCredentials to be thrown")
		} catch let error as AuthError {
			XCTAssertEqual(error, .invalidCredentials)
		} catch {
			XCTFail("Unexpected error: \(error)")
		}
	}
}
