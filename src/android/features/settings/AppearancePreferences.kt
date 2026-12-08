package com.airship.features.settings

import android.content.Context
import com.airship.designsystem.AppearanceMode

// -----------------------------------------------------------------------------
// 1. Appearance Preferences Store Protocol (DIP)
// -----------------------------------------------------------------------------

interface AppearancePreferencesStore {
    fun loadAppearanceMode(): AppearanceMode
    fun saveAppearanceMode(mode: AppearanceMode)
}

// -----------------------------------------------------------------------------
// 2. SharedPreferences-Backed Persistence Store
// -----------------------------------------------------------------------------

private object AppearancePrefsKeys {
    const val FileName = "airship_appearance_preferences"
    const val ModeKey = "appearance_mode"
}

class SharedPreferencesAppearanceStore(
    context: Context
) : AppearancePreferencesStore {
    private val preferences = context.getSharedPreferences(
        AppearancePrefsKeys.FileName,
        Context.MODE_PRIVATE
    )

    override fun loadAppearanceMode(): AppearanceMode {
        val rawValue = preferences.getString(AppearancePrefsKeys.ModeKey, null)
        return AppearanceMode.fromStorageValue(rawValue)
    }

    override fun saveAppearanceMode(mode: AppearanceMode) {
        preferences.edit().putString(AppearancePrefsKeys.ModeKey, mode.storageValue).apply()
    }
}

// -----------------------------------------------------------------------------
// 3. In-Memory Store for Unit Tests (LSP)
// -----------------------------------------------------------------------------

class InMemoryAppearancePreferencesStore(
    initialMode: AppearanceMode = AppearanceMode.Auto
) : AppearancePreferencesStore {
    private var storedMode: AppearanceMode = initialMode

    override fun loadAppearanceMode(): AppearanceMode = storedMode

    override fun saveAppearanceMode(mode: AppearanceMode) {
        storedMode = mode
    }
}

