package com.airship.designsystem

import android.content.res.Resources
import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import com.skdvcsm.airship.R
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import javax.xml.parsers.DocumentBuilderFactory

object AirShipLocalization {
    private data class StringResourceEntry(
        @param:StringRes val resId: Int,
        val xmlName: String
    )

    @Volatile
    private var appResources: Resources? = null

    @Volatile
    private var configuredAppLocale: Locale? = null

    @Volatile
    private var overrideLocaleForTesting: Locale? = null

    private val xmlCacheByDirectory = ConcurrentHashMap<String, Map<String, String>>()

    fun bindResources(resources: Resources?) {
        appResources = resources
        val primaryLocale = resources?.configuration?.locales?.takeIf { !it.isEmpty }?.get(0)
        if (primaryLocale != null || resources == null) {
            configuredAppLocale = primaryLocale
        }
    }

    fun setLocaleForTesting(locale: Locale?) {
        overrideLocaleForTesting = locale
    }

    fun updateAppLocale(locale: Locale?) {
        configuredAppLocale = locale
    }

    fun activeLocale(systemLocale: Locale = Locale.getDefault()): Locale =
        overrideLocaleForTesting ?: configuredAppLocale ?: systemLocale

    internal fun resolveComposeLocale(configurationLocale: Locale): Locale =
        overrideLocaleForTesting ?: configurationLocale

    fun registeredResourceNames(): Map<String, String> =
        resourceEntries.mapValues { (_, entry) -> entry.xmlName }

    fun string(
        english: String,
        locale: Locale = activeLocale(),
        resources: Resources? = appResources
    ): String {
        val entry = resourceEntries[english] ?: return english
        if (overrideLocaleForTesting == null && resources != null) {
            try {
                return resources.getString(entry.resId)
            } catch (_: Resources.NotFoundException) {
                // Fall back to XML lookup or canonical key
            }
        }
        val xmlStrings = loadXmlStringsForLocale(locale)
        return xmlStrings[entry.xmlName] ?: english
    }

    fun format(
        englishFormat: String,
        vararg args: Any,
        locale: Locale = activeLocale(),
        resources: Resources? = appResources
    ): String {
        val template = string(englishFormat, locale, resources)
        return String.format(locale, template, *args)
    }

    fun localizeErrorMessage(
        rawMessage: String,
        locale: Locale = activeLocale(),
        resources: Resources? = appResources
    ): String {
        if (rawMessage.isBlank()) return rawMessage
        if (resourceEntries.containsKey(rawMessage)) {
            return string(rawMessage, locale, resources)
        }

        val prefixFormats = listOf(
            "Transfer rejected: " to "Transfer rejected: %s",
            "Transfer failed: " to "Transfer failed: %s",
            "Local network unavailable: " to "Local network unavailable: %s",
            "Invalid payload: " to "Invalid payload: %s",
            "Network Error: " to "Network Error: %s"
        )
        for ((prefix, formatKey) in prefixFormats) {
            if (rawMessage.startsWith(prefix)) {
                val detail = rawMessage.removePrefix(prefix)
                return format(
                    formatKey,
                    localizeErrorMessage(detail, locale, resources),
                    locale = locale,
                    resources = resources
                )
            }
        }
        if (rawMessage.startsWith("Peer not found: ")) {
            val peerId = rawMessage.removePrefix("Peer not found: ")
            return format("Peer not found: %s", peerId, locale = locale, resources = resources)
        }

        val lower = rawMessage.lowercase(Locale.ROOT)
        if (
            "broken pipe" in lower ||
            "connection reset" in lower ||
            "socket closed" in lower ||
            "connection abort" in lower ||
            "unexpected end of stream" in lower
        ) {
            return string("Connection lost with peer. Please try again.", locale, resources)
        }
        if (
            "connection refused" in lower ||
            "no route to host" in lower ||
            "network is unreachable" in lower
        ) {
            return string("Unable to connect to peer on Wi-Fi.", locale, resources)
        }
        if ("timed out" in lower || "timeout" in lower) {
            return string("Connection timed out.", locale, resources)
        }
        return rawMessage
    }

    internal fun locateResDirectory(): File? {
        val candidates = listOf(
            File("src/main/res"),
            File("app/src/main/res"),
            File("src/android/app/src/main/res")
        )
        return candidates.firstOrNull { it.isDirectory }
    }

    internal fun loadXmlStringsForLocale(locale: Locale): Map<String, String> {
        val resDir = locateResDirectory() ?: return emptyMap()
        val defaultMap = loadXmlStringsForDirectory(File(resDir, "values/strings.xml"))
        val language = locale.language.lowercase(Locale.ROOT)
        if (language.isBlank() || language == "en") {
            return defaultMap
        }
        val country = locale.country.uppercase(Locale.ROOT)
        val candidateDirs = buildList {
            if (country.isNotBlank()) add("values-$language-r$country")
            add("values-$language")
        }
        for (dirName in candidateDirs) {
            val file = File(resDir, "$dirName/strings.xml")
            if (file.isFile) {
                val localized = loadXmlStringsForDirectory(file)
                return if (localized.isEmpty()) defaultMap else defaultMap + localized
            }
        }
        return defaultMap
    }

    internal fun loadXmlStringsForDirectory(xmlFile: File): Map<String, String> {
        if (!xmlFile.isFile) return emptyMap()
        return xmlCacheByDirectory.getOrPut(xmlFile.canonicalPath) {
            parseStringsXml(xmlFile)
        }
    }

    private fun parseStringsXml(xmlFile: File): Map<String, String> {
        val factory = DocumentBuilderFactory.newInstance()
        val builder = factory.newDocumentBuilder()
        val document = builder.parse(xmlFile)
        val nodes = document.getElementsByTagName("string")
        val parsed = LinkedHashMap<String, String>(nodes.length)
        for (index in 0 until nodes.length) {
            val element = nodes.item(index)
            val nameAttr = element.attributes?.getNamedItem("name")?.nodeValue ?: continue
            val rawText = element.textContent ?: ""
            parsed[nameAttr] = unescapeAndroidXmlString(rawText)
        }
        return parsed
    }

    private fun unescapeAndroidXmlString(raw: String): String {
        val builder = StringBuilder(raw.length)
        var index = 0
        while (index < raw.length) {
            val current = raw[index]
            if (current == '\\' && index + 1 < raw.length) {
                when (val next = raw[index + 1]) {
                    '\'', '"', '\\' -> {
                        builder.append(next)
                        index += 2
                    }
                    'n' -> {
                        builder.append('\n')
                        index += 2
                    }
                    't' -> {
                        builder.append('\t')
                        index += 2
                    }
                    else -> {
                        builder.append(current)
                        index += 1
                    }
                }
            } else {
                builder.append(current)
                index += 1
            }
        }
        return builder.toString()
    }

    private val resourceEntries: Map<String, StringResourceEntry> = mapOf(
        "Transfer" to StringResourceEntry(R.string.tab_transfer, "tab_transfer"),
        "Social" to StringResourceEntry(R.string.tab_social, "tab_social"),
        "Settings" to StringResourceEntry(R.string.tab_settings, "tab_settings"),
        "Send" to StringResourceEntry(R.string.mode_send, "mode_send"),
        "Receive" to StringResourceEntry(R.string.mode_receive, "mode_receive"),
        "Auto" to StringResourceEntry(R.string.airship_auto, "airship_auto"),
        "Light" to StringResourceEntry(R.string.airship_light, "airship_light"),
        "Dark" to StringResourceEntry(R.string.airship_dark, "airship_dark"),
        "Appearance" to StringResourceEntry(R.string.airship_appearance, "airship_appearance"),
        "Language" to StringResourceEntry(R.string.airship_language, "airship_language"),
        "Your Identity" to StringResourceEntry(R.string.your_identity, "your_identity"),
        "Create your package" to StringResourceEntry(R.string.airship_create_your_package, "airship_create_your_package"),
        "Photos" to StringResourceEntry(R.string.airship_photos, "airship_photos"),
        "Camera" to StringResourceEntry(R.string.airship_camera, "airship_camera"),
        "Files" to StringResourceEntry(R.string.airship_files, "airship_files"),
        "Text" to StringResourceEntry(R.string.airship_text, "airship_text"),
        "No files selected" to StringResourceEntry(R.string.airship_no_files_selected, "airship_no_files_selected"),
        "Send 1 Item" to StringResourceEntry(R.string.airship_send_1_item, "airship_send_1_item"),
        "Send %d Items" to StringResourceEntry(R.string.airship_send_num_items, "airship_send_num_items"),
        "Send Package" to StringResourceEntry(R.string.airship_send_package, "airship_send_package"),
        "Remove" to StringResourceEntry(R.string.airship_remove, "airship_remove"),
        "Cancel" to StringResourceEntry(R.string.airship_cancel, "airship_cancel"),
        "Add Text" to StringResourceEntry(R.string.airship_add_text, "airship_add_text"),
        "Type or paste text to share..." to StringResourceEntry(R.string.airship_type_or_paste_text_to_share, "airship_type_or_paste_text_to_share"),
        "Paste" to StringResourceEntry(R.string.airship_paste, "airship_paste"),
        "Select Recipient" to StringResourceEntry(R.string.airship_select_recipient, "airship_select_recipient"),
        "Back" to StringResourceEntry(R.string.airship_back, "airship_back"),
        "Refresh peers" to StringResourceEntry(R.string.airship_refresh_peers, "airship_refresh_peers"),
        "Ready to send 1 item" to StringResourceEntry(R.string.airship_ready_to_send_1_item, "airship_ready_to_send_1_item"),
        "Ready to send %d items" to StringResourceEntry(R.string.airship_ready_to_send_num_items, "airship_ready_to_send_num_items"),
        "Radar View" to StringResourceEntry(R.string.airship_radar_view, "airship_radar_view"),
        "Scan Again" to StringResourceEntry(R.string.airship_scan_again, "airship_scan_again"),
        "Scanning..." to StringResourceEntry(R.string.airship_scanning, "airship_scanning"),
        "No nearby users found" to StringResourceEntry(R.string.airship_no_nearby_users_found, "airship_no_nearby_users_found"),
        "Make sure recipients are on the same Wi-Fi network." to StringResourceEntry(R.string.airship_make_sure_recipients_are_on_the_same_wi_fi_netwo, "airship_make_sure_recipients_are_on_the_same_wi_fi_netwo"),
        "Searching for nearby users..." to StringResourceEntry(R.string.airship_searching_for_nearby_users, "airship_searching_for_nearby_users"),
        "Tap a nearby user to send" to StringResourceEntry(R.string.airship_tap_a_nearby_user_to_send, "airship_tap_a_nearby_user_to_send"),
        "Connecting to recipient..." to StringResourceEntry(R.string.airship_connecting_to_recipient, "airship_connecting_to_recipient"),
        "Waiting for recipient approval..." to StringResourceEntry(R.string.airship_waiting_for_recipient_approval, "airship_waiting_for_recipient_approval"),
        "Sending package (%d%%)..." to StringResourceEntry(R.string.airship_sending_package_num, "airship_sending_package_num"),
        "Finishing transfer..." to StringResourceEntry(R.string.airship_finishing_transfer, "airship_finishing_transfer"),
        "Sending package..." to StringResourceEntry(R.string.airship_sending_package, "airship_sending_package"),
        "Cancel Transfer" to StringResourceEntry(R.string.airship_cancel_transfer, "airship_cancel_transfer"),
        "Package Sent!" to StringResourceEntry(R.string.airship_package_sent, "airship_package_sent"),
        "Done" to StringResourceEntry(R.string.airship_done, "airship_done"),
        "Send Again" to StringResourceEntry(R.string.airship_send_again, "airship_send_again"),
        "Transfer Rejected" to StringResourceEntry(R.string.airship_transfer_rejected, "airship_transfer_rejected"),
        "Transfer Error" to StringResourceEntry(R.string.airship_transfer_error, "airship_transfer_error"),
        "OK" to StringResourceEntry(R.string.airship_ok, "airship_ok"),
        "Refresh" to StringResourceEntry(R.string.airship_refresh, "airship_refresh"),
        "Searching..." to StringResourceEntry(R.string.airship_searching, "airship_searching"),
        "Copy" to StringResourceEntry(R.string.airship_copy, "airship_copy"),
        "Copied" to StringResourceEntry(R.string.airship_copied, "airship_copied"),
        "Your device:" to StringResourceEntry(R.string.airship_your_device, "airship_your_device"),
        "Make sure devices are on the same Wi-Fi network." to StringResourceEntry(R.string.airship_make_sure_devices_are_on_the_same_wi_fi_network, "airship_make_sure_devices_are_on_the_same_wi_fi_network"),
        "Waiting for your package..." to StringResourceEntry(R.string.airship_waiting_for_your_package, "airship_waiting_for_your_package"),
        "Package Received!" to StringResourceEntry(R.string.airship_package_received, "airship_package_received"),
        "From %s" to StringResourceEntry(R.string.airship_from_str, "airship_from_str"),
        "Download All" to StringResourceEntry(R.string.airship_download_all, "airship_download_all"),
        "Decline" to StringResourceEntry(R.string.airship_decline, "airship_decline"),
        "All Items Saved!" to StringResourceEntry(R.string.airship_all_items_saved, "airship_all_items_saved"),
        "Saved to Downloads › AirShip" to StringResourceEntry(R.string.airship_saved_to_downloads_airship, "airship_saved_to_downloads_airship"),
        "Transfer Cancelled" to StringResourceEntry(R.string.airship_transfer_cancelled, "airship_transfer_cancelled"),
        "Downloading package (%d%%)..." to StringResourceEntry(R.string.airship_downloading_package_num, "airship_downloading_package_num"),
        "Downloading package..." to StringResourceEntry(R.string.airship_downloading_package, "airship_downloading_package"),
        "Downloading (%d%%)..." to StringResourceEntry(R.string.airship_downloading_num, "airship_downloading_num"),
        "Downloading items..." to StringResourceEntry(R.string.airship_downloading_items, "airship_downloading_items"),
        "Auto-downloading from trusted peer..." to StringResourceEntry(R.string.airship_auto_downloading_from_trusted_peer, "airship_auto_downloading_from_trusted_peer"),
        "All" to StringResourceEntry(R.string.airship_all, "airship_all"),
        "Trusted" to StringResourceEntry(R.string.airship_trusted, "airship_trusted"),
        "Nearby" to StringResourceEntry(R.string.airship_nearby, "airship_nearby"),
        "Search by USER_NAME_ID" to StringResourceEntry(R.string.airship_search_by_user_name_id, "airship_search_by_user_name_id"),
        "Add User" to StringResourceEntry(R.string.airship_add_user, "airship_add_user"),
        "Remote USER_NAME_ID" to StringResourceEntry(R.string.airship_remote_user_name_id, "airship_remote_user_name_id"),
        "Add User to Trust List" to StringResourceEntry(R.string.airship_add_user_to_trust_list, "airship_add_user_to_trust_list"),
        "Remove from Trust List?" to StringResourceEntry(R.string.airship_remove_from_trust_list, "airship_remove_from_trust_list"),
        "Add to Trust List?" to StringResourceEntry(R.string.airship_add_to_trust_list, "airship_add_to_trust_list"),
        "Add %s (%s) to your trust list?" to StringResourceEntry(R.string.airship_add_str_str_to_your_trust_list, "airship_add_str_str_to_your_trust_list"),
        "Incoming packages from %s (%s) will require manual approval." to StringResourceEntry(R.string.airship_incoming_packages_from_str_str_will_require_manu, "airship_incoming_packages_from_str_str_will_require_manu"),
        "Incoming packages from %s (%s) will be downloaded automatically." to StringResourceEntry(R.string.airship_incoming_packages_from_str_str_will_be_downloade, "airship_incoming_packages_from_str_str_will_be_downloade"),
        "Remove Trust" to StringResourceEntry(R.string.airship_remove_trust, "airship_remove_trust"),
        "Trust" to StringResourceEntry(R.string.airship_trust, "airship_trust"),
        "You cannot add your own device to the trust list." to StringResourceEntry(R.string.airship_you_cannot_add_your_own_device_to_the_trust_list, "airship_you_cannot_add_your_own_device_to_the_trust_list"),
        "Your Social ID" to StringResourceEntry(R.string.airship_your_social_id, "airship_your_social_id"),
        "Sign in to manage your Trust List" to StringResourceEntry(R.string.airship_sign_in_to_manage_your_trust_list, "airship_sign_in_to_manage_your_trust_list"),
        "Sync trusted peers across your devices and allow automatic downloads from people you trust." to StringResourceEntry(R.string.airship_sync_trusted_peers_across_your_devices_and_allow, "airship_sync_trusted_peers_across_your_devices_and_allow"),
        "Sign In / Create Account" to StringResourceEntry(R.string.airship_sign_in_create_account, "airship_sign_in_create_account"),
        "No trusted users yet" to StringResourceEntry(R.string.airship_no_trusted_users_yet, "airship_no_trusted_users_yet"),
        "No matching users" to StringResourceEntry(R.string.airship_no_matching_users, "airship_no_matching_users"),
        "Tap + to add a user by ID or wait for nearby peers." to StringResourceEntry(R.string.airship_tap_to_add_a_user_by_id_or_wait_for_nearby_peers, "airship_tap_to_add_a_user_by_id_or_wait_for_nearby_peers"),
        "Your Device" to StringResourceEntry(R.string.airship_your_device_2, "airship_your_device_2"),
        "Sign In" to StringResourceEntry(R.string.airship_sign_in, "airship_sign_in"),
        "Create Account" to StringResourceEntry(R.string.airship_create_account, "airship_create_account"),
        "Username" to StringResourceEntry(R.string.airship_username, "airship_username"),
        "Email" to StringResourceEntry(R.string.airship_email, "airship_email"),
        "Password" to StringResourceEntry(R.string.airship_password, "airship_password"),
        "Confirm Password" to StringResourceEntry(R.string.airship_confirm_password, "airship_confirm_password"),
        "Show password" to StringResourceEntry(R.string.airship_show_password, "airship_show_password"),
        "Hide password" to StringResourceEntry(R.string.airship_hide_password, "airship_hide_password"),
        "Forgot Password?" to StringResourceEntry(R.string.airship_forgot_password, "airship_forgot_password"),
        "At least 8 characters" to StringResourceEntry(R.string.airship_at_least_8_characters, "airship_at_least_8_characters"),
        "One uppercase letter (A-Z)" to StringResourceEntry(R.string.airship_one_uppercase_letter_a_z, "airship_one_uppercase_letter_a_z"),
        "One lowercase letter (a-z)" to StringResourceEntry(R.string.airship_one_lowercase_letter_a_z, "airship_one_lowercase_letter_a_z"),
        "One number (0-9)" to StringResourceEntry(R.string.airship_one_number_0_9, "airship_one_number_0_9"),
        "One special character (!@#\$%^&*...)" to StringResourceEntry(R.string.airship_one_special_character, "airship_one_special_character"),
        "Enter your account email address and we'll send you a link to reset your password." to StringResourceEntry(R.string.airship_enter_your_account_email_address_and_we_ll_send, "airship_enter_your_account_email_address_and_we_ll_send"),
        "Send Reset Link" to StringResourceEntry(R.string.airship_send_reset_link, "airship_send_reset_link"),
        "Close" to StringResourceEntry(R.string.airship_close, "airship_close"),
        "Dismiss" to StringResourceEntry(R.string.airship_dismiss, "airship_dismiss"),
        "Undo" to StringResourceEntry(R.string.airship_undo, "airship_undo"),
        "Change undone" to StringResourceEntry(R.string.airship_change_undone, "airship_change_undone"),
        "If an account exists for %s, a password reset link has been sent." to StringResourceEntry(R.string.airship_if_an_account_exists_for_str_a_password_reset_li, "airship_if_an_account_exists_for_str_a_password_reset_li"),
        "Password reset email sent to %s." to StringResourceEntry(R.string.airship_password_reset_email_sent_to_str, "airship_password_reset_email_sent_to_str"),
        "Password reset email sent to %s" to StringResourceEntry(R.string.airship_password_reset_email_sent_to_str_2, "airship_password_reset_email_sent_to_str_2"),
        "Please enter your email address." to StringResourceEntry(R.string.airship_please_enter_your_email_address, "airship_please_enter_your_email_address"),
        "Please enter a valid email address." to StringResourceEntry(R.string.airship_please_enter_a_valid_email_address, "airship_please_enter_a_valid_email_address"),
        "Please enter a password." to StringResourceEntry(R.string.airship_please_enter_a_password, "airship_please_enter_a_password"),
        "Password must be at least %d characters." to StringResourceEntry(R.string.airship_password_must_be_at_least_num_characters, "airship_password_must_be_at_least_num_characters"),
        "Password cannot exceed %d characters." to StringResourceEntry(R.string.airship_password_cannot_exceed_num_characters, "airship_password_cannot_exceed_num_characters"),
        "Password must include at least one uppercase letter." to StringResourceEntry(R.string.airship_password_must_include_at_least_one_uppercase_let, "airship_password_must_include_at_least_one_uppercase_let"),
        "Password must include at least one lowercase letter." to StringResourceEntry(R.string.airship_password_must_include_at_least_one_lowercase_let, "airship_password_must_include_at_least_one_lowercase_let"),
        "Password must include at least one number." to StringResourceEntry(R.string.airship_password_must_include_at_least_one_number, "airship_password_must_include_at_least_one_number"),
        "Password must include at least one special character." to StringResourceEntry(R.string.airship_password_must_include_at_least_one_special_chara, "airship_password_must_include_at_least_one_special_chara"),
        "Passwords do not match." to StringResourceEntry(R.string.airship_passwords_do_not_match, "airship_passwords_do_not_match"),
        "Please enter a username." to StringResourceEntry(R.string.airship_please_enter_a_username, "airship_please_enter_a_username"),
        "Username must be at least %d characters." to StringResourceEntry(R.string.airship_username_must_be_at_least_num_characters, "airship_username_must_be_at_least_num_characters"),
        "Username must be %d characters or fewer." to StringResourceEntry(R.string.airship_username_must_be_num_characters_or_fewer, "airship_username_must_be_num_characters_or_fewer"),
        "Username cannot exceed %d characters." to StringResourceEntry(R.string.airship_username_cannot_exceed_num_characters, "airship_username_cannot_exceed_num_characters"),
        "Device name cannot be empty." to StringResourceEntry(R.string.airship_device_name_cannot_be_empty, "airship_device_name_cannot_be_empty"),
        "Device name cannot exceed %d bytes." to StringResourceEntry(R.string.airship_device_name_cannot_exceed_num_bytes, "airship_device_name_cannot_exceed_num_bytes"),
        "Please select an emoji." to StringResourceEntry(R.string.airship_please_select_an_emoji, "airship_please_select_an_emoji"),
        "Invalid email or password." to StringResourceEntry(R.string.airship_invalid_email_or_password, "airship_invalid_email_or_password"),
        "No account found with this email address." to StringResourceEntry(R.string.airship_no_account_found_with_this_email_address, "airship_no_account_found_with_this_email_address"),
        "This email domain does not exist or cannot receive email." to StringResourceEntry(R.string.airship_this_email_domain_does_not_exist_or_cannot_recei, "airship_this_email_domain_does_not_exist_or_cannot_recei"),
        "An account with this email already exists." to StringResourceEntry(R.string.airship_an_account_with_this_email_already_exists, "airship_an_account_with_this_email_already_exists"),
        "Please sign in again before completing this action." to StringResourceEntry(R.string.airship_please_sign_in_again_before_completing_this_acti, "airship_please_sign_in_again_before_completing_this_acti"),
        "Too many attempts. Please wait a moment and try again." to StringResourceEntry(R.string.airship_too_many_attempts_please_wait_a_moment_and_try_a, "airship_too_many_attempts_please_wait_a_moment_and_try_a"),
        "Network unavailable. Check your connection and try again." to StringResourceEntry(R.string.airship_network_unavailable_check_your_connection_and_tr, "airship_network_unavailable_check_your_connection_and_tr"),
        "You must be signed in to perform this action." to StringResourceEntry(R.string.airship_you_must_be_signed_in_to_perform_this_action, "airship_you_must_be_signed_in_to_perform_this_action"),
        "User Settings" to StringResourceEntry(R.string.airship_user_settings, "airship_user_settings"),
        "Username, device name & local identity" to StringResourceEntry(R.string.airship_username_device_name_local_identity, "airship_username_device_name_local_identity"),
        "Permissions" to StringResourceEntry(R.string.airship_permissions, "airship_permissions"),
        "Camera, files & local network" to StringResourceEntry(R.string.airship_camera_files_local_network, "airship_camera_files_local_network"),
        "Camera, files, local network & language" to StringResourceEntry(R.string.airship_camera_files_local_network_language, "airship_camera_files_local_network_language"),
        "Choose AirShip's display language in system Settings." to StringResourceEntry(R.string.airship_choose_airship_s_display_language_in_system_sett, "airship_choose_airship_s_display_language_in_system_sett"),
        "Choose Avatar Emoji" to StringResourceEntry(R.string.airship_choose_avatar_emoji, "airship_choose_avatar_emoji"),
        "Tap avatar to customize" to StringResourceEntry(R.string.airship_tap_avatar_to_customize, "airship_tap_avatar_to_customize"),
        "Save" to StringResourceEntry(R.string.airship_save, "airship_save"),
        "Device Name" to StringResourceEntry(R.string.airship_device_name, "airship_device_name"),
        "e.g. Pixel 9" to StringResourceEntry(R.string.airship_e_g_pixel_9, "airship_e_g_pixel_9"),
        "Shown to nearby peers in AirShip." to StringResourceEntry(R.string.airship_shown_to_nearby_peers_in_airship, "airship_shown_to_nearby_peers_in_airship"),
        "AirShip Account" to StringResourceEntry(R.string.airship_airship_account, "airship_airship_account"),
        "Reset Password" to StringResourceEntry(R.string.airship_reset_password, "airship_reset_password"),
        "Sign Out" to StringResourceEntry(R.string.airship_sign_out, "airship_sign_out"),
        "Sign in to sync your Trust List and authorize automatic downloads across your devices." to StringResourceEntry(R.string.airship_sign_in_to_sync_your_trust_list_and_authorize_au, "airship_sign_in_to_sync_your_trust_list_and_authorize_au"),
        "Current Password" to StringResourceEntry(R.string.airship_current_password, "airship_current_password"),
        "New Password" to StringResourceEntry(R.string.airship_new_password, "airship_new_password"),
        "Confirm New Password" to StringResourceEntry(R.string.airship_confirm_new_password, "airship_confirm_new_password"),
        "Forgot current password? Send reset email" to StringResourceEntry(R.string.airship_forgot_current_password_send_reset_email, "airship_forgot_current_password_send_reset_email"),
        "Update" to StringResourceEntry(R.string.airship_update, "airship_update"),
        "Delete Account" to StringResourceEntry(R.string.airship_delete_account, "airship_delete_account"),
        "Delete Account?" to StringResourceEntry(R.string.airship_delete_account_2, "airship_delete_account_2"),
        "Enter your password to permanently delete your AirShip account and unregister all devices." to StringResourceEntry(R.string.airship_enter_your_password_to_permanently_delete_your_a, "airship_enter_your_password_to_permanently_delete_your_a"),
        "Delete" to StringResourceEntry(R.string.airship_delete, "airship_delete"),
        "Delete Local Account" to StringResourceEntry(R.string.airship_delete_local_account, "airship_delete_local_account"),
        "Delete Local Account?" to StringResourceEntry(R.string.airship_delete_local_account_2, "airship_delete_local_account_2"),
        "This clears your local username and emoji and regenerates your device identity." to StringResourceEntry(R.string.airship_this_clears_your_local_username_and_emoji_and_re, "airship_this_clears_your_local_username_and_emoji_and_re"),
        "Photos & Files" to StringResourceEntry(R.string.airship_photos_files, "airship_photos_files"),
        "Local Network Discovery" to StringResourceEntry(R.string.airship_local_network_discovery, "airship_local_network_discovery"),
        "Allowed" to StringResourceEntry(R.string.airship_allowed, "airship_allowed"),
        "Not Set" to StringResourceEntry(R.string.airship_not_set, "airship_not_set"),
        "Denied" to StringResourceEntry(R.string.airship_denied, "airship_denied"),
        "Unavailable" to StringResourceEntry(R.string.airship_unavailable, "airship_unavailable"),
        "Allow" to StringResourceEntry(R.string.airship_allow, "airship_allow"),
        "Capture photos directly into your AirShip package." to StringResourceEntry(R.string.airship_capture_photos_directly_into_your_airship_packag, "airship_capture_photos_directly_into_your_airship_packag"),
        "Access photos, videos, and files to share with nearby peers." to StringResourceEntry(R.string.airship_access_photos_videos_and_files_to_share_with_nea, "airship_access_photos_videos_and_files_to_share_with_nea"),
        "Open %s" to StringResourceEntry(R.string.airship_open_str, "airship_open_str"),
        "Interface Status" to StringResourceEntry(R.string.airship_interface_status, "airship_interface_status"),
        "Save Location" to StringResourceEntry(R.string.airship_save_location, "airship_save_location"),
        "Certificate Fingerprint" to StringResourceEntry(R.string.airship_certificate_fingerprint, "airship_certificate_fingerprint"),
        "Restart Local Network" to StringResourceEntry(R.string.airship_restart_local_network, "airship_restart_local_network"),
        "Reset Identity Certificate" to StringResourceEntry(R.string.airship_reset_identity_certificate, "airship_reset_identity_certificate"),
        "Reset Identity Certificate?" to StringResourceEntry(R.string.airship_reset_identity_certificate_2, "airship_reset_identity_certificate_2"),
        "Reset" to StringResourceEntry(R.string.airship_reset, "airship_reset"),
        "Payload cannot be empty." to StringResourceEntry(R.string.airship_payload_cannot_be_empty, "airship_payload_cannot_be_empty"),
        "Peer '%s' is not reachable on Wi-Fi" to StringResourceEntry(R.string.airship_peer_str_is_not_reachable_on_wi_fi, "airship_peer_str_is_not_reachable_on_wi_fi"),
        "Transfer rejected: %s" to StringResourceEntry(R.string.airship_transfer_rejected_str, "airship_transfer_rejected_str"),
        "Local network unavailable: %s" to StringResourceEntry(R.string.airship_local_network_unavailable_str, "airship_local_network_unavailable_str"),
        "Transfer cancelled" to StringResourceEntry(R.string.airship_transfer_cancelled_2, "airship_transfer_cancelled_2"),
        "Transfer cancelled by sender" to StringResourceEntry(R.string.airship_transfer_cancelled_by_sender, "airship_transfer_cancelled_by_sender"),
        "The transfer was cancelled by the sender." to StringResourceEntry(R.string.airship_the_transfer_was_cancelled_by_the_sender, "airship_the_transfer_was_cancelled_by_the_sender"),
        "Declined by user" to StringResourceEntry(R.string.airship_declined_by_user, "airship_declined_by_user"),
        "Transfer rejected by recipient" to StringResourceEntry(R.string.airship_transfer_rejected_by_recipient, "airship_transfer_rejected_by_recipient"),
        "Transfer error reported by recipient" to StringResourceEntry(R.string.airship_transfer_error_reported_by_recipient, "airship_transfer_error_reported_by_recipient"),
        "Connection lost with peer. Please try again." to StringResourceEntry(R.string.airship_connection_lost_with_peer_please_try_again, "airship_connection_lost_with_peer_please_try_again"),
        "Unexpected core bridge error" to StringResourceEntry(R.string.airship_unexpected_core_bridge_error, "airship_unexpected_core_bridge_error"),
        "Package is empty" to StringResourceEntry(R.string.airship_package_is_empty, "airship_package_is_empty"),
        "Transfer failed" to StringResourceEntry(R.string.airship_transfer_failed, "airship_transfer_failed"),
        "Failed receiving items" to StringResourceEntry(R.string.airship_failed_receiving_items, "airship_failed_receiving_items"),
        "Failed to refresh discovery" to StringResourceEntry(R.string.airship_failed_to_refresh_discovery, "airship_failed_to_refresh_discovery"),
        "Failed to start local network" to StringResourceEntry(R.string.airship_failed_to_start_local_network, "airship_failed_to_start_local_network"),
        "Integrity check failed for %s" to StringResourceEntry(R.string.airship_integrity_check_failed_for_str, "airship_integrity_check_failed_for_str"),
        "Invalid payload: %s" to StringResourceEntry(R.string.airship_invalid_payload_str, "airship_invalid_payload_str"),
        "Your account was deleted on another device." to StringResourceEntry(R.string.airship_your_account_was_deleted_on_another_device, "airship_your_account_was_deleted_on_another_device"),
        "Signed out" to StringResourceEntry(R.string.airship_signed_out, "airship_signed_out"),
        "Password updated" to StringResourceEntry(R.string.airship_password_updated, "airship_password_updated"),
        "Avatar updated" to StringResourceEntry(R.string.airship_avatar_updated, "airship_avatar_updated"),
        "Device name saved" to StringResourceEntry(R.string.airship_device_name_saved, "airship_device_name_saved"),
        "Username saved" to StringResourceEntry(R.string.airship_username_saved, "airship_username_saved"),
        "Email saved" to StringResourceEntry(R.string.airship_email_saved, "airship_email_saved"),
        "Local account cleared and identity regenerated" to StringResourceEntry(R.string.airship_local_account_cleared_and_identity_regenerated, "airship_local_account_cleared_and_identity_regenerated"),
        "Local network discovery restarted" to StringResourceEntry(R.string.airship_local_network_discovery_restarted, "airship_local_network_discovery_restarted"),
        "Identity certificate regenerated" to StringResourceEntry(R.string.airship_identity_certificate_regenerated, "airship_identity_certificate_regenerated"),
        "Sign in to manage Trusted Users" to StringResourceEntry(R.string.airship_sign_in_to_manage_trusted_users, "airship_sign_in_to_manage_trusted_users"),
        "Adding trusted peers and enabling automatic downloads requires an AirShip account. You can still send and receive manually without signing in." to StringResourceEntry(R.string.airship_adding_trusted_peers_and_enabling_automatic_down, "airship_adding_trusted_peers_and_enabling_automatic_down"),
        "Social ID copied to clipboard" to StringResourceEntry(R.string.airship_social_id_copied_to_clipboard, "airship_social_id_copied_to_clipboard"),
        "%s added to trusted list" to StringResourceEntry(R.string.airship_str_added_to_trusted_list, "airship_str_added_to_trusted_list"),
        "%s removed from trusted list" to StringResourceEntry(R.string.airship_str_removed_from_trusted_list, "airship_str_removed_from_trusted_list"),
        "Shown alongside your name to nearby AirShip devices." to StringResourceEntry(R.string.airship_shown_alongside_your_name_to_nearby_airship_devi, "airship_shown_alongside_your_name_to_nearby_airship_devi"),
        "Synced with your AirShip account. Device identity keys stay stored locally on this device." to StringResourceEntry(R.string.airship_synced_with_your_airship_account_device_identity, "airship_synced_with_your_airship_account_device_identity"),
        "Device identity keys stay stored locally on this device. LAN transfers never leave your Wi-Fi network." to StringResourceEntry(R.string.airship_device_identity_keys_stay_stored_locally_on_this, "airship_device_identity_keys_stay_stored_locally_on_this"),
        "Peers that previously trusted this device will need to verify your new fingerprint." to StringResourceEntry(R.string.airship_peers_that_previously_trusted_this_device_will_n, "airship_peers_that_previously_trusted_this_device_will_n"),
        "Account deleted" to StringResourceEntry(R.string.airship_account_deleted, "airship_account_deleted"),
        "AirShip Blimp Logo" to StringResourceEntry(R.string.airship_airship_blimp_logo, "airship_airship_blimp_logo"),
        "Trusted %s" to StringResourceEntry(R.string.airship_trusted_str, "airship_trusted_str"),
        "Copied to Clipboard" to StringResourceEntry(R.string.airship_copied_to_clipboard, "airship_copied_to_clipboard"),
        "Copied to clipboard" to StringResourceEntry(R.string.airship_copied_to_clipboard_2, "airship_copied_to_clipboard_2"),
        "Copy Text" to StringResourceEntry(R.string.airship_copy_text, "airship_copy_text"),
        "Your device" to StringResourceEntry(R.string.airship_your_device_3, "airship_your_device_3"),
        "Download" to StringResourceEntry(R.string.airship_download, "airship_download"),
        "Saved" to StringResourceEntry(R.string.airship_saved, "airship_saved"),
        "Empty package" to StringResourceEntry(R.string.airship_empty_package, "airship_empty_package"),
        "Package" to StringResourceEntry(R.string.airship_package, "airship_package"),
        "Show nearby users in a list" to StringResourceEntry(R.string.airship_show_nearby_users_in_a_list, "airship_show_nearby_users_in_a_list"),
        "Send to %s" to StringResourceEntry(R.string.airship_send_to_str, "airship_send_to_str"),
        "Sent" to StringResourceEntry(R.string.airship_sent, "airship_sent"),
        "Change avatar" to StringResourceEntry(R.string.airship_change_avatar, "airship_change_avatar"),
        "Open details" to StringResourceEntry(R.string.airship_open_details, "airship_open_details"),
        "Search" to StringResourceEntry(R.string.airship_search, "airship_search"),
        "Nearby user" to StringResourceEntry(R.string.airship_nearby_user, "airship_nearby_user"),
        "Trust Toggle" to StringResourceEntry(R.string.airship_trust_toggle, "airship_trust_toggle"),
        "Copy Social ID" to StringResourceEntry(R.string.airship_copy_social_id, "airship_copy_social_id"),
        "Sign in required" to StringResourceEntry(R.string.airship_sign_in_required, "airship_sign_in_required"),
        "Success" to StringResourceEntry(R.string.airship_success, "airship_success"),
        "Error" to StringResourceEntry(R.string.airship_error, "airship_error"),
        "Info" to StringResourceEntry(R.string.airship_info, "airship_info"),
        "Loading..." to StringResourceEntry(R.string.airship_loading, "airship_loading"),
        "No users yet. Pull down to search nearby or tap +" to StringResourceEntry(R.string.airship_no_users_yet_pull_down_to_search_nearby_or_tap, "airship_no_users_yet_pull_down_to_search_nearby_or_tap"),
        "No trusted users yet. Tap the heart on a user" to StringResourceEntry(R.string.airship_no_trusted_users_yet_tap_the_heart_on_a_user, "airship_no_trusted_users_yet_tap_the_heart_on_a_user"),
        "Pull down to search for nearby users" to StringResourceEntry(R.string.airship_pull_down_to_search_for_nearby_users, "airship_pull_down_to_search_for_nearby_users"),
        "Pasted Text" to StringResourceEntry(R.string.airship_pasted_text, "airship_pasted_text"),
        "Selected Photo" to StringResourceEntry(R.string.airship_selected_photo, "airship_selected_photo"),
        "Selected File" to StringResourceEntry(R.string.airship_selected_file, "airship_selected_file"),
        "Photo" to StringResourceEntry(R.string.airship_photo, "airship_photo"),
        "File" to StringResourceEntry(R.string.airship_file, "airship_file"),
        "Starting Local Network..." to StringResourceEntry(R.string.airship_starting_local_network, "airship_starting_local_network"),
        "Wi-Fi / Hotspot LAN Active" to StringResourceEntry(R.string.airship_wi_fi_hotspot_lan_active, "airship_wi_fi_hotspot_lan_active"),
        "Waiting for Wi-Fi or Hotspot" to StringResourceEntry(R.string.airship_waiting_for_wi_fi_or_hotspot, "airship_waiting_for_wi_fi_or_hotspot"),
        "Reconnecting Local Network (Attempt %d)..." to StringResourceEntry(R.string.airship_reconnecting_local_network_attempt_num, "airship_reconnecting_local_network_attempt_num"),
        "Network Error: %s" to StringResourceEntry(R.string.airship_network_error_str, "airship_network_error_str"),
        "Stopped" to StringResourceEntry(R.string.airship_stopped, "airship_stopped"),
        "AirShip Transfer" to StringResourceEntry(R.string.airship_airship_transfer, "airship_airship_transfer"),
        "AirShip Active Transfers" to StringResourceEntry(R.string.airship_airship_active_transfers, "airship_airship_active_transfers"),
        "Active transfer in progress..." to StringResourceEntry(R.string.airship_active_transfer_in_progress, "airship_active_transfer_in_progress"),
        "Sending 1 item..." to StringResourceEntry(R.string.airship_sending_1_item, "airship_sending_1_item"),
        "Sending %d items..." to StringResourceEntry(R.string.airship_sending_num_items, "airship_sending_num_items"),
        "Receiving 1 item..." to StringResourceEntry(R.string.airship_receiving_1_item, "airship_receiving_1_item"),
        "Receiving %d items..." to StringResourceEntry(R.string.airship_receiving_num_items, "airship_receiving_num_items"),
        "Wi-Fi is not connected" to StringResourceEntry(R.string.airship_wi_fi_is_not_connected, "airship_wi_fi_is_not_connected"),
        "Wi-Fi is turned off. Connect to a Wi-Fi network first." to StringResourceEntry(R.string.airship_wi_fi_is_turned_off_connect_to_a_wi_fi_network_f, "airship_wi_fi_is_turned_off_connect_to_a_wi_fi_network_f"),
        "Device alias cannot be empty" to StringResourceEntry(R.string.airship_device_alias_cannot_be_empty, "airship_device_alias_cannot_be_empty"),
        "Attachment '%s' has no payload source" to StringResourceEntry(R.string.airship_attachment_str_has_no_payload_source, "airship_attachment_str_has_no_payload_source"),
        "Authentication failed." to StringResourceEntry(R.string.airship_authentication_failed, "airship_authentication_failed"),
        "Missing user session." to StringResourceEntry(R.string.airship_missing_user_session, "airship_missing_user_session"),
        "Account creation returned no user." to StringResourceEntry(R.string.airship_account_creation_returned_no_user, "airship_account_creation_returned_no_user"),
        "Failed to clean up account data." to StringResourceEntry(R.string.airship_failed_to_clean_up_account_data, "airship_failed_to_clean_up_account_data"),
        "Failed to register device" to StringResourceEntry(R.string.airship_failed_to_register_device, "airship_failed_to_register_device"),
        "Failed to unregister device" to StringResourceEntry(R.string.airship_failed_to_unregister_device, "airship_failed_to_unregister_device"),
        "Failed to list devices" to StringResourceEntry(R.string.airship_failed_to_list_devices, "airship_failed_to_list_devices"),
        "Failed to delete account devices" to StringResourceEntry(R.string.airship_failed_to_delete_account_devices, "airship_failed_to_delete_account_devices"),
        "Failed to lookup peer" to StringResourceEntry(R.string.airship_failed_to_lookup_peer, "airship_failed_to_lookup_peer"),
        "Peer identifier cannot be empty" to StringResourceEntry(R.string.airship_peer_identifier_cannot_be_empty, "airship_peer_identifier_cannot_be_empty"),
        "Failed to save trusted contact" to StringResourceEntry(R.string.airship_failed_to_save_trusted_contact, "airship_failed_to_save_trusted_contact"),
        "Failed to delete trusted contact" to StringResourceEntry(R.string.airship_failed_to_delete_trusted_contact, "airship_failed_to_delete_trusted_contact"),
        "Failed to clear trusted contacts" to StringResourceEntry(R.string.airship_failed_to_clear_trusted_contacts, "airship_failed_to_clear_trusted_contacts"),
        "Not authenticated" to StringResourceEntry(R.string.airship_not_authenticated, "airship_not_authenticated"),
        "Failed to load user profile" to StringResourceEntry(R.string.airship_failed_to_load_user_profile, "airship_failed_to_load_user_profile"),
        "Failed to update username" to StringResourceEntry(R.string.airship_failed_to_update_username, "airship_failed_to_update_username"),
        "Failed to update avatar emoji" to StringResourceEntry(R.string.airship_failed_to_update_avatar_emoji, "airship_failed_to_update_avatar_emoji"),
        "Failed to delete user document" to StringResourceEntry(R.string.airship_failed_to_delete_user_document, "airship_failed_to_delete_user_document"),
        "Failed starting NSD discovery" to StringResourceEntry(R.string.airship_failed_starting_nsd_discovery, "airship_failed_starting_nsd_discovery"),
        "NSD discovery failed (code %d)" to StringResourceEntry(R.string.airship_nsd_discovery_failed_code_num, "airship_nsd_discovery_failed_code_num"),
        "NSD registration threw exception" to StringResourceEntry(R.string.airship_nsd_registration_threw_exception, "airship_nsd_registration_threw_exception"),
        "NSD registration failed (code %d)" to StringResourceEntry(R.string.airship_nsd_registration_failed_code_num, "airship_nsd_registration_failed_code_num"),
        "Failed reading attachment stream" to StringResourceEntry(R.string.airship_failed_reading_attachment_stream, "airship_failed_reading_attachment_stream"),
        "Unable to open attachment URI: %s" to StringResourceEntry(R.string.airship_unable_to_open_attachment_uri_str, "airship_unable_to_open_attachment_uri_str"),
        "Attachment URI is not readable: %s" to StringResourceEntry(R.string.airship_attachment_uri_is_not_readable_str, "airship_attachment_uri_is_not_readable_str"),
        "Incoming transfer session expired" to StringResourceEntry(R.string.airship_incoming_transfer_session_expired, "airship_incoming_transfer_session_expired"),
        "Peer not found: %s" to StringResourceEntry(R.string.airship_peer_not_found_str, "airship_peer_not_found_str"),
        "Camera ready" to StringResourceEntry(R.string.airship_camera_ready, "airship_camera_ready"),
        "Transfer failed: %s" to StringResourceEntry(R.string.airship_transfer_failed_str, "airship_transfer_failed_str"),
        "Unable to connect to peer on Wi-Fi." to StringResourceEntry(R.string.airship_unable_to_connect_to_peer_on_wi_fi, "airship_unable_to_connect_to_peer_on_wi_fi"),
        "Connection timed out." to StringResourceEntry(R.string.airship_connection_timed_out, "airship_connection_timed_out")
    )
}

@Composable
fun localizedString(english: String): String {
    val configuration = LocalConfiguration.current
    val resources = LocalContext.current.resources
    val locale = configuration.locales.takeIf { !it.isEmpty }?.get(0) ?: Locale.getDefault()
    return AirShipLocalization.string(
        english,
        locale = AirShipLocalization.resolveComposeLocale(locale),
        resources = resources
    )
}

@Composable
fun localizedFormat(englishFormat: String, vararg args: Any): String {
    val configuration = LocalConfiguration.current
    val resources = LocalContext.current.resources
    val locale = configuration.locales.takeIf { !it.isEmpty }?.get(0) ?: Locale.getDefault()
    return AirShipLocalization.format(
        englishFormat,
        *args,
        locale = AirShipLocalization.resolveComposeLocale(locale),
        resources = resources
    )
}

@Composable
fun localizedErrorMessage(rawMessage: String): String {
    val configuration = LocalConfiguration.current
    val resources = LocalContext.current.resources
    val locale = configuration.locales.takeIf { !it.isEmpty }?.get(0) ?: Locale.getDefault()
    return AirShipLocalization.localizeErrorMessage(
        rawMessage,
        locale = AirShipLocalization.resolveComposeLocale(locale),
        resources = resources
    )
}
