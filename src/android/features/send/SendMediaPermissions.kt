package com.airship.features.send

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat

internal fun isPermissionGranted(context: Context, permission: String): Boolean =
    ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

internal fun requiredMediaPermissions(): Array<String> = when {
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> arrayOf(
        Manifest.permission.READ_MEDIA_IMAGES,
        Manifest.permission.READ_MEDIA_VIDEO,
        Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
    )
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> arrayOf(
        Manifest.permission.READ_MEDIA_IMAGES,
        Manifest.permission.READ_MEDIA_VIDEO
    )
    else -> arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
}

internal fun hasMediaReadPermission(context: Context): Boolean = when {
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE ->
        isPermissionGranted(context, Manifest.permission.READ_MEDIA_IMAGES) ||
            isPermissionGranted(context, Manifest.permission.READ_MEDIA_VIDEO) ||
            isPermissionGranted(context, Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
        isPermissionGranted(context, Manifest.permission.READ_MEDIA_IMAGES) ||
            isPermissionGranted(context, Manifest.permission.READ_MEDIA_VIDEO)
    else -> isPermissionGranted(context, Manifest.permission.READ_EXTERNAL_STORAGE)
}

@Composable
internal fun rememberMediaPermissionGatedAction(
    onPermissionGranted: () -> Unit
): () -> Unit {
    val context = LocalContext.current
    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) {
        if (hasMediaReadPermission(context)) onPermissionGranted()
    }

    return {
        if (hasMediaReadPermission(context)) {
            onPermissionGranted()
        } else {
            permissionLauncher.launch(requiredMediaPermissions())
        }
    }
}
