import Foundation

public protocol TrustedContactsSyncing: Sendable {
	func observeTrustedContacts(uid: String) -> AsyncStream<[TrustedContactRecord]>
	func upsertTrustedContact(uid: String, contact: TrustedContactRecord) async throws
	func deleteTrustedContact(uid: String, peerIdentifier: String) async throws
	func deleteAllTrustedContacts(uid: String) async throws
}

public protocol TrustedContactsCoordinating: Sendable {
	func syncUpsertContact(_ contact: TrustedContactRecord) async throws
	func syncDeleteContact(peerIdentifier: String) async throws
}

public protocol TrustedContactsAccountManaging: TrustedContactsCoordinating {
	func revokeLocalSavedPeers() async
	func deleteAllContactsForAccount() async throws
}
