import Foundation

private func isPeerMatchingIncomingOffer(_ peer: Peer, offer: IncomingPackageOffer) -> Bool {
	guard peer.isTrusted else { return false }
	let offerFingerprint = offer.senderFingerprintHex.trimmingCharacters(in: .whitespacesAndNewlines)
	let peerFingerprint = peer.fingerprintHex.trimmingCharacters(in: .whitespacesAndNewlines)
	if !offerFingerprint.isEmpty, !peerFingerprint.isEmpty {
		return offerFingerprint.caseInsensitiveCompare(peerFingerprint) == .orderedSame
	}

	guard offerFingerprint.isEmpty else { return false }
	return peer.id == offer.senderIdentifier
}

public enum IncomingPackageDecision: Equatable, Sendable {
	case autoDownload
	case requireManualApproval
}

public struct EvaluateIncomingPackageUseCase: Sendable {
	private let authSessionProvider: any AuthSessionProviding
	private let peerDirectoryPort: any PeerDirectoryPort
	private let ownAccountDeviceProvider: (any OwnAccountDeviceProviding)?

	public init(
		authSessionProvider: any AuthSessionProviding,
		peerDirectoryPort: any PeerDirectoryPort,
		ownAccountDeviceProvider: (any OwnAccountDeviceProviding)? = nil
	) {
		self.authSessionProvider = authSessionProvider
		self.peerDirectoryPort = peerDirectoryPort
		self.ownAccountDeviceProvider = ownAccountDeviceProvider
	}

	public func evaluate(
		offer: IncomingPackageOffer,
		fallbackPeers: [Peer] = []
	) async -> IncomingPackageDecision {
		guard authSessionProvider.currentSession().isAuthenticated else {
			return .requireManualApproval
		}

		let peers = (try? await peerDirectoryPort.listPeers()) ?? fallbackPeers
		let isTrusted = peers.contains { isPeerMatchingIncomingOffer($0, offer: offer) }
		return isTrusted ? .autoDownload : .requireManualApproval
	}
}
