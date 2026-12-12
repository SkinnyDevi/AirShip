package com.airship

import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.rustcore.mapFfiException
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.TransferModeOption
import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
import com.airship.designsystem.radarPeerDisplayLabel
import com.airship.features.auth.AuthError
import com.airship.features.auth.AuthMode
import com.airship.features.send.formatReadyToSendSummary
import com.airship.features.send.formatSendActionTitle
import com.airship.features.settings.AppPermissionAction
import com.airship.features.settings.AppPermissionKind
import com.airship.features.settings.AppPermissionStatus
import com.airship.features.trustlist.SocialFilterTab
import com.airship.features.trustlist.TrustListConfirmationAction
import com.skdvcsm.airship.R
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uniffi.airship_ffi.FfiAirShipException

class AirShipLocalizationTest {

    private fun locateResDirectory(): File? = listOf(
        File("src/main/res"),
        File("app/src/main/res"),
        File("src/android/app/src/main/res")
    ).firstOrNull { it.isDirectory }

    private fun parseStringsXml(xmlFile: File): Map<String, String> {
        val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(xmlFile)
        val nodes = document.getElementsByTagName("string")
        val parsed = LinkedHashMap<String, String>(nodes.length)
        for (index in 0 until nodes.length) {
            val element = nodes.item(index)
            val name = element.attributes?.getNamedItem("name")?.nodeValue ?: continue
            parsed[name] = element.textContent ?: ""
        }
        return parsed
    }

    @Test
    fun testAllXmlLocaleFilesContainAllBaseKeysAndPreserveFormatSpecifiers() {
        val resDir = locateResDirectory()
        assertNotNull("Could not locate Android res directory", resDir)
        val defaultXml = File(resDir!!, "values/strings.xml")
        assertTrue("Missing default values/strings.xml", defaultXml.isFile)

        val defaultMap = parseStringsXml(defaultXml)
        assertTrue(defaultMap.isNotEmpty())
        defaultMap.forEach { (key, value) ->
            assertTrue("Blank value for '$key' in values/strings.xml", value.isNotBlank())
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
            val localeMap = parseStringsXml(File(localeDir, "strings.xml"))
            defaultMap.forEach { (xmlName, baseValue) ->
                val localizedValue = localeMap[xmlName]
                assertNotNull(
                    "Missing '$xmlName' in ${localeDir.name}/strings.xml",
                    localizedValue
                )
                assertTrue(
                    "Blank translation for '$xmlName' in ${localeDir.name}/strings.xml",
                    localizedValue!!.isNotBlank()
                )
                assertEquals(
                    "Format specifiers mismatch for '$xmlName' in ${localeDir.name}/strings.xml",
                    normalizedSpecifiers(baseValue),
                    normalizedSpecifiers(localizedValue)
                )
            }
        }
    }

    @Test
    fun testNavigationTransferAndAppearanceLabelsBindExpectedResources() {
        assertEquals(R.string.tab_transfer, AppNavigationTab.Transfer.titleRes)
        assertEquals(R.string.tab_social, AppNavigationTab.TrustList.titleRes)
        assertEquals(R.string.tab_settings, AppNavigationTab.Settings.titleRes)
        assertEquals(R.string.mode_send, TransferModeOption.Send.titleRes)
        assertEquals(R.string.mode_receive, TransferModeOption.Receive.titleRes)
        assertEquals(R.string.airship_auto, AppearanceMode.Auto.titleRes)
        assertEquals(R.string.airship_light, AppearanceMode.Light.titleRes)
        assertEquals(R.string.airship_dark, AppearanceMode.Dark.titleRes)
        assertEquals(UiText.Resource(R.string.airship_send_1_item), formatSendActionTitle(1))
        assertEquals(UiText.Resource(R.string.airship_send_num_items, 3), formatSendActionTitle(3))
        assertEquals(UiText.Resource(R.string.airship_ready_to_send_1_item), formatReadyToSendSummary(1))
        assertEquals(UiText.Resource(R.string.airship_ready_to_send_num_items, 4), formatReadyToSendSummary(4))
    }

    @Test
    fun testAuthTrustListAndPermissionModelsBindExpectedResources() {
        assertEquals(R.string.airship_sign_in, AuthMode.SignIn.titleRes)
        assertEquals(R.string.airship_create_account, AuthMode.CreateAccount.titleRes)
        assertEquals(UiText.Resource(R.string.airship_invalid_email_or_password), AuthError.InvalidCredentials.uiText)
        assertEquals(
            UiText.Resource(R.string.airship_password_must_be_at_least_num_characters, 8),
            AuthError.WeakPassword(8).uiText
        )

        assertEquals(R.string.airship_all, SocialFilterTab.All.titleRes)
        assertEquals(R.string.airship_trusted, SocialFilterTab.Trusted.titleRes)
        assertEquals(R.string.airship_nearby, SocialFilterTab.Nearby.titleRes)

        val addUserAction = TrustListConfirmationAction.AddUser("USER_1", "Alice")
        assertEquals(UiText.Resource(R.string.airship_add_user_to_trust_list), addUserAction.title)
        assertEquals(
            UiText.Resource(R.string.airship_add_str_str_to_your_trust_list, "Alice", "USER_1"),
            addUserAction.message
        )

        val peer = PeerBridgeModel("USER_2", "Bob", "0".repeat(64), isTrusted = false)
        val toggleAction = TrustListConfirmationAction.ToggleTrust(peer)
        assertEquals(UiText.Resource(R.string.airship_add_to_trust_list), toggleAction.title)
        assertEquals(
            UiText.Resource(R.string.airship_incoming_packages_from_str_str_will_be_downloade, "Bob", "USER_2"),
            toggleAction.message
        )

        assertEquals(R.string.airship_camera, AppPermissionKind.Camera.titleRes)
        assertEquals(R.string.airship_photos_files, AppPermissionKind.Files.titleRes)
        assertEquals(R.string.airship_local_network_discovery, AppPermissionKind.LocalNetworkDiscovery.titleRes)
        assertEquals(R.string.airship_language, AppPermissionKind.Language.titleRes)
        assertEquals(R.string.airship_allowed, AppPermissionStatus.Authorized.badgeLabelRes)
        assertEquals(R.string.airship_allow, AppPermissionAction.RequestAccess.buttonLabelRes)
    }

    @Test
    fun testNetworkStatesCoreBridgeErrorsAndRawErrorMapper() {
        assertEquals(UiText.Resource(R.string.airship_starting_local_network), NetworkInterfaceState.Starting.statusText)
        assertEquals(UiText.Resource(R.string.airship_wi_fi_hotspot_lan_active), NetworkInterfaceState.Active.statusText)
        assertEquals(UiText.Resource(R.string.airship_waiting_for_wi_fi_or_hotspot), NetworkInterfaceState.WaitingForWifi.statusText)
        assertEquals(
            UiText.Resource(R.string.airship_reconnecting_local_network_attempt_num, 2),
            NetworkInterfaceState.Reconnecting(2).statusText
        )
        assertEquals(
            UiText.Resource(
                R.string.airship_network_error_str,
                UiText.Resource(R.string.airship_connection_lost_with_peer_please_try_again)
            ),
            NetworkInterfaceState.Failed("Broken pipe", isRecoverable = true).statusText
        )
        assertEquals(UiText.Resource(R.string.airship_stopped), NetworkInterfaceState.Stopped.statusText)

        assertEquals(
            UiText.Resource(R.string.airship_the_transfer_was_cancelled_by_the_sender),
            localizeRawErrorText("The transfer was cancelled by the sender.")
        )
        assertEquals(
            UiText.Resource(
                R.string.airship_transfer_rejected_str,
                UiText.Resource(R.string.airship_declined_by_user)
            ),
            localizeRawErrorText("Transfer rejected: Declined by user")
        )
        assertEquals(
            UiText.Resource(R.string.airship_peer_not_found_str, "USER_1"),
            localizeRawErrorText("Peer not found: USER_1")
        )
        assertEquals(
            UiText.Resource(R.string.airship_payload_cannot_be_empty),
            CoreBridgeError.EmptyPayload().uiText
        )
        assertEquals(
            UiText.Resource(R.string.airship_connection_lost_with_peer_please_try_again),
            mapFfiException(FfiAirShipException.TransferFailed("Broken pipe")).uiText
        )

        val unresolved = PeerBridgeModel("USER_9", "   ", "0".repeat(64), isTrusted = false)
        assertEquals(UiText.Resource(R.string.airship_loading), radarPeerDisplayLabel(unresolved))
    }
}
