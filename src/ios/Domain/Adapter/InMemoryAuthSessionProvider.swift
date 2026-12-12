import Foundation

public final class InMemoryAuthSessionProvider: AuthSessionProviding, @unchecked Sendable {
	private let lock = NSLock()
	private var sessionState: AuthSessionState
	private var continuations: [UUID: AsyncStream<AuthSessionState>.Continuation] = [:]

	public init(initialSession: AuthSessionState = .signedOut) {
		self.sessionState = initialSession
	}

	public func currentSession() -> AuthSessionState {
		lock.withLock { sessionState }
	}

	public func observeSession() -> AsyncStream<AuthSessionState> {
		let subscriptionId = UUID()
		let current = lock.withLock { sessionState }
		return AsyncStream { continuation in
			self.registerContinuation(id: subscriptionId, continuation: continuation)
			continuation.yield(current)
			continuation.onTermination = { [weak self] _ in
				self?.removeContinuation(id: subscriptionId)
			}
		}
	}

	public func updateSession(_ updatedSession: AuthSessionState) {
		let activeContinuations = lock.withLock {
			sessionState = updatedSession
			return Array(continuations.values)
		}
		for continuation in activeContinuations {
			continuation.yield(updatedSession)
		}
	}

	private func registerContinuation(
		id: UUID,
		continuation: AsyncStream<AuthSessionState>.Continuation
	) {
		lock.withLock {
			continuations[id] = continuation
		}
	}

	private func removeContinuation(id: UUID) {
		_ = lock.withLock {
			continuations.removeValue(forKey: id)
		}
	}
}
