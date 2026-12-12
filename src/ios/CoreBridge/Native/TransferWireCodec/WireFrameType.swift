public enum WireFrameType: UInt8, Equatable, Sendable {
	case manifestOffer = 0x01
	case manifestPending = 0x02
	case requestItems = 0x03
	case itemHeader = 0x04
	case itemChunk = 0x05
	case itemComplete = 0x06
	case transferComplete = 0x07
	case transferRejected = 0x08
	case transferError = 0x09
}
