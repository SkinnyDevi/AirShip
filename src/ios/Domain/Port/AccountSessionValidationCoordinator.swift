import Foundation

/// Monitors the active authenticated session and triggers validation when the
/// session starts or when the user's remote account document is deleted or denied.
public actor AccountSessionValidationCoordinator {
	public static let defaultRevalidationDelays: [Duration] = [
		.milliseconds(400),
		.seconds(1),
		.seconds(2),
	]

	private let authSessionProvider: any AuthSessionProviding
	private let sessionValidator: any AuthSessionValidating
	private let accountDocumentObserver: (any AccountDocumentExistenceObserving)?
	private let revalidationDelays: [Duration]

	private var activeObservedUid: String?
	private var hasObservedExistingDocument = false
	private var documentObservationTask: Task<Void, Never>?
	private var revalidationTask: Task<Void, Never>?
	private var activeRevalidationToken: UUID?
	private var isObservingSession = false

	public init(
		authSessionProvider: any AuthSessionProviding,
		sessionValidator: any AuthSessionValidating,
		accountDocumentObserver: (any AccountDocumentExistenceObserving)? = nil,
		revalidationDelays: [Duration] = AccountSessionValidationCoordinator.defaultRevalidationDelays
	) {
		self.authSessionProvider = authSessionProvider
		self.sessionValidator = sessionValidator
		self.accountDocumentObserver = accountDocumentObserver
		self.revalidationDelays = revalidationDelays
	}

	public func startObservingAuthSession() async {
		guard !isObservingSession else { return }
		isObservingSession = true
		defer {
			isObservingSession = false
			stopObserving()
		}

		await handleSessionState(authSessionProvider.currentSession())
		for await session in authSessionProvider.observeSession() {
			guard !Task.isCancelled else { break }
			await handleSessionState(session)
		}
	}

	public func stopObserving() {
		cancelActiveTasks()
		activeObservedUid = nil
		hasObservedExistingDocument = false
	}

	private func handleSessionState(_ session: AuthSessionState) async {
		switch session {
		case .signedOut:
			stopObserving()
		case .signedIn(let account):
			await startObservingSignedInAccount(uid: account.uid)
		}
	}

	private func startObservingSignedInAccount(uid: String) async {
		if activeObservedUid == uid && documentObservationTask != nil {
			return
		}

		cancelActiveTasks()
		activeObservedUid = uid
		hasObservedExistingDocument = false

		documentObservationTask = Task { [weak self, accountDocumentObserver] in
			guard let self else { return }
			let validatedSession = await self.sessionValidator.validateCurrentSession()
			guard !Task.isCancelled,
				case .signedIn(let activeAccount) = validatedSession,
				activeAccount.uid == uid
			else {
				return
			}

			guard let accountDocumentObserver else { return }

			for await documentState in accountDocumentObserver.observeAccountDocumentExistence(uid: uid) {
				guard !Task.isCancelled else { break }
				await self.handleRemoteDocumentState(documentState, forUid: uid)
			}
		}
	}

	private func handleRemoteDocumentState(
		_ state: RemoteUserDocumentState,
		forUid uid: String
	) {
		guard activeObservedUid == uid else { return }
		switch state {
		case .exists:
			hasObservedExistingDocument = true
			activeRevalidationToken = nil
			revalidationTask?.cancel()
			revalidationTask = nil
		case .missingFromServer:
			guard revalidationTask == nil else { return }
			let delays =
				hasObservedExistingDocument
				? (revalidationDelays.isEmpty ? [.zero] : revalidationDelays)
				: [.zero]
			scheduleRevalidationSequence(forUid: uid, delays: delays)
		case .accessDenied:
			guard revalidationTask == nil else { return }
			scheduleRevalidationSequence(forUid: uid, delays: [.zero])
		}
	}

	private func scheduleRevalidationSequence(forUid uid: String, delays: [Duration]) {
		revalidationTask?.cancel()
		let token = UUID()
		activeRevalidationToken = token
		revalidationTask = Task { [weak self] in
			defer {
				Task { [weak self] in
					await self?.clearRevalidationTaskIfMatching(token: token)
				}
			}

			for delay in delays {
				if delay > .zero {
					do {
						try await Task.sleep(for: delay)
					} catch {
						return
					}
				}

				guard !Task.isCancelled, let self else { return }
				guard await self.isActivelyObserving(uid: uid) else { return }
				let validatedSession = await self.sessionValidator.validateCurrentSession()
				if !validatedSession.isAuthenticated {
					return
				}
			}
		}
	}

	private func clearRevalidationTaskIfMatching(token: UUID) {
		if activeRevalidationToken == token {
			activeRevalidationToken = nil
			revalidationTask = nil
		}
	}

	private func isActivelyObserving(uid: String) -> Bool {
		activeObservedUid == uid
	}

	private func cancelActiveTasks() {
		documentObservationTask?.cancel()
		documentObservationTask = nil
		activeRevalidationToken = nil
		revalidationTask?.cancel()
		revalidationTask = nil
	}
}
