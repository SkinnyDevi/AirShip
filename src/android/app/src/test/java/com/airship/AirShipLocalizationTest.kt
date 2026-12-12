package com.airship

import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.rustcore.mapFfiException
import com.airship.designsystem.AirShipLocalization
import com.airship.designsystem.radarPeerDisplayLabel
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
import java.io.File
import java.util.Locale
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AirShipLocalizationTest {

    @After
    fun tearDown() {
        AirShipLocalization.setLocaleForTesting(null)
        AirShipLocalization.updateAppLocale(null)
        AirShipLocalization.bindResources(null)
    }

    @Test
    fun testAllXmlLocaleFilesContainAllRegisteredKeysAndPreserveFormatSpecifiers() {
        val resDir = AirShipLocalization.locateResDirectory()
        assertNotNull("Could not locate Android res directory", resDir)
        val defaultXml = File(resDir!!, "values/strings.xml")
        assertTrue("Missing default values/strings.xml", defaultXml.isFile)

        val defaultMap = AirShipLocalization.loadXmlStringsForDirectory(defaultXml)
        val registeredNames = AirShipLocalization.registeredResourceNames()
        assertTrue(registeredNames.isNotEmpty())

        registeredNames.forEach { (englishKey, xmlName) ->
            assertTrue(
                "Missing '$xmlName' (for '$englishKey') in values/strings.xml",
                defaultMap.containsKey(xmlName)
            )
            assertTrue(
                "Blank value for '$xmlName' in values/strings.xml",
                defaultMap[xmlName].orEmpty().isNotBlank()
            )
        }

        val localeDirs = resDir.listFiles { file ->
            file.isDirectory && file.name.startsWith("values-") && File(file, "strings.xml").isFile
        }.orEmpty()
        assertTrue("Expected at least one values-<lang> directory", localeDirs.isNotEmpty())

        val specifierRegex = Regex("%(?:\\d+\\$)?[sd%]")
        fun normalizedSpecifiers(value: String): List<String> =
            specifierRegex.findAll(value)
                .map { it.value.replace(Regex("^%\\d+\\$"), "%") }
                .toList()

        localeDirs.forEach { localeDir ->
            val localeMap = AirShipLocalization.loadXmlStringsForDirectory(File(localeDir, "strings.xml"))
            registeredNames.forEach { (englishKey, xmlName) ->
                val localizedValue = localeMap[xmlName]
                assertNotNull(
                    "Missing '$xmlName' (for '$englishKey') in ${localeDir.name}/strings.xml",
                    localizedValue
                )
                assertTrue(
                    "Blank translation for '$xmlName' in ${localeDir.name}/strings.xml",
                    localizedValue!!.isNotBlank()
                )
                val baseSpecs = normalizedSpecifiers(defaultMap.getValue(xmlName))
                val localizedSpecs = normalizedSpecifiers(localizedValue)
                assertEquals(
                    "Format specifiers mismatch for '$xmlName' in ${localeDir.name}/strings.xml",
                    baseSpecs,
                    localizedSpecs
                )
            }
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

    @Test
    fun testNetworkStateStatusDescriptionsLocalizeBetweenEnglishAndSpanish() {
        AirShipLocalization.setLocaleForTesting(Locale.ENGLISH)
        assertEquals("Starting Local Network...", NetworkInterfaceState.Starting.statusDescription)
        assertEquals("Wi-Fi / Hotspot LAN Active", NetworkInterfaceState.Active.statusDescription)
        assertEquals("Waiting for Wi-Fi or Hotspot", NetworkInterfaceState.WaitingForWifi.statusDescription)
        assertEquals(
            "Reconnecting Local Network (Attempt 2)...",
            NetworkInterfaceState.Reconnecting(2).statusDescription
        )
        assertEquals(
            "Network Error: Connection lost with peer. Please try again.",
            NetworkInterfaceState.Failed("Broken pipe", isRecoverable = true).statusDescription
        )
        assertEquals("Stopped", NetworkInterfaceState.Stopped.statusDescription)

        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es"))
        assertEquals("Iniciando red local...", NetworkInterfaceState.Starting.statusDescription)
        assertEquals("Red local Wi-Fi / Zona Wi-Fi activa", NetworkInterfaceState.Active.statusDescription)
        assertEquals("Esperando Wi-Fi o Zona Wi-Fi", NetworkInterfaceState.WaitingForWifi.statusDescription)
        assertEquals(
            "Reconectando red local (intento 2)...",
            NetworkInterfaceState.Reconnecting(2).statusDescription
        )
        assertEquals(
            "Error de red: Se perdió la conexión con el dispositivo. Inténtalo de nuevo.",
            NetworkInterfaceState.Failed("Broken pipe", isRecoverable = true).statusDescription
        )
        assertEquals("Detenido", NetworkInterfaceState.Stopped.statusDescription)
    }

    @Test
    fun testLocalizeErrorMessageTranslatesPrefixedAndLowLevelErrors() {
        AirShipLocalization.setLocaleForTesting(Locale.ENGLISH)
        assertEquals(
            "The transfer was cancelled by the sender.",
            AirShipLocalization.localizeErrorMessage("The transfer was cancelled by the sender.")
        )
        assertEquals(
            "Transfer rejected: Declined by user",
            AirShipLocalization.localizeErrorMessage("Transfer rejected: Declined by user")
        )

        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es"))
        assertEquals(
            "La transferencia fue cancelada por el remitente.",
            AirShipLocalization.localizeErrorMessage("The transfer was cancelled by the sender.")
        )
        assertEquals(
            "Transferencia rechazada: Rechazado por el usuario",
            AirShipLocalization.localizeErrorMessage("Transfer rejected: Declined by user")
        )
        assertEquals(
            "Error en la transferencia: Se perdió la conexión con el dispositivo. Inténtalo de nuevo.",
            AirShipLocalization.localizeErrorMessage("Transfer failed: Broken pipe")
        )
        assertEquals(
            "Dispositivo no encontrado: USER_1",
            AirShipLocalization.localizeErrorMessage("Peer not found: USER_1")
        )
    }

    @Test
    fun testUpdateAppLocaleOverridesSystemLocaleAndResetsCleanly() {
        AirShipLocalization.updateAppLocale(Locale.forLanguageTag("es"))
        assertEquals(
            "Ajustes",
            AirShipLocalization.string("Settings", AirShipLocalization.activeLocale(systemLocale = Locale.ENGLISH))
        )

        AirShipLocalization.updateAppLocale(Locale.ENGLISH)
        assertEquals(
            "Settings",
            AirShipLocalization.string("Settings", AirShipLocalization.activeLocale(systemLocale = Locale.forLanguageTag("es")))
        )

        AirShipLocalization.updateAppLocale(null)
        assertEquals(
            "Ajustes",
            AirShipLocalization.string("Settings", AirShipLocalization.activeLocale(systemLocale = Locale.forLanguageTag("es")))
        )
    }

    @Test
    fun testRadarPeerDisplayLabelLocalizesLoadingPlaceholder() {
        val unresolved = PeerBridgeModel("USER_2", "   ", "0".repeat(64), false)

        AirShipLocalization.setLocaleForTesting(Locale.ENGLISH)
        assertEquals("Loading...", radarPeerDisplayLabel(unresolved))

        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es"))
        assertEquals("Cargando...", radarPeerDisplayLabel(unresolved))
    }

    @Test
    fun testRegionalAndUnsupportedLocalesResolveAndFallbackCleanly() {
        AirShipLocalization.setLocaleForTesting(Locale.forLanguageTag("es-MX"))
        assertEquals("Ajustes", AirShipLocalization.string("Settings"))
        assertEquals("Transferir", AppNavigationTab.Transfer.title)

        AirShipLocalization.setLocaleForTesting(Locale.FRENCH)
        assertEquals("Settings", AirShipLocalization.string("Settings"))
        assertEquals("Transfer", AppNavigationTab.Transfer.title)

        AirShipLocalization.setLocaleForTesting(Locale.JAPANESE)
        assertEquals("Settings", AirShipLocalization.string("Settings"))
    }
}
