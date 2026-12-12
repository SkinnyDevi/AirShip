import AirShipDomain
import AirShipCoreBridge
import Foundation
import Network

/// Protocol defining the interface for a Bonjour peer advertiser, which is responsible for
/// advertising the local device identity over Bonjour and handling incoming connections.
public protocol PeerAdvertiserProtocol: Sendable {
	/// Starts advertising the local device identity over Bonjour, and listens for incoming connections.
	/// The provided callbacks are invoked on the main actor.
	func startAdvertising(
		identity: LocalDeviceIdentity,
		onIncomingChannel: @escaping @Sendable (any FramedByteChannel) -> Void,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws
	func stopAdvertising() async
	func currentListeningPort() async -> UInt16?
}

private func buildTxtRecord(for identity: LocalDeviceIdentity) -> NWTXTRecord {
	var txtRecord = NWTXTRecord()
	txtRecord[TransferProtocolConstants.txtPeerIdKey] = identity.userNameId
	txtRecord[TransferProtocolConstants.txtAliasKey] = identity.displayAlias
	txtRecord[TransferProtocolConstants.txtAvatarEmojiKey] = identity.avatarEmoji
	txtRecord[TransferProtocolConstants.txtFingerprintKey] = identity.fingerprintHex
	txtRecord[TransferProtocolConstants.txtVersionKey] = TransferProtocolConstants.protocolVersion
	return txtRecord
}

public actor BonjourPeerAdvertiser: PeerAdvertiserProtocol {
	private let listenerQueue = DispatchQueue(label: "com.skdvcsm.airship.bonjour.listener")
	private let sessionGate = SessionTokenGate()
	private var activeListener: NWListener?

	public init() {}

	public func startAdvertising(
		identity: LocalDeviceIdentity,
		onIncomingChannel: @escaping @Sendable (any FramedByteChannel) -> Void,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws {
		await stopAdvertising()
		let sessionToken = sessionGate.activateNewSession()

		let listener = try NWListener(using: makeAirShipTcpParameters())
		let txtRecord = buildTxtRecord(for: identity)
		listener.service = NWListener.Service(
			name: identity.userNameId,
			type: TransferProtocolConstants.bonjourServiceType,
			domain: nil,
			txtRecord: txtRecord
		)
		configureHandlers(
			on: listener,
			sessionToken: sessionToken,
			onIncomingChannel: onIncomingChannel,
			onStateChange: onStateChange
		)
		activeListener = listener
		listener.start(queue: listenerQueue)
	}

	public func stopAdvertising() async {
		sessionGate.invalidate()
		guard let listener = activeListener else { return }
		activeListener = nil
		listener.stateUpdateHandler = nil
		listener.newConnectionHandler = nil
		listener.cancel()
	}

	public func currentListeningPort() async -> UInt16? {
		return activeListener?.port?.rawValue
	}

	private func configureHandlers(
		on listener: NWListener,
		sessionToken: UUID,
		onIncomingChannel: @escaping @Sendable (any FramedByteChannel) -> Void,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) {
		listener.stateUpdateHandler = { [sessionGate] newState in
			guard sessionGate.isCurrent(sessionToken) else { return }
			onStateChange(classifyListenerState(newState))
		}
		listener.newConnectionHandler = { incomingConnection in
			Task {
				let channel = NetworkFramedChannel(
					connection: incomingConnection,
					queueLabel: "com.skdvcsm.airship.inbound.\(UUID().uuidString)"
				)
				do {
					try await channel.connectAndAwaitReady()
					onIncomingChannel(channel)
				} catch {
					await channel.close()
				}
			}
		}
	}
}
