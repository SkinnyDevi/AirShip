import Foundation
import Network

// -----------------------------------------------------------------------------
// 1. Constants & Primitive Types
// -----------------------------------------------------------------------------

public enum NetworkErrorCodeConstants {
	public static let dnsDefunctConnection: Int32 = -65569
	public static let dnsPolicyDenied: Int32 = -65570
}

public struct NetworkRecoveryPolicy: Equatable, Sendable {
	public let initialDelayNanoseconds: UInt64
	public let maximumDelayNanoseconds: UInt64
	public let maxConsecutiveAttempts: Int

	public static let standard = NetworkRecoveryPolicy(
		initialDelayNanoseconds: 500_000_000,
		maximumDelayNanoseconds: 15_000_000_000,
		maxConsecutiveAttempts: 5
	)

	public init(
		initialDelayNanoseconds: UInt64,
		maximumDelayNanoseconds: UInt64,
		maxConsecutiveAttempts: Int
	) {
		self.initialDelayNanoseconds = initialDelayNanoseconds
		self.maximumDelayNanoseconds = maximumDelayNanoseconds
		self.maxConsecutiveAttempts = maxConsecutiveAttempts
	}
}

public enum NetworkInterfaceState: Equatable, Sendable {
	case starting
	case active
	case waitingForPermission
	case reconnecting(attempt: Int)
	case failed(reason: String, isRecoverable: Bool)
	case stopped

	public var statusDescription: String {
		switch self {
		case .starting:
			return "Starting Local Network..."
		case .active:
			return "Wi-Fi LAN Active"
		case .waitingForPermission:
			return "Waiting for Local Network Permission"
		case .reconnecting(let attempt):
			return "Reconnecting Local Network (Attempt \(attempt))..."
		case .failed(let reason, _):
			return "Listener Error: \(reason)"
		case .stopped:
			return "Stopped"
		}
	}

	public var isHealthy: Bool {
		return self == .active
	}

	public var isRecoverableFailure: Bool {
		guard case .failed(_, let isRecoverable) = self else {
			return false
		}
		return isRecoverable
	}

	public var requiresRestartOnResume: Bool {
		switch self {
		case .failed, .stopped:
			return true
		case .starting, .active, .waitingForPermission, .reconnecting:
			return false
		}
	}
}

public enum NetworkPathEvent: Equatable, Sendable {
	case becameAvailable
	case becameUnavailable
	case interfacesChanged
}

internal final class SessionTokenGate: @unchecked Sendable {
	private let lock = NSLock()
	private var currentToken: UUID?

	func activateNewSession() -> UUID {
		let nextToken = UUID()
		lock.withLock { currentToken = nextToken }
		return nextToken
	}

	func invalidate() {
		lock.withLock { currentToken = nil }
	}

	func isCurrent(_ candidateToken: UUID) -> Bool {
		return lock.withLock { currentToken == candidateToken }
	}
}

// -----------------------------------------------------------------------------
// 2. Pure Helper Functions
// -----------------------------------------------------------------------------

public func isDefunctConnectionError(_ networkError: NWError) -> Bool {
	guard case .dns(let dnsCode) = networkError else {
		return false
	}
	return Int32(dnsCode) == NetworkErrorCodeConstants.dnsDefunctConnection
}

public func isPolicyDeniedError(_ networkError: NWError) -> Bool {
	guard case .dns(let dnsCode) = networkError else {
		return false
	}
	return Int32(dnsCode) == NetworkErrorCodeConstants.dnsPolicyDenied
}

public func classifyListenerFailure(_ networkError: NWError) -> NetworkInterfaceState {
	if isPolicyDeniedError(networkError) {
		return .failed(reason: "Local Network permission denied", isRecoverable: false)
	}
	return .failed(reason: networkError.localizedDescription, isRecoverable: true)
}

public func classifyListenerWaiting(_ waitError: NWError) -> NetworkInterfaceState {
	if isDefunctConnectionError(waitError) {
		return classifyListenerFailure(waitError)
	}
	return .waitingForPermission
}

public func classifyListenerState(_ state: NWListener.State) -> NetworkInterfaceState {
	switch state {
	case .ready:
		return .active
	case .waiting(let waitError):
		return classifyListenerWaiting(waitError)
	case .failed(let networkError):
		return classifyListenerFailure(networkError)
	case .cancelled:
		return .stopped
	default:
		return .starting
	}
}

public func classifyBrowserFailure(_ state: NWBrowser.State) -> NetworkInterfaceState? {
	switch state {
	case .failed(let networkError):
		return classifyListenerFailure(networkError)
	case .waiting(let waitError):
		guard isDefunctConnectionError(waitError) else {
			return nil
		}
		return classifyListenerFailure(waitError)
	default:
		return nil
	}
}

public func computeRecoveryBackoffNanoseconds(
	attempt: Int,
	policy: NetworkRecoveryPolicy
) -> UInt64 {
	let maximumDelay = policy.maximumDelayNanoseconds
	let clampedInitial = min(policy.initialDelayNanoseconds, maximumDelay)
	guard attempt > 1 else {
		return clampedInitial
	}
	let exponent = min(attempt - 1, 20)
	let multiplier = UInt64(1) << exponent
	let (scaledDelay, didOverflow) = clampedInitial.multipliedReportingOverflow(by: multiplier)
	if didOverflow {
		return maximumDelay
	}
	return min(scaledDelay, maximumDelay)
}

// -----------------------------------------------------------------------------
// 3. Protocols (DIP)
// -----------------------------------------------------------------------------

public protocol NetworkPathMonitoring: Sendable {
	func startMonitoring(onEvent: @escaping @Sendable (NetworkPathEvent) -> Void) async
	func stopMonitoring() async
}

public protocol RecoveryDelayScheduling: Sendable {
	func sleep(nanoseconds: UInt64) async throws
}

// -----------------------------------------------------------------------------
// 4. Concrete Path Monitor & Recovery Worker
// -----------------------------------------------------------------------------

public struct LiveRecoveryDelayScheduler: RecoveryDelayScheduling {
	public init() {}

	public func sleep(nanoseconds: UInt64) async throws {
		try await Task.sleep(nanoseconds: nanoseconds)
	}
}

public actor LiveNetworkPathMonitor: NetworkPathMonitoring {
	private let monitorQueue = DispatchQueue(label: "com.skdvcsm.airship.network.path")
	private let sessionGate = SessionTokenGate()
	private var activeMonitor: NWPathMonitor?
	private var previousWasSatisfied: Bool?
	private var previousInterfaceNames: Set<String> = []

	public init() {}

	public func startMonitoring(onEvent: @escaping @Sendable (NetworkPathEvent) -> Void) async {
		await stopMonitoring()
		let sessionToken = sessionGate.activateNewSession()
		let monitor = NWPathMonitor()
		attachPathHandler(to: monitor, sessionToken: sessionToken, onEvent: onEvent)
		activeMonitor = monitor
		monitor.start(queue: monitorQueue)
	}

	public func stopMonitoring() async {
		sessionGate.invalidate()
		if let monitor = activeMonitor {
			activeMonitor = nil
			monitor.pathUpdateHandler = nil
			monitor.cancel()
		}
		previousWasSatisfied = nil
		previousInterfaceNames = []
	}

	private func attachPathHandler(
		to monitor: NWPathMonitor,
		sessionToken: UUID,
		onEvent: @escaping @Sendable (NetworkPathEvent) -> Void
	) {
		monitor.pathUpdateHandler = { [weak self, sessionGate] updatedPath in
			guard sessionGate.isCurrent(sessionToken) else { return }
			let isSatisfied = updatedPath.status == .satisfied
			let interfaceNames = Set(updatedPath.availableInterfaces.map(\.name))
			Task {
				await self?.evaluatePathTransition(
					isSatisfied: isSatisfied,
					interfaceNames: interfaceNames,
					sessionToken: sessionToken,
					onEvent: onEvent
				)
			}
		}
	}

	private func evaluatePathTransition(
		isSatisfied: Bool,
		interfaceNames: Set<String>,
		sessionToken: UUID,
		onEvent: @escaping @Sendable (NetworkPathEvent) -> Void
	) {
		guard sessionGate.isCurrent(sessionToken) else { return }
		guard let wasSatisfied = previousWasSatisfied else {
			previousWasSatisfied = isSatisfied
			previousInterfaceNames = interfaceNames
			return
		}
		let priorInterfaces = previousInterfaceNames
		previousWasSatisfied = isSatisfied
		previousInterfaceNames = interfaceNames
		emitTransitionIfChanged(
			wasSatisfied: wasSatisfied,
			isSatisfied: isSatisfied,
			priorInterfaces: priorInterfaces,
			currentInterfaces: interfaceNames,
			onEvent: onEvent
		)
	}

	private func emitTransitionIfChanged(
		wasSatisfied: Bool,
		isSatisfied: Bool,
		priorInterfaces: Set<String>,
		currentInterfaces: Set<String>,
		onEvent: @escaping @Sendable (NetworkPathEvent) -> Void
	) {
		if !wasSatisfied && isSatisfied {
			onEvent(.becameAvailable)
			return
		}
		if wasSatisfied && !isSatisfied {
			onEvent(.becameUnavailable)
			return
		}
		if wasSatisfied && isSatisfied && currentInterfaces != priorInterfaces {
			onEvent(.interfacesChanged)
		}
	}
}

public actor NetworkInterfaceRecoveryWorker {
	private let policy: NetworkRecoveryPolicy
	private let pathMonitor: any NetworkPathMonitoring
	private let delayScheduler: any RecoveryDelayScheduling

	private var isMonitoring = false
	private var isNetworkPathAvailable = true
	private var latestInterfaceState: NetworkInterfaceState = .stopped
	private var consecutiveAttemptCount = 0
	private var pendingRecoveryTask: Task<Void, Never>?
	private var recoveryAction: (@Sendable (Int) async throws -> Void)?

	public init(
		policy: NetworkRecoveryPolicy = .standard,
		pathMonitor: any NetworkPathMonitoring = LiveNetworkPathMonitor(),
		delayScheduler: any RecoveryDelayScheduling = LiveRecoveryDelayScheduler()
	) {
		self.policy = policy
		self.pathMonitor = pathMonitor
		self.delayScheduler = delayScheduler
	}

	public func startMonitoring(
		onRecoveryAttempt: @escaping @Sendable (Int) async throws -> Void
	) async {
		recoveryAction = onRecoveryAttempt
		isMonitoring = true
		isNetworkPathAvailable = true
		await pathMonitor.startMonitoring { [weak self] pathEvent in
			Task { await self?.handlePathEvent(pathEvent) }
		}
	}

	public func stopMonitoring() async {
		isMonitoring = false
		resetBackoffAndCancelPending()
		recoveryAction = nil
		await pathMonitor.stopMonitoring()
	}

	public func resetBackoffAndCancelPending() {
		pendingRecoveryTask?.cancel()
		pendingRecoveryTask = nil
		consecutiveAttemptCount = 0
	}

	public func handleInterfaceStateChange(_ updatedState: NetworkInterfaceState) {
		latestInterfaceState = updatedState
		if updatedState == .active || updatedState == .stopped {
			resetBackoffAndCancelPending()
			return
		}
		guard isMonitoring && isNetworkPathAvailable && updatedState.isRecoverableFailure else {
			return
		}
		scheduleNextRecoveryIfNeeded()
	}

	private func handlePathEvent(_ pathEvent: NetworkPathEvent) {
		switch pathEvent {
		case .becameUnavailable:
			isNetworkPathAvailable = false
			pendingRecoveryTask?.cancel()
			pendingRecoveryTask = nil
		case .becameAvailable:
			isNetworkPathAvailable = true
			triggerPathRestorationRecoveryIfNeeded()
		case .interfacesChanged:
			guard isMonitoring && latestInterfaceState.isRecoverableFailure else { return }
			resetBackoffAndCancelPending()
			scheduleNextRecoveryIfNeeded()
		}
	}

	private func triggerPathRestorationRecoveryIfNeeded() {
		guard isMonitoring && !latestInterfaceState.isHealthy && latestInterfaceState != .stopped else {
			return
		}
		resetBackoffAndCancelPending()
		scheduleNextRecoveryIfNeeded()
	}

	private func scheduleNextRecoveryIfNeeded() {
		guard pendingRecoveryTask == nil else { return }
		guard consecutiveAttemptCount < policy.maxConsecutiveAttempts else { return }
		guard let action = recoveryAction else { return }

		consecutiveAttemptCount += 1
		let attemptNumber = consecutiveAttemptCount
		let delayNanoseconds = computeRecoveryBackoffNanoseconds(
			attempt: attemptNumber,
			policy: policy
		)
		pendingRecoveryTask = Task { [weak self] in
			await self?.executeScheduledAttempt(
				attemptNumber: attemptNumber,
				delayNanoseconds: delayNanoseconds,
				action: action
			)
		}
	}

	private func executeScheduledAttempt(
		attemptNumber: Int,
		delayNanoseconds: UInt64,
		action: @escaping @Sendable (Int) async throws -> Void
	) async {
		do {
			try await delayScheduler.sleep(nanoseconds: delayNanoseconds)
		} catch {
			pendingRecoveryTask = nil
			return
		}
		guard !Task.isCancelled && isMonitoring else {
			pendingRecoveryTask = nil
			return
		}
		pendingRecoveryTask = nil
		do {
			try await action(attemptNumber)
		} catch {
			handleRecoveryActionFailure()
		}
	}

	private func handleRecoveryActionFailure() {
		guard isMonitoring && isNetworkPathAvailable else { return }
		scheduleNextRecoveryIfNeeded()
	}
}
