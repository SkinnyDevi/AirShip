import AirShipCoreBindings
import Foundation
import XCTest

@testable import AirShipKit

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
				"Add \("Alice") (\("alice-123")) to your trust list?",
				locale: spanishLocale
			),
			"¿Añadir a Alice (alice-123) a tu Lista de confianza?"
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
}
