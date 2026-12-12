import AirShipDomain
import Foundation
import dnssd

public protocol BonjourPortAdvertising: Sendable {
	func startAdvertising(
		identity: LocalDeviceIdentity,
		port: UInt16,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws
	func stopAdvertising() async
	func currentAdvertisedPort() async -> UInt16?
}

private struct SendableDnsServiceRef: @unchecked Sendable {
	let ref: DNSServiceRef
}

private final class RegisterCallbackBox: @unchecked Sendable {
	private let onStateChange: @Sendable (NetworkInterfaceState) -> Void

	init(onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void) {
		self.onStateChange = onStateChange
	}

	func handleRegistration(errorCode: DNSServiceErrorType) {
		onStateChange(classifyDnsRegistrationError(errorCode))
	}
}

private func classifyDnsRegistrationError(_ errorCode: DNSServiceErrorType) -> NetworkInterfaceState
{
	if errorCode == kDNSServiceErr_NoError {
		return .active
	}

	if errorCode == kDNSServiceErr_PolicyDenied {
		return .failed(reason: "Local Network permission denied", isRecoverable: false)
	}

	return .failed(reason: "Bonjour registration failed (\(errorCode))", isRecoverable: true)
}

internal func truncatedUtf8Prefix(_ rawValue: String, maxBytes: Int) -> String {
	guard rawValue.utf8.count > maxBytes else {
		return rawValue
	}

	var endIndex = rawValue.startIndex
	var byteCount = 0
	for character in rawValue {
		let charBytes = String(character).utf8.count
		guard byteCount + charBytes <= maxBytes else { break }
		byteCount += charBytes
		endIndex = rawValue.index(after: endIndex)
	}

	return String(rawValue[..<endIndex])
}

internal func buildEncodedTxtRecord(for identity: LocalDeviceIdentity) -> Data {
	var txtRecord = TXTRecordRef()
	TXTRecordCreate(&txtRecord, 0, nil)
	defer { TXTRecordDeallocate(&txtRecord) }

	let deviceNameValue = truncatedUtf8Prefix(
		identity.deviceName,
		maxBytes: TransferProtocolConstants.maxTxtDeviceNameUtf8Bytes
	)
	let entries: [(String, String)] = [
		(TransferProtocolConstants.txtPeerIdKey, identity.userNameId),
		(TransferProtocolConstants.txtAliasKey, identity.displayAlias),
		(TransferProtocolConstants.txtAvatarEmojiKey, identity.avatarEmoji),
		(TransferProtocolConstants.txtDeviceNameKey, deviceNameValue),
		(TransferProtocolConstants.txtFingerprintKey, identity.fingerprintHex),
		(TransferProtocolConstants.txtVersionKey, TransferProtocolConstants.protocolVersion),
	]
	for (key, value) in entries {
		appendTxtValue(key: key, value: value, into: &txtRecord)
	}

	let length = Int(TXTRecordGetLength(&txtRecord))
	guard length > 0, let bytesPointer = TXTRecordGetBytesPtr(&txtRecord) else {
		return Data()
	}

	return Data(bytes: bytesPointer, count: length)
}

private func appendTxtValue(key: String, value: String, into txtRecord: inout TXTRecordRef) {
	let rawBytes = Array(value.utf8.prefix(255))
	rawBytes.withUnsafeBytes { buffer in
		_ = TXTRecordSetValue(&txtRecord, key, UInt8(buffer.count), buffer.baseAddress)
	}
}

private let registerServiceCallback: DNSServiceRegisterReply = {
	_, _, errorCode, _, _, _, context in
	guard let context else { return }
	let callbackBox = Unmanaged<RegisterCallbackBox>.fromOpaque(context).takeUnretainedValue()
	callbackBox.handleRegistration(errorCode: errorCode)
}

public actor BonjourPortAdvertiser: BonjourPortAdvertising {
	private let advertiserQueue = DispatchQueue(label: "com.skdvcsm.airship.bonjour.port.advertiser")
	private var activeServiceRef: DNSServiceRef?
	private var activeCallbackBox: RegisterCallbackBox?
	private var advertisedPort: UInt16?

	public init() {}

	public func startAdvertising(
		identity: LocalDeviceIdentity,
		port: UInt16,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws {
		await stopAdvertising()
		let txtData = buildEncodedTxtRecord(for: identity)
		let callbackBox = RegisterCallbackBox(onStateChange: onStateChange)
		let serviceRef = try registerDnsService(
			identity: identity,
			port: port,
			txtData: txtData,
			callbackBox: callbackBox
		)

		let queueStatus = DNSServiceSetDispatchQueue(serviceRef, advertiserQueue)
		guard queueStatus == kDNSServiceErr_NoError else {
			DNSServiceRefDeallocate(serviceRef)
			throw CoreBridgeError.networkUnavailable
		}

		activeServiceRef = serviceRef
		activeCallbackBox = callbackBox
		advertisedPort = port
	}

	public func stopAdvertising() async {
		advertisedPort = nil
		guard let serviceRef = activeServiceRef else {
			activeCallbackBox = nil
			return
		}

		activeServiceRef = nil
		await deallocateServiceRefOnQueue(serviceRef)
		activeCallbackBox = nil
	}

	public func currentAdvertisedPort() async -> UInt16? {
		return advertisedPort
	}

	private func registerDnsService(
		identity: LocalDeviceIdentity,
		port: UInt16,
		txtData: Data,
		callbackBox: RegisterCallbackBox
	) throws -> DNSServiceRef {
		var serviceRef: DNSServiceRef?
		let contextPointer = Unmanaged.passUnretained(callbackBox).toOpaque()
		let status = txtData.withUnsafeBytes { txtBuffer in
			DNSServiceRegister(
				&serviceRef,
				DNSServiceFlags(kDNSServiceFlagsIncludeP2P),
				0,
				identity.userNameId,
				TransferProtocolConstants.bonjourServiceType,
				nil,
				nil,
				port.bigEndian,
				UInt16(txtBuffer.count),
				txtBuffer.baseAddress,
				registerServiceCallback,
				contextPointer
			)
		}

		guard status == kDNSServiceErr_NoError, let resolvedRef = serviceRef else {
			throw CoreBridgeError.networkUnavailable
		}

		return resolvedRef
	}

	private func deallocateServiceRefOnQueue(_ serviceRef: DNSServiceRef) async {
		let boxedRef = SendableDnsServiceRef(ref: serviceRef)
		await withCheckedContinuation { continuation in
			advertiserQueue.async {
				DNSServiceRefDeallocate(boxedRef.ref)
				continuation.resume()
			}
		}
	}
}
