public enum NetworkPathEvent: Equatable, Sendable {
	case becameAvailable
	case becameUnavailable
	case interfacesChanged
}
