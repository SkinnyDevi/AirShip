import Foundation

public enum AppLifecyclePhase: Equatable, Sendable {
	case active
	case inactive
	case background
}

private func defaultStopsTransportOnBackground() -> Bool {
	#if os(iOS)
		return true
	#else
		return false
	#endif
}

public struct AppLifecycleCoordinator: Sendable {
	private let networkTransportPort: any NetworkTransportPort
	private let authSessionValidator: (any AuthSessionValidating)?
	private let stopsTransportOnBackground: Bool

	public init(
		networkTransportPort: any NetworkTransportPort,
		authSessionValidator: (any AuthSessionValidating)? = nil,
		stopsTransportOnBackground: Bool? = nil
	) {
		self.networkTransportPort = networkTransportPort
		self.authSessionValidator = authSessionValidator
		self.stopsTransportOnBackground =
			stopsTransportOnBackground ?? defaultStopsTransportOnBackground()
	}

	public func start() async {
		try? await networkTransportPort.start()
		_ = await authSessionValidator?.validateCurrentSession()
	}

	public func handlePhaseChange(_ phase: AppLifecyclePhase) async {
		switch phase {
		case .background:
			guard stopsTransportOnBackground else { return }
			try? await networkTransportPort.stop()
		case .active:
			try? await networkTransportPort.handleAppForegrounded()
			_ = await authSessionValidator?.validateCurrentSession()
		case .inactive:
			return
		}
	}
}
