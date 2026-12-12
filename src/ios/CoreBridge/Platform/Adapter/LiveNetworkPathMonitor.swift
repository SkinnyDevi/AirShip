import Foundation
import Network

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
