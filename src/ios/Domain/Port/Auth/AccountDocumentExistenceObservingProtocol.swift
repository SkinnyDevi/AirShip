import Foundation

public protocol AccountDocumentExistenceObserving: Sendable {
	func observeAccountDocumentExistence(uid: String) -> AsyncStream<RemoteUserDocumentState>
}
