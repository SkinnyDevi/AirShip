import AirShipDomain
import AirShipCoreBindings
import Foundation

public func mapFfiError(_ error: Error) -> CoreBridgeError {
	guard let ffiError = error as? FfiAirShipError else {
		return .transferFailed(error.localizedDescription)
	}

	switch ffiError {
	case .InitializationFailed(let message):
		return .initializationFailed(message)
	case .PeerNotFound(let peerIdentifier):
		return .peerNotFound(peerIdentifier)
	case .TransferRejected(let reason):
		return .transferRejected(reason)
	case .NetworkUnavailable:
		return .networkUnavailable
	case .TransferFailed(let message):
		return .transferFailed(message)
	case .TransferCancelled:
		return .transferCancelled
	case .ChecksumMismatch(let itemName):
		return .checksumMismatch(itemName)
	case .EmptyPayload:
		return .emptyPayload
	case .InvalidPayload(let message):
		return .invalidPayload(message)
	}
}

public func mapFfiIdentity(_ identity: FfiLocalIdentity) -> LocalDeviceIdentity {
	return LocalDeviceIdentity(
		userNameId: identity.userNameId,
		displayAlias: identity.displayAlias,
		fingerprintHex: identity.fingerprintHex,
		publicKeyBytes: identity.publicKeyBytes,
		avatarEmoji: resolvedPeerAvatarEmoji(identity.avatarEmoji),
		deviceName: resolvedPeerDeviceName(identity.deviceName)
	)
}

public func mapFfiPeer(_ peer: FfiPeerInfo) -> PeerBridgeModel {
	return PeerBridgeModel(
		id: peer.peerIdentifier,
		displayAlias: peer.displayAlias,
		fingerprintHex: peer.fingerprintHex,
		isTrusted: peer.isTrusted,
		avatarEmoji: resolvedPeerAvatarEmoji(peer.avatarEmoji),
		deviceName: resolvedPeerDeviceName(peer.deviceName),
		isSaved: true
	)
}

public func mapOutgoingTransferItem(_ item: OutgoingTransferItem) -> FfiOutgoingTransferItem {
	let payloadSource: FfiOutgoingPayloadSource
	switch item.payloadSource {
	case .fileURL(let fileURL):
		payloadSource = .filePath(path: fileURL.path)
	case .textContent(let text):
		payloadSource = .textContent(text: text)
	}

	return FfiOutgoingTransferItem(
		id: item.id,
		name: item.name,
		byteSize: UInt64(max(0, item.byteSize)),
		mimeType: item.mimeType,
		isTextSnippet: item.isTextSnippet,
		payloadSource: payloadSource
	)
}

public func mapFfiProgressPhase(_ phase: FfiTransferProgressPhase) -> TransferProgressUpdate {
	switch phase {
	case .connecting:
		return TransferProgressUpdate(phase: .connecting)
	case .awaitingApproval:
		return TransferProgressUpdate(phase: .awaitingApproval)
	case .transferring(let completedBytes, let totalBytes):
		return TransferProgressUpdate(
			phase: .transferring(
				completedBytes: Int64(clamping: completedBytes),
				totalBytes: Int64(clamping: totalBytes)
			)
		)
	case .completed:
		return TransferProgressUpdate(phase: .completed)
	case .failed(let message):
		return TransferProgressUpdate(phase: .failed(message))
	}
}

public func mapFfiIncomingEvent(_ event: FfiIncomingPackageEvent) -> IncomingPackageEvent {
	switch event {
	case .offerReceived(let offer):
		let mappedItems = offer.items.map { item in
			IncomingPackageItemBridgeModel(
				id: item.id,
				name: item.name,
				byteSize: Int64(clamping: item.byteSize),
				mimeType: item.mimeType,
				isTextSnippet: item.isTextSnippet,
				sha256Hex: item.sha256Hex
			)
		}
		return .offerReceived(
			IncomingPackageOffer(
				id: offer.packageId,
				senderIdentifier: offer.senderIdentifier,
				senderAlias: offer.senderAlias,
				senderFingerprintHex: offer.senderFingerprintHex,
				items: mappedItems
			)
		)
	case .cancelledBySender(let packageId, let senderAlias):
		return .cancelledBySender(packageId: packageId, senderAlias: senderAlias)
	}
}

public func mapFfiDownloadedResult(_ result: FfiDownloadedItemResult) -> DownloadedItemResult {
	let savedURL = result.savedFilePath.map { URL(fileURLWithPath: $0) }
	return DownloadedItemResult(
		itemId: result.itemId,
		savedFileURL: savedURL,
		textContent: result.textContent
	)
}
