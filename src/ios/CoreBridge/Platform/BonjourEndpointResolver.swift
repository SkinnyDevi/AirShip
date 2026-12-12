import AirShipDomain
import Foundation
import Network
import dnssd

public struct ResolvedPeerEndpoint: Equatable, Sendable {
	public let host: String
	public let port: UInt16

	public init(host: String, port: UInt16) {
		self.host = host
		self.port = port
	}
}

public protocol PeerEndpointResolving: Sendable {
	func resolve(endpoint: NWEndpoint) async throws -> ResolvedPeerEndpoint
}

private enum EndpointResolutionConstants {
	static let resolveTimeoutSeconds: TimeInterval = 5.0
	static let addressTimeoutSeconds: TimeInterval = 3.0
}

private struct SendableRawPointer: @unchecked Sendable {
	let rawValue: UnsafeMutableRawPointer
}

private struct ResolvedServiceTarget: Sendable {
	let hostName: String
	let port: UInt16
	let interfaceIndex: UInt32
}

private final class SingleOutcomeGate<Value: Sendable>: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<Value, Error>?
	private var serviceRef: DNSServiceRef?
	private var isCompleted = false

	func attach(continuation: CheckedContinuation<Value, Error>, serviceRef: DNSServiceRef) {
		let shouldDeallocate = lock.withLock { () -> Bool in
			if isCompleted {
				return true
			}
			self.continuation = continuation
			self.serviceRef = serviceRef
			return false
		}

		if shouldDeallocate {
			DNSServiceRefDeallocate(serviceRef)
		}
	}

	func finish(with result: Result<Value, Error>) {
		let (pendingContinuation, pendingRef) = lock.withLock {
			() -> (CheckedContinuation<Value, Error>?, DNSServiceRef?) in
			guard !isCompleted else { return (nil, nil) }
			isCompleted = true
			let cont = continuation
			let ref = serviceRef
			continuation = nil
			serviceRef = nil
			return (cont, ref)
		}

		if let pendingRef {
			DNSServiceRefDeallocate(pendingRef)
		}

		if let pendingContinuation {
			pendingContinuation.resume(with: result)
		}
	}
}

private final class AddressLookupGate: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<String, Error>?
	private var serviceRef: DNSServiceRef?
	private var fallbackIpv6: String?
	private var isCompleted = false

	func attach(continuation: CheckedContinuation<String, Error>, serviceRef: DNSServiceRef) {
		let shouldDeallocate = lock.withLock { () -> Bool in
			if isCompleted {
				return true
			}

			self.continuation = continuation
			self.serviceRef = serviceRef
			return false
		}

		if shouldDeallocate {
			DNSServiceRefDeallocate(serviceRef)
		}
	}

	func recordCandidateAddress(_ address: String, isIpv4: Bool, moreComing: Bool) {
		if isIpv4 {
			finish(with: .success(address))
			return
		}

		lock.withLock {
			if fallbackIpv6 == nil {
				fallbackIpv6 = address
			}
		}

		if !moreComing {
			finishWithFallbackOrError()
		}
	}

	func finishWithFallbackOrError() {
		let candidate = lock.withLock { fallbackIpv6 }
		if let candidate {
			finish(with: .success(candidate))
			return
		}

		finish(with: .failure(CoreBridgeError.networkUnavailable))
	}

	func finish(with result: Result<String, Error>) {
		let (pendingContinuation, pendingRef) = lock.withLock {
			() -> (CheckedContinuation<String, Error>?, DNSServiceRef?) in
			guard !isCompleted else { return (nil, nil) }
			isCompleted = true
			let cont = continuation
			let ref = serviceRef
			continuation = nil
			serviceRef = nil
			return (cont, ref)
		}

		if let pendingRef {
			DNSServiceRefDeallocate(pendingRef)
		}

		if let pendingContinuation {
			pendingContinuation.resume(with: result)
		}
	}
}

private func formatIpAddressString(from socketAddress: UnsafePointer<sockaddr>) -> (String, Bool)? {
	let family = Int32(socketAddress.pointee.sa_family)
	if family == AF_INET {
		var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
		return socketAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { ipv4Ptr in
			var addr = ipv4Ptr.pointee.sin_addr
			guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
				return nil
			}

			return (decodeNullTerminatedCString(buffer), true)
		}
	}

	if family == AF_INET6 {
		var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
		return socketAddress.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { ipv6Ptr in
			var addr = ipv6Ptr.pointee.sin6_addr
			guard inet_ntop(AF_INET6, &addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
				return nil
			}

			return (decodeNullTerminatedCString(buffer), false)
		}
	}

	return nil
}

private func decodeNullTerminatedCString(_ buffer: [CChar]) -> String {
	let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
	return String(decoding: bytes, as: UTF8.self)
}

private func resolveHostPortEndpoint(host: NWEndpoint.Host, port: NWEndpoint.Port) throws
	-> ResolvedPeerEndpoint
{
	let hostString: String
	switch host {
	case .name(let hostname, _):
		hostString = hostname
	case .ipv4(let ipv4Address):
		hostString = ipv4Address.rawValue.withUnsafeBytes { buffer -> String in
			guard let base = buffer.baseAddress else { return "127.0.0.1" }
			var output = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
			guard inet_ntop(AF_INET, base, &output, socklen_t(INET_ADDRSTRLEN)) != nil else {
				return "127.0.0.1"
			}

			return decodeNullTerminatedCString(output)
		}
	case .ipv6(let ipv6Address):
		hostString = ipv6Address.rawValue.withUnsafeBytes { buffer -> String in
			guard let base = buffer.baseAddress else { return "::1" }
			var output = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
			guard inet_ntop(AF_INET6, base, &output, socklen_t(INET6_ADDRSTRLEN)) != nil else {
				return "::1"
			}

			return decodeNullTerminatedCString(output)
		}
	@unknown default:
		throw CoreBridgeError.invalidPayload("Unsupported peer host type")
	}

	return ResolvedPeerEndpoint(host: hostString, port: port.rawValue)
}

private let dnsResolveReplyCallback: DNSServiceResolveReply = {
	_, _, interfaceIndex, errorCode, _, hostTarget, port, _, _, context in
	guard let context else { return }
	let gate = Unmanaged<SingleOutcomeGate<ResolvedServiceTarget>>.fromOpaque(context)
		.takeUnretainedValue()
	guard errorCode == kDNSServiceErr_NoError, let hostTarget else {
		gate.finish(with: .failure(CoreBridgeError.networkUnavailable))
		return
	}

	let target = ResolvedServiceTarget(
		hostName: String(cString: hostTarget),
		port: UInt16(bigEndian: port),
		interfaceIndex: interfaceIndex
	)

	gate.finish(with: .success(target))
}

private let dnsAddrInfoReplyCallback: DNSServiceGetAddrInfoReply = {
	_, flags, _, errorCode, _, address, _, context in
	guard let context else { return }
	let gate = Unmanaged<AddressLookupGate>.fromOpaque(context).takeUnretainedValue()
	guard errorCode == kDNSServiceErr_NoError, let address else {
		gate.finishWithFallbackOrError()
		return
	}

	guard let (ipString, isIpv4) = formatIpAddressString(from: address) else {
		return
	}

	let moreComing = (flags & DNSServiceFlags(kDNSServiceFlagsMoreComing)) != 0
	gate.recordCandidateAddress(ipString, isIpv4: isIpv4, moreComing: moreComing)
}

public final class BonjourEndpointResolver: PeerEndpointResolving, @unchecked Sendable {
	private let resolveQueue = DispatchQueue(label: "com.skdvcsm.airship.bonjour.resolver")

	public init() {}

	public func resolve(endpoint: NWEndpoint) async throws -> ResolvedPeerEndpoint {
		switch endpoint {
		case .hostPort(let host, let port):
			return try resolveHostPortEndpoint(host: host, port: port)
		case .service(let name, let type, let domain, let interface):
			let interfaceIndex = UInt32(interface?.index ?? 0)
			let target = try await resolveServiceTarget(
				name: name,
				type: type,
				domain: domain,
				interfaceIndex: interfaceIndex
			)
			let resolvedIp = try? await resolveIpAddress(
				hostName: target.hostName,
				interfaceIndex: target.interfaceIndex
			)
			let fallbackHost = target.hostName.trimmingCharacters(in: CharacterSet(charactersIn: "."))
			return ResolvedPeerEndpoint(host: resolvedIp ?? fallbackHost, port: target.port)
		default:
			throw CoreBridgeError.invalidPayload("Unsupported Bonjour endpoint")
		}
	}

	private func resolveServiceTarget(
		name: String,
		type: String,
		domain: String,
		interfaceIndex: UInt32
	) async throws -> ResolvedServiceTarget {
		let gate = SingleOutcomeGate<ResolvedServiceTarget>()
		return try await withCheckedThrowingContinuation { continuation in
			var serviceRef: DNSServiceRef?
			let contextPointer = Unmanaged.passRetained(gate).toOpaque()
			let status = DNSServiceResolve(
				&serviceRef,
				DNSServiceFlags(kDNSServiceFlagsIncludeP2P),
				interfaceIndex,
				name,
				type,
				domain,
				dnsResolveReplyCallback,
				contextPointer
			)

			guard status == kDNSServiceErr_NoError, let resolvedRef = serviceRef else {
				Unmanaged<SingleOutcomeGate<ResolvedServiceTarget>>.fromOpaque(contextPointer).release()
				continuation.resume(throwing: CoreBridgeError.networkUnavailable)
				return
			}

			self.attachAndScheduleResolve(
				resolvedRef: resolvedRef,
				gate: gate,
				continuation: continuation,
				contextPointer: contextPointer
			)
		}
	}

	private func attachAndScheduleResolve(
		resolvedRef: DNSServiceRef,
		gate: SingleOutcomeGate<ResolvedServiceTarget>,
		continuation: CheckedContinuation<ResolvedServiceTarget, Error>,
		contextPointer: UnsafeMutableRawPointer
	) {
		guard DNSServiceSetDispatchQueue(resolvedRef, resolveQueue) == kDNSServiceErr_NoError else {
			DNSServiceRefDeallocate(resolvedRef)
			Unmanaged<SingleOutcomeGate<ResolvedServiceTarget>>.fromOpaque(contextPointer).release()
			continuation.resume(throwing: CoreBridgeError.networkUnavailable)
			return
		}

		gate.attach(continuation: continuation, serviceRef: resolvedRef)
		scheduleResolveTimeout(for: gate, contextPointer: contextPointer)
	}

	private func scheduleResolveTimeout(
		for gate: SingleOutcomeGate<ResolvedServiceTarget>,
		contextPointer: UnsafeMutableRawPointer
	) {
		let boxedPointer = SendableRawPointer(rawValue: contextPointer)
		resolveQueue.asyncAfter(deadline: .now() + EndpointResolutionConstants.resolveTimeoutSeconds) {
			gate.finish(with: .failure(CoreBridgeError.networkUnavailable))
			Unmanaged<SingleOutcomeGate<ResolvedServiceTarget>>.fromOpaque(boxedPointer.rawValue)
				.release()
		}
	}

	private func resolveIpAddress(hostName: String, interfaceIndex: UInt32) async throws -> String {
		let gate = AddressLookupGate()
		return try await withCheckedThrowingContinuation { continuation in
			var serviceRef: DNSServiceRef?
			let contextPointer = Unmanaged.passRetained(gate).toOpaque()
			let status = DNSServiceGetAddrInfo(
				&serviceRef,
				DNSServiceFlags(kDNSServiceFlagsIncludeP2P),
				interfaceIndex,
				DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6),
				hostName,
				dnsAddrInfoReplyCallback,
				contextPointer
			)

			guard status == kDNSServiceErr_NoError, let resolvedRef = serviceRef else {
				Unmanaged<AddressLookupGate>.fromOpaque(contextPointer).release()
				continuation.resume(throwing: CoreBridgeError.networkUnavailable)
				return
			}
			self.attachAndScheduleAddressLookup(
				resolvedRef: resolvedRef,
				gate: gate,
				continuation: continuation,
				contextPointer: contextPointer
			)
		}
	}

	private func attachAndScheduleAddressLookup(
		resolvedRef: DNSServiceRef,
		gate: AddressLookupGate,
		continuation: CheckedContinuation<String, Error>,
		contextPointer: UnsafeMutableRawPointer
	) {
		guard DNSServiceSetDispatchQueue(resolvedRef, resolveQueue) == kDNSServiceErr_NoError else {
			DNSServiceRefDeallocate(resolvedRef)
			Unmanaged<AddressLookupGate>.fromOpaque(contextPointer).release()
			continuation.resume(throwing: CoreBridgeError.networkUnavailable)
			return
		}
		gate.attach(continuation: continuation, serviceRef: resolvedRef)
		scheduleAddressTimeout(for: gate, contextPointer: contextPointer)
	}

	private func scheduleAddressTimeout(
		for gate: AddressLookupGate,
		contextPointer: UnsafeMutableRawPointer
	) {
		let boxedPointer = SendableRawPointer(rawValue: contextPointer)
		resolveQueue.asyncAfter(deadline: .now() + EndpointResolutionConstants.addressTimeoutSeconds) {
			gate.finishWithFallbackOrError()
			Unmanaged<AddressLookupGate>.fromOpaque(boxedPointer.rawValue).release()
		}
	}
}
