import Foundation

public protocol TrustedContactsAccountManaging: TrustedContactsCoordinating {
	func revokeLocalSavedPeers() async
	func deleteAllContactsForAccount() async throws
}
