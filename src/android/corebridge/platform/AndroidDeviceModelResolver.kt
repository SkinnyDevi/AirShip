package com.airship.corebridge.platform

import android.os.Build
import java.util.Locale

private const val FALLBACK_ANDROID_DEVICE_NAME = "Android Device"

private val GENERIC_DEVICE_NAMES: Set<String> = setOf(
    "android",
    "android device",
    "unknown"
)

private fun normalizeManufacturerLabel(rawManufacturer: String?): String {
    val trimmed = rawManufacturer?.trim().orEmpty()
    if (trimmed.isEmpty() || trimmed.equals("unknown", ignoreCase = true)) {
        return ""
    }
    return trimmed.replaceFirstChar { char ->
        if (char.isLowerCase()) char.titlecase(Locale.US) else char.toString()
    }
}

fun isGenericFallbackDeviceName(rawDeviceName: String): Boolean {
    val normalized = rawDeviceName.trim().lowercase(Locale.US)
    return normalized.isEmpty() || normalized in GENERIC_DEVICE_NAMES
}

fun resolveAndroidDeviceModelName(
    manufacturer: String?,
    model: String?
): String {
    val trimmedModel = model?.trim().orEmpty()
    if (trimmedModel.isEmpty() || trimmedModel.equals("unknown", ignoreCase = true)) {
        return FALLBACK_ANDROID_DEVICE_NAME
    }
    val formattedManufacturer = normalizeManufacturerLabel(manufacturer)
    if (formattedManufacturer.isEmpty()) {
        return trimmedModel
    }
    if (trimmedModel.startsWith(formattedManufacturer, ignoreCase = true)) {
        return trimmedModel
    }
    return "$formattedManufacturer $trimmedModel"
}

fun defaultAndroidDeviceName(): String =
    resolveAndroidDeviceModelName(Build.MANUFACTURER, Build.MODEL)
