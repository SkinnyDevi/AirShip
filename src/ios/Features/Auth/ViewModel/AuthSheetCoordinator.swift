import AirShipDomain
import Combine
import Foundation

@MainActor
public final class AuthSheetCoordinator: ObservableObject {
	@Published public var isPresented: Bool = false
	@Published public private(set) var authViewModel: AuthViewModel

	private let authService: any AuthAuthenticating
	private let emailDomainValidator: any EmailDomainValidating
	private let onAuthenticated: @MainActor (AuthenticatedAccount) -> Void

	public init(
		authService: any AuthAuthenticating,
		emailDomainValidator: any EmailDomainValidating = AllowAllEmailDomainValidator(),
		onAuthenticated: @escaping @MainActor (AuthenticatedAccount) -> Void = { _ in }
	) {
		self.authService = authService
		self.emailDomainValidator = emailDomainValidator
		self.onAuthenticated = onAuthenticated
		self.authViewModel = AuthViewModel(
			authService: authService,
			emailDomainValidator: emailDomainValidator,
			initialMode: .signIn
		)
	}

	public func present(initialMode: AuthMode = .signIn) {
		authViewModel = AuthViewModel(
			authService: authService,
			emailDomainValidator: emailDomainValidator,
			initialMode: initialMode
		) { [weak self] account in
			self?.handleAuthenticationSuccess(account)
		}

		isPresented = true
	}

	public func dismiss() {
		isPresented = false
	}

	private func handleAuthenticationSuccess(_ account: AuthenticatedAccount) {
		isPresented = false
		onAuthenticated(account)
	}
}
