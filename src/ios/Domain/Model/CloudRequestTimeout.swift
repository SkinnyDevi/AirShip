import Foundation

public enum CloudRequestDefaults {
	public static let requestTimeout: Duration = .seconds(8)
}

private final class TimeoutContinuationBox<T: Sendable>: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<T, Error>?
	private var pendingResult: Result<T, Error>?
	private var isCompleted = false
	private var operationTask: Task<Void, Never>?
	private var timeoutTask: Task<Void, Never>?

	func attachTasks(operation: Task<Void, Never>, timeout: Task<Void, Never>) {
		let shouldCancelImmediately = lock.withLock { () -> Bool in
			if isCompleted {
				return true
			}
			self.operationTask = operation
			self.timeoutTask = timeout
			return false
		}
		if shouldCancelImmediately {
			operation.cancel()
			timeout.cancel()
		}
	}

	func setContinuation(_ continuation: CheckedContinuation<T, Error>) {
		let pendingToResume = lock.withLock { () -> Result<T, Error>? in
			if let pending = pendingResult {
				pendingResult = nil
				return pending
			}
			self.continuation = continuation
			return nil
		}
		if let pendingToResume {
			continuation.resume(with: pendingToResume)
		}
	}

	func complete(with result: Result<T, Error>) {
		let action = lock.withLock {
			() -> (
				continuation: CheckedContinuation<T, Error>?,
				operationTask: Task<Void, Never>?,
				timeoutTask: Task<Void, Never>?
			)? in
			guard !isCompleted else { return nil }
			isCompleted = true
			let activeContinuation = continuation
			continuation = nil
			if activeContinuation == nil {
				pendingResult = result
			}
			let opTask = operationTask
			operationTask = nil
			let toTask = timeoutTask
			timeoutTask = nil
			return (activeContinuation, opTask, toTask)
		}

		guard let action else { return }
		action.operationTask?.cancel()
		action.timeoutTask?.cancel()
		action.continuation?.resume(with: result)
	}
}

public func withCloudRequestTimeout<T: Sendable>(
	_ timeout: Duration = CloudRequestDefaults.requestTimeout,
	timeoutError: @escaping @Sendable () -> Error = { AuthError.networkUnavailable },
	operation: @escaping @Sendable () async throws -> T
) async throws -> T {
	try Task.checkCancellation()
	let box = TimeoutContinuationBox<T>()

	return try await withTaskCancellationHandler {
		try await withCheckedThrowingContinuation { continuation in
			box.setContinuation(continuation)

			let operationTask = Task {
				let result: Result<T, Error>
				do {
					result = .success(try await operation())
				} catch {
					result = .failure(error)
				}
				box.complete(with: result)
			}

			let timeoutTask = Task {
				do {
					try await Task.sleep(for: timeout)
				} catch {
					return
				}
				guard !Task.isCancelled else { return }
				box.complete(with: .failure(timeoutError()))
			}

			box.attachTasks(operation: operationTask, timeout: timeoutTask)
		}
	} onCancel: {
		box.complete(with: .failure(CancellationError()))
	}
}
