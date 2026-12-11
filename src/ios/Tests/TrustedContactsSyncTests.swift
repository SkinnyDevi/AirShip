import Foundation
import XCTest

@testable import AirShipKit

@MainActor
final class TrustedContactsStoreTests: XCTestCase {
	func testTrustedContactRecordNormalizationAndErrorDescriptions() {
		let record = TrustedContactRecord(
			peerIdentifier: "  USER_BOB_1  ",
			displayAlias: "   ",
			deviceName: "  Bob's iPhone 17 Pro  ",
			avatarEmoji: "  ",
			fingerprintHex: "  \(String(repeating: "a", count: 64))  ",
			isTrusted: true,
			linkedUid: "   "
		)

		let normalized = record.normalized()
		XCTAssertEqual(normalized.peerIdentifier, "USER_BOB_1")
		XCTAssertEqual(normalized.id, "USER_BOB_1")
		XCTAssertEqual(normalized.displayAlias, "USER_BOB_1")
		XCTAssertEqual(normalized.deviceName, "Bob's iPhone 17 Pro")
		XCTAssertEqual(normalized.avatarEmoji, TransferProtocolConstants.defaultAvatarEmoji)
		XCTAssertEqual(normalized.fingerprintHex, String(repeating: "a", count: 64))
		XCTAssertNil(normalized.linkedUid)

		let cases: [TrustedContactsError] = [
			.authenticationRequired,
			.invalidPeerIdentifier,
			.syncFailed("offline"),
			.deletionFailed("denied"),
		]
		for errorCase in cases {
			XCTAssertFalse((errorCase.errorDescription ?? "").isEmpty)
		}
	}

	func testInMemoryTrustedContactsStoreCrudValidationAndUidIsolation() async throws {
		let store = InMemoryTrustedContactsStore()

		do {
			try await store.upsertTrustedContact(
				uid: "uid-alice",
				contact: TrustedContactRecord(
					peerIdentifier: "   ",
					displayAlias: "Blank",
					fingerprintHex: String(repeating: "1", count: 64)
				)
			)
			XCTFail("Expected invalidPeerIdentifier error")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .invalidPeerIdentifier)
		}

		let bobContact = TrustedContactRecord(
			peerIdentifier: "USER_BOB",
			displayAlias: "  Bob  ",
			deviceName: "Pixel 9",
			avatarEmoji: "🦊",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: true,
			linkedUid: " uid-bob "
		)
		let carolContact = TrustedContactRecord(
			peerIdentifier: "USER_CAROL",
			displayAlias: "Alice Friend",
			fingerprintHex: String(repeating: "c", count: 64)
		)
		let otherAccountContact = TrustedContactRecord(
			peerIdentifier: "USER_DAN",
			displayAlias: "Dan",
			fingerprintHex: String(repeating: "d", count: 64)
		)

		try await store.upsertTrustedContact(uid: "uid-alice", contact: bobContact)
		try await store.upsertTrustedContact(uid: "uid-alice", contact: carolContact)
		try await store.upsertTrustedContact(uid: "uid-other", contact: otherAccountContact)

		let aliceContacts = store.currentContacts(uid: "uid-alice")
		XCTAssertEqual(aliceContacts.map(\.peerIdentifier), ["USER_CAROL", "USER_BOB"])
		XCTAssertEqual(aliceContacts.last?.displayAlias, "Bob")
		XCTAssertEqual(aliceContacts.last?.linkedUid, "uid-bob")
		XCTAssertEqual(store.currentContacts(uid: "uid-other").map(\.peerIdentifier), ["USER_DAN"])

		try await store.deleteTrustedContact(uid: "uid-alice", peerIdentifier: " USER_CAROL ")
		XCTAssertEqual(store.currentContacts(uid: "uid-alice").map(\.peerIdentifier), ["USER_BOB"])

		try await store.deleteAllTrustedContacts(uid: "uid-alice")
		XCTAssertTrue(store.currentContacts(uid: "uid-alice").isEmpty)
		XCTAssertEqual(store.currentContacts(uid: "uid-other").map(\.peerIdentifier), ["USER_DAN"])
	}

	func testInMemoryTrustedContactsStoreObservationStreamsSortedSnapshotsAndSimulatedErrors()
		async throws
	{
		let store = InMemoryTrustedContactsStore()
		let stream = store.observeTrustedContacts(uid: "uid-alice")
		var iterator = stream.makeAsyncIterator()

		let initial = await iterator.next()
		XCTAssertEqual(initial, [])

		try await store.upsertTrustedContact(
			uid: "uid-alice",
			contact: TrustedContactRecord(
				peerIdentifier: "USER_ZED",
				displayAlias: "Zed",
				fingerprintHex: String(repeating: "1", count: 64)
			)
		)
		let afterZed = await iterator.next()
		XCTAssertEqual(afterZed?.map(\.peerIdentifier), ["USER_ZED"])

		try await store.upsertTrustedContact(
			uid: "uid-alice",
			contact: TrustedContactRecord(
				peerIdentifier: "USER_AMY",
				displayAlias: "Amy",
				fingerprintHex: String(repeating: "2", count: 64)
			)
		)
		let afterAmy = await iterator.next()
		XCTAssertEqual(afterAmy?.map(\.peerIdentifier), ["USER_AMY", "USER_ZED"])

		try await store.deleteTrustedContact(uid: "uid-alice", peerIdentifier: "USER_ZED")
		let afterDelete = await iterator.next()
		XCTAssertEqual(afterDelete?.map(\.peerIdentifier), ["USER_AMY"])

		try await store.deleteAllTrustedContacts(uid: "uid-alice")
		let afterClear = await iterator.next()
		XCTAssertEqual(afterClear, [])

		store.setSimulatedError(TrustedContactsError.syncFailed("network down"))
		do {
			try await store.upsertTrustedContact(
				uid: "uid-alice",
				contact: TrustedContactRecord(
					peerIdentifier: "USER_AMY",
					displayAlias: "Amy",
					fingerprintHex: String(repeating: "2", count: 64)
				)
			)
			XCTFail("Expected simulated syncFailed error")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .syncFailed("network down"))
		}
	}
}
