import Foundation

public struct SeededAuthAccount: Sendable {
	public let email: String
	public let password: String
	public let account: AuthenticatedAccount

	public init(email: String, password: String, account: AuthenticatedAccount) {
		self.email = email
		self.password = password
		self.account = account
	}
}
