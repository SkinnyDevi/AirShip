package com.airship.features.send

import android.Manifest
import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.FileProvider
import java.io.File

private object CameraCaptureConfig {
    const val CacheSubdirectory = "camera"
    const val FilePrefix = "AIRSHIP_CAM_"
    const val FileExtension = ".jpg"
    const val FileProviderAuthoritySuffix = ".fileprovider"
}

private data class PendingCameraCapture(
    val outputFile: File,
    val contentUri: Uri
)

private fun hasCameraAndMediaPermissions(context: Context): Boolean =
    isPermissionGranted(context, Manifest.permission.CAMERA) && hasMediaReadPermission(context)

private fun requiredCameraAndMediaPermissions(): Array<String> =
    arrayOf(Manifest.permission.CAMERA) + requiredMediaPermissions()

private fun createPendingCameraCapture(context: Context): PendingCameraCapture? = runCatching {
    val captureDirectory = File(context.cacheDir, CameraCaptureConfig.CacheSubdirectory)
    captureDirectory.mkdirs()
    val fileName = "${CameraCaptureConfig.FilePrefix}${System.currentTimeMillis()}${CameraCaptureConfig.FileExtension}"
    val outputFile = File(captureDirectory, fileName)
    val authority = "${context.packageName}${CameraCaptureConfig.FileProviderAuthoritySuffix}"
    val contentUri = FileProvider.getUriForFile(context, authority, outputFile)
    PendingCameraCapture(outputFile = outputFile, contentUri = contentUri)
}.getOrNull()

@Composable
private fun rememberCameraCaptureAction(
    onPhotoCaptured: (name: String, byteSize: Long, contentUri: String) -> Unit
): () -> Unit {
    val context = LocalContext.current
    var pendingCapture by remember { mutableStateOf<PendingCameraCapture?>(null) }

    val cameraLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.TakePicture()
    ) { captureSucceeded ->
        val activeCapture = pendingCapture
        pendingCapture = null
        if (!captureSucceeded || activeCapture == null) {
            activeCapture?.outputFile?.delete()
            return@rememberLauncherForActivityResult
        }
        val capturedSize = activeCapture.outputFile.length().coerceAtLeast(0L)
        onPhotoCaptured(activeCapture.outputFile.name, capturedSize, activeCapture.contentUri.toString())
    }

    return {
        val nextCapture = createPendingCameraCapture(context)
        if (nextCapture != null) {
            pendingCapture = nextCapture
            cameraLauncher.launch(nextCapture.contentUri)
        }
    }
}

@Composable
internal fun rememberPermissionGatedCameraAction(
    onPhotoCaptured: (name: String, byteSize: Long, contentUri: String) -> Unit
): () -> Unit {
    val context = LocalContext.current
    val launchCameraCapture = rememberCameraCaptureAction(onPhotoCaptured)
    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) {
        if (hasCameraAndMediaPermissions(context)) launchCameraCapture()
    }

    return {
        if (hasCameraAndMediaPermissions(context)) {
            launchCameraCapture()
        } else {
            permissionLauncher.launch(requiredCameraAndMediaPermissions())
        }
    }
}
