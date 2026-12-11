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
}
