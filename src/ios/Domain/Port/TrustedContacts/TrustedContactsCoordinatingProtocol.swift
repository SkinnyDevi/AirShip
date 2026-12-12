import Foundation

public protocol TrustedContactsCoordinating: Sendable {
	func syncUpsertContact(_ contact: TrustedContactRecord) async throws
	func syncDeleteContact(peerIdentifier: String) async throws
}
