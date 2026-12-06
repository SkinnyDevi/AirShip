package com.airship

import com.airship.corebridge.MockCoreBridge
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.DarkAirShipPalette
import com.airship.designsystem.LightAirShipPalette
import com.airship.designsystem.ResolvedAppearanceScheme
import com.airship.designsystem.paletteForScheme
import com.airship.designsystem.resolveAppearanceScheme
import com.airship.features.settings.InMemoryAppearancePreferencesStore
import com.airship.features.settings.SettingsViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AppearanceThemeTest {

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testResolveAppearanceSchemeAcrossAllModes() {
        assertEquals(ResolvedAppearanceScheme.Dark, resolveAppearanceScheme(AppearanceMode.Auto, isSystemInDarkTheme = true))
        assertEquals(ResolvedAppearanceScheme.Light, resolveAppearanceScheme(AppearanceMode.Auto, isSystemInDarkTheme = false))
        assertEquals(ResolvedAppearanceScheme.Light, resolveAppearanceScheme(AppearanceMode.Light, isSystemInDarkTheme = true))
        assertEquals(ResolvedAppearanceScheme.Light, resolveAppearanceScheme(AppearanceMode.Light, isSystemInDarkTheme = false))
        assertEquals(ResolvedAppearanceScheme.Dark, resolveAppearanceScheme(AppearanceMode.Dark, isSystemInDarkTheme = true))
        assertEquals(ResolvedAppearanceScheme.Dark, resolveAppearanceScheme(AppearanceMode.Dark, isSystemInDarkTheme = false))
    }

    @Test
    fun testAppearanceModeStorageSerialization() {
        assertEquals(AppearanceMode.Auto, AppearanceMode.fromStorageValue("auto"))
        assertEquals(AppearanceMode.Light, AppearanceMode.fromStorageValue("light"))
        assertEquals(AppearanceMode.Dark, AppearanceMode.fromStorageValue("dark"))
        assertEquals(AppearanceMode.Auto, AppearanceMode.fromStorageValue(null))
        assertEquals(AppearanceMode.Auto, AppearanceMode.fromStorageValue("invalid"))
    }

    @Test
    fun testPalettesProvideDistinctLightAndDarkContrast() {
        val light = paletteForScheme(ResolvedAppearanceScheme.Light)
        val dark = paletteForScheme(ResolvedAppearanceScheme.Dark)

        assertEquals(LightAirShipPalette, light)
        assertEquals(DarkAirShipPalette, dark)
        assertNotEquals(light.primaryBackground, dark.primaryBackground)
        assertNotEquals(light.secondaryCardBackground, light.primaryBackground)
        assertNotEquals(light.textPrimary, dark.textPrimary)
    }

    @Test
    fun testSettingsViewModelPersistsSelectedAppearanceMode() {
        val store = InMemoryAppearancePreferencesStore(AppearanceMode.Dark)
        val viewModel = SettingsViewModel(
            coreBridge = MockCoreBridge(),
            appearanceStore = store
        )
        assertEquals(AppearanceMode.Dark, viewModel.uiState.value.appearanceMode)

        viewModel.selectAppearanceMode(AppearanceMode.Light)
        assertEquals(AppearanceMode.Light, viewModel.uiState.value.appearanceMode)
        assertEquals(AppearanceMode.Light, store.loadAppearanceMode())

        viewModel.selectAppearanceMode(AppearanceMode.Auto)
        assertEquals(AppearanceMode.Auto, store.loadAppearanceMode())
    }
}
