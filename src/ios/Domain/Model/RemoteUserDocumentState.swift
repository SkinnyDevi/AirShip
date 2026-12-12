public enum RemoteUserDocumentState: Equatable, Sendable {
	case exists
	case missingFromServer
	case accessDenied
}
