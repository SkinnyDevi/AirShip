import AirShipCoreBindings
import AirShipTestSupport
import Foundation
import XCTest

@testable import AirShipCoreBridge
@testable import AirShipDesignSystem
@testable import AirShipDomain
@testable import FeatureAuth
@testable import FeatureSettings
@testable import FeatureTransfer
@testable import FeatureTrustList

private let supportedCatalogLocales = ["en", "es"]

private struct StringCatalogDocument: Decodable {
	let sourceLanguage: String
	let strings: [String: StringCatalogEntry]
}

private struct StringCatalogEntry: Decodable {
	let localizations: [String: StringCatalogLocalization]?
}

private struct StringCatalogLocalization: Decodable {
	let stringUnit: StringCatalogStringUnit?
	let variations: StringCatalogVariations?
}

private struct StringCatalogStringUnit: Decodable {
	let state: String
	let value: String
}

private struct StringCatalogVariations: Decodable {
	let plural: StringCatalogPluralVariations?
}

private struct StringCatalogLeafLocalization: Decodable {
	let stringUnit: StringCatalogStringUnit?
}

private struct StringCatalogPluralVariations: Decodable {
	let one: StringCatalogLeafLocalization?
	let other: StringCatalogLeafLocalization?
}

private func iosSourceRootURL(fromTestFile testFilePath: StaticString = #filePath) -> URL {
	URL(fileURLWithPath: "\(testFilePath)")
		.deletingLastPathComponent()
		.deletingLastPathComponent()
		.deletingLastPathComponent()
}

private func loadStringCatalog(at url: URL) throws -> StringCatalogDocument {
	let data = try Data(contentsOf: url)
	return try JSONDecoder().decode(StringCatalogDocument.self, from: data)
}

private func extractedFormatSpecifiers(from text: String) throws -> [String] {
	let regex = try NSRegularExpression(pattern: #"%(\d+\$)?(ll[du]|@|%)"#)
	let range = NSRange(text.startIndex..<text.endIndex, in: text)
	return regex.matches(in: text, range: range).compactMap { match in
		Range(match.range, in: text).map { String(text[$0]) }
	}.sorted()
}

private func resolvedValues(
	for localization: StringCatalogLocalization,
	key: String,
	locale: String,
	catalogName: String
) -> [String] {
	if let unit = localization.stringUnit {
		XCTAssertEqual(unit.state, "translated", "\(catalogName): \(key) [\(locale)]")
		XCTAssertFalse(unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
		return [unit.value]
	}
	guard let plural = localization.variations?.plural,
		let oneValue = plural.one?.stringUnit?.value,
		let otherValue = plural.other?.stringUnit?.value
	else {
		XCTFail("\(catalogName): \(key) [\(locale)] missing stringUnit or plural forms")
		return []
	}
	XCTAssertFalse(oneValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
	XCTAssertFalse(otherValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
	return [oneValue, otherValue]
}

private func assertFormatParity(
	sourceValues: [String],
	targetValues: [String],
	key: String,
	locale: String,
	catalogName: String
) throws {
	XCTAssertEqual(sourceValues.count, targetValues.count, "\(catalogName): \(key) [\(locale)]")
	for (sourceText, targetText) in zip(sourceValues, targetValues) {
		let sourceSpecs = try extractedFormatSpecifiers(from: sourceText)
		let targetSpecs = try extractedFormatSpecifiers(from: targetText)
		XCTAssertEqual(sourceSpecs, targetSpecs, "\(catalogName): \(key) [\(locale)] specifiers")
	}
}

private func assertCatalogCompleteness(
	_ catalog: StringCatalogDocument,
	supportedLocales: [String],
	catalogName: String
) throws {
	XCTAssertEqual(catalog.sourceLanguage, "en")
	for (key, entry) in catalog.strings {
		let localizations = try XCTUnwrap(entry.localizations, "\(catalogName): \(key)")
		let sourceLoc = try XCTUnwrap(localizations["en"], "\(catalogName): \(key) [en]")
		let sourceValues = resolvedValues(
			for: sourceLoc, key: key, locale: "en", catalogName: catalogName)
		for locale in supportedLocales where locale != "en" {
			let targetLoc = try XCTUnwrap(localizations[locale], "\(catalogName): \(key) [\(locale)]")
			let targetValues = resolvedValues(
				for: targetLoc, key: key, locale: locale, catalogName: catalogName)
			try assertFormatParity(
				sourceValues: sourceValues,
				targetValues: targetValues,
				key: key,
				locale: locale,
				catalogName: catalogName
			)
		}
	}
}

final class AirShipLocalizationTests: XCTestCase {
	private let englishLocale = Locale(identifier: "en")
	private let spanishLocale = Locale(identifier: "es")

	func testNavigationTabPreservesRawValuesAndLocalizesTitles() {
		XCTAssertEqual(NavigationTab.transfer.rawValue, "Transfer")
		XCTAssertEqual(NavigationTab.trustList.rawValue, "Users")
		XCTAssertEqual(NavigationTab.settings.rawValue, "Settings")

		XCTAssertEqual(AirShipLocalization.string("Transfer", locale: englishLocale), "Transfer")
		XCTAssertEqual(AirShipLocalization.string("Users", locale: englishLocale), "Users")
		XCTAssertEqual(AirShipLocalization.string("Settings", locale: englishLocale), "Settings")

		XCTAssertEqual(AirShipLocalization.string("Transfer", locale: spanishLocale), "Transferir")
		XCTAssertEqual(AirShipLocalization.string("Users", locale: spanishLocale), "Usuarios")
		XCTAssertEqual(AirShipLocalization.string("Settings", locale: spanishLocale), "Ajustes")
	}

	func testModeSwitchOptionPreservesRawValuesAndLocalizesTitles() {
		XCTAssertEqual(ModeSwitchOption.send.rawValue, "Send")
		XCTAssertEqual(ModeSwitchOption.receive.rawValue, "Receive")

		XCTAssertEqual(AirShipLocalization.string("Send", locale: englishLocale), "Send")
		XCTAssertEqual(AirShipLocalization.string("Receive", locale: englishLocale), "Receive")

		XCTAssertEqual(AirShipLocalization.string("Send", locale: spanishLocale), "Enviar")
		XCTAssertEqual(AirShipLocalization.string("Receive", locale: spanishLocale), "Recibir")
	}

	func testDisplayCopyResolvesEnglishAndSpanishTranslations() {
		XCTAssertFalse(UserSettingsDisplayCopy.guestAliasSectionTitle.isEmpty)
		XCTAssertFalse(UserSettingsDisplayCopy.signedInAliasSectionTitle.isEmpty)
		XCTAssertFalse(UserSettingsDisplayCopy.deviceNameUpdatedMessage.isEmpty)
		XCTAssertFalse(AuthFlowDisplayCopy.passwordResetSentMessage.isEmpty)

		XCTAssertEqual(
			AirShipLocalization.string("Local Device Alias", locale: spanishLocale),
			"Alias del dispositivo local"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Save Device Name", locale: spanishLocale),
			"Guardar nombre del dispositivo"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Password reset email sent. Check your inbox.",
				locale: spanishLocale
			),
			"Correo de restablecimiento de contraseña enviado. Revisa tu bandeja de entrada."
		)
		XCTAssertEqual(
			AirShipLocalization.string("Account deleted.", locale: spanishLocale),
			"Cuenta eliminada."
		)
	}

	func testFfiEmptyPayloadMapsToCoreBridgeEmptyPayload() {
		XCTAssertEqual(mapFfiError(FfiAirShipError.EmptyPayload), .emptyPayload)
		XCTAssertEqual(CoreBridgeError.emptyPayload.errorDescription, "Payload cannot be empty.")
	}

	func testErrorLocalizationResolvesEnglishAndSpanishTranslations() {
		let itemName = "archive.zip"
		XCTAssertEqual(
			AirShipLocalization.string("Payload cannot be empty.", locale: spanishLocale),
			"La carga útil no puede estar vacía."
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Integrity check failed for \(itemName)",
				locale: spanishLocale
			),
			"Error de verificación de integridad para archive.zip"
		)

		let minPasswordLength = 8
		XCTAssertEqual(
			AirShipLocalization.string(
				"Password must be at least \(minPasswordLength) characters.",
				locale: spanishLocale
			),
			"La contraseña debe tener al menos 8 caracteres."
		)
		XCTAssertEqual(
			AirShipLocalization.string("Sign in to sync your devices.", locale: spanishLocale),
			"Inicia sesión para sincronizar tus dispositivos."
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Unable to sync trusted contacts: \("timeout")",
				locale: spanishLocale
			),
			"No se pudieron sincronizar los contactos de confianza: timeout"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Device name cannot exceed \(64) bytes.", locale: spanishLocale),
			"El nombre del dispositivo no puede superar los 64 bytes."
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Unable to save account changes: \("disk")", locale: spanishLocale),
			"No se pudieron guardar los cambios de la cuenta: disk"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Camera is not available on this device.",
				locale: spanishLocale
			),
			"La cámara no está disponible en este dispositivo."
		)

		XCTAssertFalse((AuthError.authenticationRequired.errorDescription ?? "").isEmpty)
		XCTAssertEqual(
			AirShipLocalization.string(
				"No account found with this email address.",
				locale: spanishLocale
			),
			"No se encontró ninguna cuenta con este correo electrónico."
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"This email domain does not exist or cannot receive email.",
				locale: spanishLocale
			),
			"Este dominio de correo no existe o no puede recibir correos."
		)
		XCTAssertFalse((DeviceRegistryError.authenticationRequired.errorDescription ?? "").isEmpty)
		XCTAssertFalse((TrustedContactsError.invalidPeerIdentifier.errorDescription ?? "").isEmpty)
		XCTAssertFalse((UserAccountValidationError.invalidAvatarEmoji.errorDescription ?? "").isEmpty)
		XCTAssertFalse(
			(UserAccountStorageError.accountDeletionFailed("test").errorDescription ?? "").isEmpty)
		XCTAssertFalse((AttachmentStagingError.emptyTextSnippet.errorDescription ?? "").isEmpty)
	}

	func testPluralizedPackageCountsResolveInEnglishAndSpanish() {
		XCTAssertEqual(
			AirShipLocalization.string("Ready to send \(1) items", locale: englishLocale),
			"Ready to send 1 item"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Ready to send \(3) items", locale: englishLocale),
			"Ready to send 3 items"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Ready to send \(1) items", locale: spanishLocale),
			"Listo para enviar 1 elemento"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Ready to send \(3) items", locale: spanishLocale),
			"Listo para enviar 3 elementos"
		)

		XCTAssertEqual(
			AirShipLocalization.string("Send \(1) Items", locale: englishLocale),
			"Send 1 Item"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Send \(4) Items", locale: spanishLocale),
			"Enviar 4 elementos"
		)
	}

	func testPhase4PermissionsAppearanceTrustListAndNetworkLocalization() {
		XCTAssertEqual(
			AirShipLocalization.string("Language", locale: englishLocale),
			"Language"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Language", locale: spanishLocale),
			"Idioma"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Auto", locale: spanishLocale),
			"Automático"
		)
		XCTAssertEqual(
			AirShipLocalization.string("Trusted", locale: spanishLocale),
			"De confianza"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Add \("alice-123") to your trust list?",
				locale: spanishLocale
			),
			"¿Añadir a alice-123 a tu Lista de confianza?"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"Reconnecting Local Network (Attempt \(2))...",
				locale: spanishLocale
			),
			"Reconectando red local (intento 2)..."
		)
		XCTAssertEqual(
			AirShipLocalization.string("Sending \(50)%...", locale: spanishLocale),
			"Enviando 50%..."
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"receive.alert.transferCancelledTitle",
				defaultValue: "Transfer Cancelled",
				locale: englishLocale
			),
			"Transfer Cancelled"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"receive.alert.transferCancelledTitle",
				defaultValue: "Transfer Cancelled",
				locale: spanishLocale
			),
			"Transferencia cancelada"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"peerRadar.accessibility.myDevice",
				defaultValue: "my device",
				locale: spanishLocale
			),
			"mi dispositivo"
		)
		XCTAssertEqual(
			AirShipLocalization.string(
				"localNetwork.resetIdentity.dialogTitle",
				defaultValue: "Reset Identity Certificate?",
				locale: spanishLocale
			),
			"¿Restablecer certificado de identidad?"
		)
	}

	func testLocalizableCatalogCompletenessAndSpecifierParity() throws {
		let catalogURL = iosSourceRootURL()
			.appendingPathComponent("Domain")
			.appendingPathComponent("Resources")
			.appendingPathComponent("Localizable.xcstrings")
		let catalog = try loadStringCatalog(at: catalogURL)
		XCTAssertFalse(catalog.strings.isEmpty)
		try assertCatalogCompleteness(
			catalog,
			supportedLocales: supportedCatalogLocales,
			catalogName: "Localizable.xcstrings"
		)
	}

	func testInfoPlistCatalogCoversAllRequiredUsageDescriptions() throws {
		let catalogURL = iosSourceRootURL().appendingPathComponent("InfoPlist.xcstrings")
		let catalog = try loadStringCatalog(at: catalogURL)
		let requiredKeys = [
			"NSBluetoothAlwaysUsageDescription",
			"NSCameraUsageDescription",
			"NSLocalNetworkUsageDescription",
			"NSPhotoLibraryUsageDescription",
		]
		for requiredKey in requiredKeys {
			XCTAssertNotNil(catalog.strings[requiredKey], "Missing \(requiredKey)")
		}
		try assertCatalogCompleteness(
			catalog,
			supportedLocales: supportedCatalogLocales,
			catalogName: "InfoPlist.xcstrings"
		)
	}

	func testModuleBundleIncludesCompiledEnglishAndSpanishTables() {
		let bundle = AirShipLocalization.bundle
		XCTAssertTrue(bundle.localizations.contains("en"))
		XCTAssertTrue(bundle.localizations.contains("es"))
		XCTAssertNotNil(
			bundle.path(
				forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "en")
		)
		XCTAssertNotNil(
			bundle.path(
				forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "es")
		)
	}

	func testPreferredLocaleFollowsPerAppPreferredLanguagesWhenAppSupportsMultipleLocalizations() {
		let appLocalizations = ["en", "es", "Base"]
		XCTAssertEqual(
			AirShipLocalization.preferredLocale(
				preferredLanguages: ["es-ES", "en-US"],
				mainBundleLocalizations: appLocalizations
			).identifier,
			"es"
		)
		XCTAssertEqual(
			AirShipLocalization.preferredLocale(
				preferredLanguages: ["es-419", "en-US"],
				mainBundleLocalizations: appLocalizations
			).identifier,
			"es"
		)
		XCTAssertEqual(
			AirShipLocalization.preferredLocale(
				preferredLanguages: ["en-US", "es-ES"],
				mainBundleLocalizations: appLocalizations
			).identifier,
			"en"
		)
		XCTAssertEqual(
			AirShipLocalization.preferredLocale(
				preferredLanguages: ["es-ES", "en-US"],
				mainBundleLocalizations: ["en"]
			).identifier,
			"en"
		)
	}
}
