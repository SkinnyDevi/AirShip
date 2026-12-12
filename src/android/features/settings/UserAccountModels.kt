package com.airship.features.settings

import android.content.Context
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R

// -----------------------------------------------------------------------------
// 1. Constants & Profile Value Types
// -----------------------------------------------------------------------------

object UserAccountDefaults {
    const val DefaultAvatarEmoji = "🚀"
    const val MinUsernameLength = 2
    const val MaxUsernameLength = 32
    const val MaxDeviceNameUtf8Bytes = 64
    val CuratedAvatarEmojis: List<String> = listOf(
        "🚀", "🎈", "🛸", "✈️", "⛵️", "🛰️",
        "🦊", "🐙", "🦉", "🐝", "🐳", "🦁",
        "⚡", "🌟", "🔥", "🌊", "🌈", "🪐",
        "🎧", "📷", "💻", "🎮", "🎨", "🧭"
    )
}

data class UserAccountProfile(
    val username: String,
    val email: String = "",
    val avatarEmoji: String = UserAccountDefaults.DefaultAvatarEmoji
)

sealed class ValidationOutcome {
    data class Valid(val normalizedValue: String) : ValidationOutcome()
    data class Invalid(val uiText: UiText) : ValidationOutcome()
}

// -----------------------------------------------------------------------------
// 2. Pure Validation Helpers
// -----------------------------------------------------------------------------

fun validateAccountUsername(rawUsername: String): ValidationOutcome {
    val trimmed = rawUsername.trim()
    if (trimmed.length < UserAccountDefaults.MinUsernameLength) {
        return ValidationOutcome.Invalid(
            UiText.Resource(
                R.string.airship_username_must_be_at_least_num_characters,
                UserAccountDefaults.MinUsernameLength
            )
        )
    }
    if (trimmed.length > UserAccountDefaults.MaxUsernameLength) {
        return ValidationOutcome.Invalid(
            UiText.Resource(
                R.string.airship_username_must_be_num_characters_or_fewer,
                UserAccountDefaults.MaxUsernameLength
            )
        )
    }
    return ValidationOutcome.Valid(trimmed)
}

fun validateDeviceName(rawDeviceName: String): ValidationOutcome {
    val trimmed = rawDeviceName.trim()
    if (trimmed.isEmpty()) {
        return ValidationOutcome.Invalid(
            UiText.Resource(R.string.airship_device_name_cannot_be_empty)
        )
    }
    if (trimmed.toByteArray(Charsets.UTF_8).size > UserAccountDefaults.MaxDeviceNameUtf8Bytes) {
        return ValidationOutcome.Invalid(
            UiText.Resource(
                R.string.airship_device_name_cannot_exceed_num_bytes,
                UserAccountDefaults.MaxDeviceNameUtf8Bytes
            )
        )
    }
    return ValidationOutcome.Valid(trimmed)
}

fun validateAccountEmail(rawEmail: String): ValidationOutcome {
    val trimmed = rawEmail.trim()
    if (trimmed.isEmpty()) return ValidationOutcome.Valid("")
    val emailPattern = Regex("^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$")
    if (!emailPattern.matches(trimmed)) {
        return ValidationOutcome.Invalid(
            UiText.Resource(R.string.airship_please_enter_a_valid_email_address)
        )
    }
    return ValidationOutcome.Valid(trimmed)
}

fun validateAvatarEmoji(rawEmoji: String): ValidationOutcome {
    val trimmed = rawEmoji.trim()
    if (trimmed.isEmpty()) {
        return ValidationOutcome.Invalid(
            UiText.Resource(R.string.airship_please_select_an_emoji)
        )
    }
    return ValidationOutcome.Valid(trimmed)
}

// -----------------------------------------------------------------------------
// 3. Persistence Store Protocol & Implementations (DIP / LSP)
// -----------------------------------------------------------------------------

interface UserAccountStore {
    fun loadProfile(fallbackUsername: String): UserAccountProfile
    fun saveProfile(profile: UserAccountProfile)
    fun clearProfile()
}

private object UserAccountPrefsKeys {
    const val FileName = "airship_user_account"
    const val UsernameKey = "username"
    const val EmailKey = "email"
    const val AvatarEmojiKey = "avatar_emoji"
}

class SharedPreferencesUserAccountStore(
    context: Context
) : UserAccountStore {
    private val preferences = context.getSharedPreferences(
        UserAccountPrefsKeys.FileName,
        Context.MODE_PRIVATE
    )

    override fun loadProfile(fallbackUsername: String): UserAccountProfile {
        val storedUsername = preferences.getString(UserAccountPrefsKeys.UsernameKey, null)
            ?.takeIf { it.isNotBlank() } ?: fallbackUsername
        val storedEmail = preferences.getString(UserAccountPrefsKeys.EmailKey, "").orEmpty()
        val storedEmoji = preferences.getString(UserAccountPrefsKeys.AvatarEmojiKey, null)
            ?.takeIf { it.isNotBlank() } ?: UserAccountDefaults.DefaultAvatarEmoji
        return UserAccountProfile(storedUsername, storedEmail, storedEmoji)
    }

    override fun saveProfile(profile: UserAccountProfile) {
        preferences.edit()
            .putString(UserAccountPrefsKeys.UsernameKey, profile.username)
            .putString(UserAccountPrefsKeys.EmailKey, profile.email)
            .putString(UserAccountPrefsKeys.AvatarEmojiKey, profile.avatarEmoji)
            .apply()
    }

    override fun clearProfile() {
        preferences.edit().clear().apply()
    }
}

class InMemoryUserAccountStore(
    initialProfile: UserAccountProfile? = null
) : UserAccountStore {
    private var storedProfile: UserAccountProfile? = initialProfile

    override fun loadProfile(fallbackUsername: String): UserAccountProfile =
        storedProfile ?: UserAccountProfile(username = fallbackUsername)

    override fun saveProfile(profile: UserAccountProfile) {
        storedProfile = profile
    }

    override fun clearProfile() {
        storedProfile = null
    }
}
