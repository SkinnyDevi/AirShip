import AirShipDomain
import Combine
import Foundation

public struct ReceivedPackageItem: Identifiable, Equatable, Sendable {
	public let id: String
	public let name: String
	public let byteSize: Int64
	public let mimeType: String
	public let isTextSnippet: Bool
	public var textContent: String?
	public var localFileURL: URL?
	public var isDownloaded: Bool

	public init(
		id: String,
		name: String,
		byteSize: Int64,
		mimeType: String = "application/octet-stream",
		isTextSnippet: Bool = false,
		textContent: String? = nil,
		localFileURL: URL? = nil,
		isDownloaded: Bool = false
	) {
		self.id = id
		self.name = name
		self.byteSize = byteSize
		self.mimeType = mimeType
		self.isTextSnippet = isTextSnippet
		self.textContent = textContent
		self.localFileURL = localFileURL
		self.isDownloaded = isDownloaded
	}
}

public enum ReceiveScreenState: Equatable {
	case waiting
	case packageReceived(items: [ReceivedPackageItem])
	case downloading
	case completed
}

private func mapOfferItems(_ offer: IncomingPackageOffer) -> [ReceivedPackageItem] {
	return offer.items.map { item in
		ReceivedPackageItem(
			id: item.id,
			name: item.name,
			byteSize: item.byteSize,
			mimeType: item.mimeType,
			isTextSnippet: item.isTextSnippet,
			textContent: nil,
			localFileURL: nil,
			isDownloaded: false
		)
	}
}

private func nonEmptyTrimmedString(_ rawValue: String?) -> String? {
	guard let rawValue else { return nil }
	let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmed.isEmpty ? nil : trimmed
}

private func resolvedDownloadFraction(from update: TransferProgressUpdate) -> Double? {
	guard case .transferring(let completedBytes, let totalBytes) = update.phase,
		totalBytes > 0
	else {
		return nil
	}

	return min(max(Double(completedBytes) / Double(totalBytes), 0.0), 1.0)
}

@MainActor
public final class ReceiveViewModel: ObservableObject {
	@Published public private(set) var screenState: ReceiveScreenState = .waiting
	@Published public private(set) var localDisplayAlias: String
	@Published public private(set) var localUserNameId: String
	@Published public private(set) var nearbyPeers: [PeerBridgeModel] = []
	@Published public private(set) var isRefreshingPeers: Bool = false
	@Published public private(set) var senderAlias: String?
	@Published public private(set) var downloadProgressFraction: Double?
	@Published public private(set) var savedItems: [ReceivedPackageItem] = []
	@Published public private(set) var errorMessage: String?
	@Published public private(set) var cancellationAlertMessage: String?
	@Published public private(set) var isAuthenticated: Bool

	private let identityPort: any LocalIdentityPort
	private let peerDirectoryPort: any PeerDirectoryPort
	private let packageReceiverPort: any PackageReceiverPort
	private let networkTransportPort: any NetworkTransportPort
	private let authSessionProvider: any AuthSessionProviding
	private let accountReader: (any UserAccountReading)?
	private let ownDeviceProvider: (any OwnAccountDeviceProviding)?
	private let evaluateIncomingPackageUseCase: EvaluateIncomingPackageUseCase
	private let hapticFeedbackPlayer: any HapticFeedbackPlaying
	private var ownDeviceIds: Set<String>
	private var wasAuthenticatedInSession: Bool
	private var activePackageId: String?
	private var identityObservationTask: Task<Void, Never>?

	public init(
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: any PeerDirectoryPort,
		packageReceiverPort: any PackageReceiverPort,
		networkTransportPort: any NetworkTransportPort,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		accountReader: (any UserAccountReading)? = nil,
		ownDeviceProvider: (any OwnAccountDeviceProviding)? = nil,
		evaluateIncomingPackageUseCase: EvaluateIncomingPackageUseCase? = nil,
		hapticFeedbackPlayer: any HapticFeedbackPlaying = SystemHapticFeedbackPlayer()
	) {
		self.identityPort = identityPort
		self.peerDirectoryPort = peerDirectoryPort
		self.packageReceiverPort = packageReceiverPort
		self.networkTransportPort = networkTransportPort
		self.authSessionProvider = authSessionProvider
		self.accountReader = accountReader
		self.ownDeviceProvider = ownDeviceProvider
		self.evaluateIncomingPackageUseCase =
			evaluateIncomingPackageUseCase
			?? EvaluateIncomingPackageUseCase(
				authSessionProvider: authSessionProvider,
				peerDirectoryPort: peerDirectoryPort,
				ownAccountDeviceProvider: ownDeviceProvider
			)
		self.hapticFeedbackPlayer = hapticFeedbackPlayer
		self.ownDeviceIds = ownDeviceProvider?.currentOwnDeviceIds() ?? []
		let initialAuthenticated = authSessionProvider.currentSession().isAuthenticated
		self.isAuthenticated = initialAuthenticated
		self.wasAuthenticatedInSession = initialAuthenticated
		let initialIdentity = identityPort.currentIdentity()
		self.localDisplayAlias = initialIdentity.displayAlias
		self.localUserNameId = initialIdentity.userNameId
		startObservingIdentity()
	}

	deinit {
		identityObservationTask?.cancel()
	}

	public func startObservingAuthSession() async {
		for await session in authSessionProvider.observeSession() {
			await applyAuthSessionState(session)
		}
	}

	private func startObservingIdentity() {
		let stream = identityPort.identityStream
		identityObservationTask = Task { [weak self] in
			for await updatedIdentity in stream {
				guard !Task.isCancelled else { break }
				self?.applyLocalIdentity(updatedIdentity)
			}
		}
	}

	private func applyLocalIdentity(_ identity: LocalDeviceIdentity) {
		localDisplayAlias = identity.displayAlias
		localUserNameId = identity.userNameId
	}

	public func startListeningForIncomingPackages() async {
		let eventStream = packageReceiverPort.incomingPackageEvents
		for await incomingEvent in eventStream {
			await handleIncomingPackageEvent(incomingEvent)
		}
	}

	public func startObservingNearbyPeers() async {
		async let peersLoop: Void = observeDiscoveredPeerStream()
		async let ownIdsLoop: Void = observeOwnDeviceIdsStream()
		_ = await (peersLoop, ownIdsLoop)
	}

	private func observeDiscoveredPeerStream() async {
		for await discoveredPeers in peerDirectoryPort.peersStream {
			nearbyPeers = annotatingOwnAccountDevices(discoveredPeers, ownDeviceIds: ownDeviceIds)
		}
	}

	private func observeOwnDeviceIdsStream() async {
		guard let ownDeviceProvider else { return }
		for await updatedOwnIds in ownDeviceProvider.observeOwnDeviceIds() {
			ownDeviceIds = updatedOwnIds
			nearbyPeers = annotatingOwnAccountDevices(nearbyPeers, ownDeviceIds: updatedOwnIds)
		}
	}

	public func refreshNearbyPeers() async {
		guard !isRefreshingPeers else { return }
		isRefreshingPeers = true
		errorMessage = nil
		defer { isRefreshingPeers = false }

		do {
			try await networkTransportPort.refreshDiscovery()
			let discovered = try await peerDirectoryPort.listDiscoveredPeers()
			nearbyPeers = annotatingOwnAccountDevices(discovered, ownDeviceIds: ownDeviceIds)
		} catch {
			reportError(error)
		}
	}

	public func simulateIncomingPackage(items: [ReceivedPackageItem]) {
		activePackageId = nil
		senderAlias = nil
		savedItems = []
		screenState = .packageReceived(items: items)
	}

	public func downloadSingleItem(id: String) {
		guard case .packageReceived(var currentItems) = screenState else { return }
		if activePackageId == nil {
			if let targetIndex = currentItems.firstIndex(where: { $0.id == id }) {
				currentItems[targetIndex].isDownloaded = true
				screenState = .packageReceived(items: currentItems)
			}
			return
		}
		Task { await performDownloadSingleItem(id: id) }
	}

	public func downloadAllItems() {
		guard case .packageReceived(var currentItems) = screenState else { return }
		if activePackageId == nil {
			for index in currentItems.indices {
				currentItems[index].isDownloaded = true
			}
			savedItems = currentItems
			screenState = .completed
			return
		}
		Task { await performDownloadAllItems() }
	}

	public func performDownloadSingleItem(id: String) async {
		guard let packageId = activePackageId,
			case .packageReceived(let currentItems) = screenState
		else {
			return
		}
		do {
			let results = try await downloadItemsWithProgress(packageId: packageId, itemIds: [id])
			let updatedItems = applyDownloadResults(results, to: currentItems)
			let allDownloaded = updatedItems.allSatisfy { $0.isDownloaded }
			savedItems = updatedItems.filter { $0.isDownloaded }
			screenState = allDownloaded ? .completed : .packageReceived(items: updatedItems)
		} catch let bridgeError as CoreBridgeError where bridgeError == .transferCancelled {
			handleSenderCancellation(for: packageId)
		} catch {
			guard activePackageId == packageId else { return }
			reportError(error)
			screenState = .packageReceived(items: currentItems)
		}
	}

	public func performDownloadAllItems() async {
		guard let packageId = activePackageId,
			case .packageReceived(let currentItems) = screenState
		else {
			return
		}
		let pendingIds = currentItems.filter { !$0.isDownloaded }.map(\.id)
		guard !pendingIds.isEmpty else {
			savedItems = currentItems
			screenState = .completed
			return
		}

		screenState = .downloading
		do {
			let results = try await downloadItemsWithProgress(packageId: packageId, itemIds: pendingIds)
			let updatedItems = applyDownloadResults(results, to: currentItems)
			savedItems = updatedItems
			screenState = .completed
		} catch let bridgeError as CoreBridgeError where bridgeError == .transferCancelled {
			handleSenderCancellation(for: packageId)
		} catch {
			guard activePackageId == packageId else { return }
			reportError(error)
			screenState = .packageReceived(items: currentItems)
		}
	}

	public func declineIncomingPackage() async {
		if let packageId = activePackageId {
			await packageReceiverPort.rejectPackage(packageId: packageId, reason: "Declined by recipient")
		}
		clearActivePackageState()
	}

	public func resetToWaiting() {
		if let packageId = activePackageId, screenState != .completed {
			Task { await packageReceiverPort.finishPackage(packageId: packageId) }
		}
		clearActivePackageState()
	}

	public func dismissError() {
		errorMessage = nil
	}

	public func dismissCancellationAlert() {
		cancellationAlertMessage = nil
	}

	private func handleIncomingPackageEvent(_ event: IncomingPackageEvent) async {
		switch event {
		case .offerReceived(let offer):
			applyIncomingOffer(offer)
			await autoDownloadIfEligible(for: offer)
		case .cancelledBySender(let packageId, _):
			handleSenderCancellation(for: packageId)
		}
	}

	private func applyAuthSessionState(_ session: AuthSessionState) async {
		isAuthenticated = session.isAuthenticated
		if !isAuthenticated && wasAuthenticatedInSession {
			try? await peerDirectoryPort.revokeCloudTrustSession()
		}

		wasAuthenticatedInSession = isAuthenticated
		await refreshDisplayedUsername(for: session)
	}

	private func refreshDisplayedUsername(for session: AuthSessionState) async {
		let resolvedIdentity = await resolveDisplayedIdentity(for: session)
		guard session == authSessionProvider.currentSession() else { return }
		localDisplayAlias = resolvedIdentity.alias

		await syncLocalBridgeAliasIfNeeded(resolvedIdentity.alias, session: session)
		if let avatarEmoji = resolvedIdentity.avatarEmoji {
			await syncLocalBridgeAvatarEmojiIfNeeded(avatarEmoji, session: session)
		}
	}

	private func resolveDisplayedIdentity(for session: AuthSessionState) async -> (
		alias: String,
		avatarEmoji: String?
	) {
		if let accountReader,
			let profile = try? await accountReader.fetchCurrentProfile()
		{
			let resolvedAlias = nonEmptyTrimmedString(profile.username)
				?? resolvedFallbackUsername(for: session)
			let resolvedEmoji = nonEmptyTrimmedString(profile.avatarEmoji)
			return (resolvedAlias, resolvedEmoji)
		}

		return (resolvedFallbackUsername(for: session), nil)
	}

	private func syncLocalBridgeAliasIfNeeded(
		_ resolvedAlias: String,
		session: AuthSessionState
	) async {
		guard session == authSessionProvider.currentSession() else { return }
		guard let trimmedAlias = nonEmptyTrimmedString(resolvedAlias) else { return }
		let currentBridgeAlias = nonEmptyTrimmedString(identityPort.currentIdentity().displayAlias)
		guard trimmedAlias != currentBridgeAlias else { return }
		try? await identityPort.updateAlias(trimmedAlias)
	}

	private func syncLocalBridgeAvatarEmojiIfNeeded(
		_ resolvedEmoji: String,
		session: AuthSessionState
	) async {
		guard session == authSessionProvider.currentSession() else { return }
		guard let trimmedEmoji = nonEmptyTrimmedString(resolvedEmoji) else { return }
		let currentBridgeEmoji = nonEmptyTrimmedString(identityPort.currentIdentity().avatarEmoji)
		guard trimmedEmoji != currentBridgeEmoji else { return }
		try? await identityPort.updateAvatarEmoji(trimmedEmoji)
	}

	private func resolvedFallbackUsername(for session: AuthSessionState) -> String {
		if case .signedIn(let account) = session,
			let displayName = nonEmptyTrimmedString(account.displayName)
		{
			return displayName
		}

		return identityPort.currentIdentity().displayAlias
	}

	private func autoDownloadIfEligible(for offer: IncomingPackageOffer) async {
		guard isAuthenticated else { return }
		let decision = await evaluateIncomingPackageUseCase.evaluate(
			offer: offer,
			fallbackPeers: nearbyPeers
		)
		guard decision == .autoDownload else { return }
		await performDownloadAllItems()
	}

	private func applyIncomingOffer(_ offer: IncomingPackageOffer) {
		activePackageId = offer.id
		senderAlias = offer.senderAlias
		savedItems = []
		downloadProgressFraction = nil
		errorMessage = nil
		cancellationAlertMessage = nil
		screenState = .packageReceived(items: mapOfferItems(offer))
		hapticFeedbackPlayer.playPackageReceivedFeedback()
	}

	private func handleSenderCancellation(for packageId: String) {
		guard activePackageId == packageId, screenState != .completed else { return }
		clearActivePackageState()
		errorMessage = nil
		cancellationAlertMessage = TransferCancellationConstants.receiverCancelledBySenderAlert
	}

	private func downloadItemsWithProgress(
		packageId: String,
		itemIds: [String]
	) async throws -> [DownloadedItemResult] {
		downloadProgressFraction = 0.0
		return try await packageReceiverPort.downloadItems(
			packageId: packageId,
			itemIds: itemIds
		) { [weak self] update in
			Task { @MainActor [weak self] in
				if let fraction = resolvedDownloadFraction(from: update) {
					self?.downloadProgressFraction = fraction
				}
			}
		}
	}

	private func applyDownloadResults(
		_ results: [DownloadedItemResult],
		to items: [ReceivedPackageItem]
	) -> [ReceivedPackageItem] {
		let resultsById = Dictionary(uniqueKeysWithValues: results.map { ($0.itemId, $0) })
		return items.map { existingItem in
			guard let matched = resultsById[existingItem.id] else {
				return existingItem
			}
			var updated = existingItem
			updated.isDownloaded = true
			updated.localFileURL = matched.savedFileURL
			if let text = matched.textContent {
				updated.textContent = text
			}
			return updated
		}
	}

	private func clearActivePackageState() {
		activePackageId = nil
		senderAlias = nil
		savedItems = []
		downloadProgressFraction = nil
		screenState = .waiting
	}

	private func reportError(_ error: Error) {
		if let localizedError = error as? LocalizedError,
			let description = localizedError.errorDescription
		{
			errorMessage = description
			return
		}
		errorMessage = error.localizedDescription
	}
}
