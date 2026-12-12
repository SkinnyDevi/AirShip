import AirShipDomain
import Foundation
import dnssd

private enum DnsMxLookupConstants {
	static let queryTimeoutSeconds: TimeInterval = 5.0
	static let minimumValidMxRecordLength = 4
	static let exchangeStartIndex = 2
}

private struct SendableRawPointer: @unchecked Sendable {
	let rawValue: UnsafeMutableRawPointer
}

enum EmailDomainParser {
	static func extractDomain(from email: String) throws -> String {
		let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
		guard parts.count == 2, !parts[1].isEmpty else {
			throw AuthError.invalidEmailFormat
		}
		return String(parts[1])
	}
}

enum MxRecordInspector {
	static func isValidMailExchangeRecord(_ rdata: Data) -> Bool {
		guard rdata.count >= DnsMxLookupConstants.minimumValidMxRecordLength else {
			return false
		}
		// RFC 7505 Null MX encodes exchange as root label "." (0x00) at byte index 2.
		return rdata[DnsMxLookupConstants.exchangeStartIndex] != 0
	}
}

private func mapDnsQueryError(_ errorCode: DNSServiceErrorType) -> AuthError {
	if errorCode == kDNSServiceErr_NoSuchName || errorCode == kDNSServiceErr_NoSuchRecord {
		return .emailDomainNotFound
	}
	return .networkUnavailable
}

private final class MxQueryGate: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<Void, Error>?
	private var serviceRef: DNSServiceRef?
	private var isCompleted = false

	func attach(continuation: CheckedContinuation<Void, Error>, serviceRef: DNSServiceRef) {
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

	func finish(with result: Result<Void, Error>) {
		let (pendingContinuation, pendingRef) = takePendingState()
		if let pendingRef {
			DNSServiceRefDeallocate(pendingRef)
		}

		pendingContinuation?.resume(with: result)
	}

	private func takePendingState() -> (CheckedContinuation<Void, Error>?, DNSServiceRef?) {
		lock.withLock {
			guard !isCompleted else { return (nil, nil) }
			isCompleted = true
			let cont = continuation
			let ref = serviceRef
			continuation = nil
			serviceRef = nil
			return (cont, ref)
		}
	}
}

private let dnsMxQueryReplyCallback: DNSServiceQueryRecordReply = {
	_, flags, _, errorCode, _, rrtype, _, rdlen, rdata, _, context in
	guard let context else { return }
	let gate = Unmanaged<MxQueryGate>.fromOpaque(context).takeUnretainedValue()
	handleMxQueryReply(
		gate: gate,
		flags: flags,
		errorCode: errorCode,
		rrtype: rrtype,
		rdlen: rdlen,
		rdata: rdata
	)
}

private func handleMxQueryReply(
	gate: MxQueryGate,
	flags: DNSServiceFlags,
	errorCode: DNSServiceErrorType,
	rrtype: UInt16,
	rdlen: UInt16,
	rdata: UnsafeRawPointer?
) {
	guard errorCode == kDNSServiceErr_NoError else {
		gate.finish(with: .failure(mapDnsQueryError(errorCode)))
		return
	}

	let isAdd = (flags & DNSServiceFlags(kDNSServiceFlagsAdd)) != 0
	if isAdd, rrtype == UInt16(kDNSServiceType_MX), let rdata, rdlen > 0 {
		let recordBytes = Data(bytes: rdata, count: Int(rdlen))
		if MxRecordInspector.isValidMailExchangeRecord(recordBytes) {
			gate.finish(with: .success(()))
			return
		}
	}

	let moreComing = (flags & DNSServiceFlags(kDNSServiceFlagsMoreComing)) != 0
	if !moreComing {
		gate.finish(with: .failure(AuthError.emailDomainNotFound))
	}
}

public final class DnsEmailDomainValidator: EmailDomainValidating, @unchecked Sendable {
	private let queryQueue = DispatchQueue(label: "com.skdvcsm.airship.auth.dnsmx")
	private let timeoutSeconds: TimeInterval

	public init(timeoutSeconds: TimeInterval = 5.0) {
		self.timeoutSeconds = timeoutSeconds
	}

	public func ensureDomainCanReceiveEmail(for normalizedEmail: String) async throws {
		let domain = try EmailDomainParser.extractDomain(from: normalizedEmail)
		let gate = MxQueryGate()
		try await withCheckedThrowingContinuation { continuation in
			startMxQuery(domain: domain, gate: gate, continuation: continuation)
		}
	}

	private func startMxQuery(
		domain: String,
		gate: MxQueryGate,
		continuation: CheckedContinuation<Void, Error>
	) {
		var serviceRef: DNSServiceRef?
		let contextPointer = Unmanaged.passRetained(gate).toOpaque()
		let status = DNSServiceQueryRecord(
			&serviceRef,
			0,
			0,
			domain,
			UInt16(kDNSServiceType_MX),
			UInt16(kDNSServiceClass_IN),
			dnsMxQueryReplyCallback,
			contextPointer
		)

		guard status == kDNSServiceErr_NoError, let resolvedRef = serviceRef else {
			Unmanaged<MxQueryGate>.fromOpaque(contextPointer).release()
			continuation.resume(throwing: mapDnsQueryError(status))
			return
		}

		attachAndScheduleQuery(
			resolvedRef: resolvedRef,
			gate: gate,
			continuation: continuation,
			contextPointer: contextPointer
		)
	}

	private func attachAndScheduleQuery(
		resolvedRef: DNSServiceRef,
		gate: MxQueryGate,
		continuation: CheckedContinuation<Void, Error>,
		contextPointer: UnsafeMutableRawPointer
	) {
		let queueStatus = DNSServiceSetDispatchQueue(resolvedRef, queryQueue)
		guard queueStatus == kDNSServiceErr_NoError else {
			DNSServiceRefDeallocate(resolvedRef)
			Unmanaged<MxQueryGate>.fromOpaque(contextPointer).release()
			continuation.resume(throwing: mapDnsQueryError(queueStatus))
			return
		}

		gate.attach(continuation: continuation, serviceRef: resolvedRef)
		scheduleQueryTimeout(for: gate, contextPointer: contextPointer)
	}

	private func scheduleQueryTimeout(
		for gate: MxQueryGate,
		contextPointer: UnsafeMutableRawPointer
	) {
		let boxedPointer = SendableRawPointer(rawValue: contextPointer)
		queryQueue.asyncAfter(deadline: .now() + timeoutSeconds) {
			gate.finish(with: .failure(AuthError.networkUnavailable))
			Unmanaged<MxQueryGate>.fromOpaque(boxedPointer.rawValue).release()
		}
	}
}
