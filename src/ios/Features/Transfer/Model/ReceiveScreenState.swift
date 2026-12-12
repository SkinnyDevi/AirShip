public enum ReceiveScreenState: Equatable {
	case waiting
	case packageReceived(items: [ReceivedPackageItem])
	case downloading
	case completed
}
