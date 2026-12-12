package com.airship

import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.rustcore.mapFfiException
import com.airship.designsystem.AirShipLocalization
import uniffi.airship_ffi.FfiAirShipException
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.TransferModeOption
import com.airship.features.auth.AuthError
import com.airship.features.auth.AuthMode
import com.airship.features.send.formatReadyToSendSummary
import com.airship.features.send.formatSendActionTitle
import com.airship.features.settings.AppPermissionAction
import com.airship.features.settings.AppPermissionKind
import com.airship.features.settings.AppPermissionStatus
import com.airship.features.trustlist.SocialFilterTab
import com.airship.features.trustlist.TrustListConfirmationAction
import java.util.Locale
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AirShipLocalizationTest {

    @After
    fun tearDown() {
        AirShipLocalization.setLocaleForTesting(null)
    }

    @Test
    fun testAllSpanishTranslationsAreNonBlankAndPreserveFormatSpecifiers() {
        val specifierRegex = Regex("%[sd%]")
        AirShipLocalization.spanishTranslations.forEach { (english, spanish) ->
            assertTrue("Blank Spanish translation for '$english'", spanish.isNotBlank())
            val englishSpecifiers = specifierRegex.findAll(english).map { it.value }.toList()
            val spanishSpecifiers = specifierRegex.findAll(spanish).map { it.value }.toList()
            assertEquals(
                "Format specifiers mismatch for '$english'",
                englishSpecifiers,
                spanishSpecifiers
            )
        }
    }

    @Test
    fun testNavigationTransferAndAppearanceLabelsSwitchBetweenEnglishAndSpanish() {
        AirShipLocalization.setLocaleForTesting(Locale.ENGLISH)
        assertEquals("Transfer", AppNavigationTab.Transfer.title)
        assertEquals("Settings", AppNavigationTab.Settings.title)
        assertEquals("Send", TransferModeOption.Send.title)
        assertEquals("Receive", TransferModeOption.Receive.title)
        assertEquals("Light", AppearanceMode.Light.title)
        assertEquals("Dark", AppearanceMode.Dark.title)
        assertEquals("Send 1 Item", formatSendActionTitle(1))
        assertEquals("Send 3 Items", formatSendActionTitle(3))
        assertEquals("Ready to send 1 item", formatReadyToSendSummary(1))
        assertEquals("Ready to send 4 items", formatReadyToSendSummary(4))

        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es"))
        assertEquals("Transferir", AppNavigationTab.Transfer.title)
        assertEquals("Ajustes", AppNavigationTab.Settings.title)
        assertEquals("Enviar", TransferModeOption.Send.title)
        assertEquals("Recibir", TransferModeOption.Receive.title)
        assertEquals("Claro", AppearanceMode.Light.title)
        assertEquals("Oscuro", AppearanceMode.Dark.title)
        assertEquals("Enviar 1 elemento", formatSendActionTitle(1))
        assertEquals("Enviar 3 elementos", formatSendActionTitle(3))
        assertEquals("Listo para enviar 1 elemento", formatReadyToSendSummary(1))
        assertEquals("Listo para enviar 4 elementos", formatReadyToSendSummary(4))
    }

    @Test
    fun testAuthTrustListAndPermissionModelsLocalizeToSpanish() {
        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es"))

        assertEquals("Iniciar sesión", AuthMode.SignIn.title)
        assertEquals("Crear cuenta", AuthMode.CreateAccount.title)
        assertEquals(
            "La contraseña debe tener al menos 8 caracteres.",
            AuthError.WeakPassword(8).message
        )
        assertEquals(
            "No se encontró ninguna cuenta con este correo electrónico.",
            AuthError.AccountNotFound.message
        )
        assertEquals(
            "Este dominio de correo no existe o no puede recibir correos.",
            AuthError.EmailDomainNotFound.message
        )

        assertEquals("Todos", SocialFilterTab.All.title)
        assertEquals("De confianza", SocialFilterTab.Trusted.title)
        assertEquals("Cercanos", SocialFilterTab.Nearby.title)

        val addUserAction = TrustListConfirmationAction.AddUser("USER_BOB", "Bob")
        assertEquals("Añadir usuario a la lista de confianza", addUserAction.title)
        assertEquals("¿Añadir a Bob (USER_BOB) a tu lista de confianza?", addUserAction.message)

        val peer = PeerBridgeModel(
            identifier = "USER_BOB",
            displayAlias = "Bob",
            fingerprintHex = "a".repeat(64),
            isTrusted = false
        )
        val toggleAction = TrustListConfirmationAction.ToggleTrust(peer)
        assertEquals("¿Añadir a la lista de confianza?", toggleAction.title)
        assertEquals("Confiar", toggleAction.confirmButtonTitle)

        assertEquals("Cámara", AppPermissionKind.Camera.title)
        assertEquals("Fotos y archivos", AppPermissionKind.Files.title)
        assertEquals("Descubrimiento en red local", AppPermissionKind.LocalNetworkDiscovery.title)
        assertEquals("Idioma", AppPermissionKind.Language.title)
        assertEquals("Permitido", AppPermissionStatus.Authorized.badgeLabel)
        assertEquals("Permitir", AppPermissionAction.RequestAccess.buttonLabel)
        assertFalse(AirShipLocalization.isSpanish(Locale.ENGLISH))
        assertTrue(AirShipLocalization.isSpanish(Locale.forLanguageTag("es-ES")))
    }

    @Test
    fun testFfiEmptyPayloadMapsToLocalizedCoreBridgeError() {
        AirShipLocalization.setLocaleForTesting(Locale.ENGLISH)
        val englishMapped = mapFfiException(FfiAirShipException.EmptyPayload())
        assertTrue(englishMapped is CoreBridgeError.EmptyPayload)
        assertEquals("Payload cannot be empty.", englishMapped.message)

        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es"))
        val spanishMapped = mapFfiException(FfiAirShipException.EmptyPayload())
        assertTrue(spanishMapped is CoreBridgeError.EmptyPayload)
        assertEquals("El contenido no puede estar vacío.", spanishMapped.message)
    }
}
