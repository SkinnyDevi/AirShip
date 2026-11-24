package com.airship.features.send

import android.Manifest
import android.content.ContentResolver
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.ManagedActivityResultLauncher
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.SegmentedToggle
import java.io.File

private object SendScreenDefaults {
    val PhotoMimeFilter = arrayOf("image/*")
    val AnyFileMimeFilter = arrayOf("*/*")
    const val FallbackPhotoName = "Selected Photo"
    const val FallbackPhotoMimeType = "image/jpeg"
    const val FallbackFileName = "Selected File"
    const val FallbackFileMimeType = "application/octet-stream"
    const val CameraCacheSubdirectory = "camera"
    const val CameraFilePrefix = "AIRSHIP_CAM_"
    const val CameraFileExtension = ".jpg"
    const val FileProviderAuthoritySuffix = ".fileprovider"
}

private data class SelectedDocumentMetadata(
    val displayName: String,
    val byteSize: Long,
    val mimeType: String
)

private data class PendingCameraCapture(
    val outputFile: File,
    val contentUri: Uri
)

private fun Cursor.readStringOrNull(columnName: String): String? {
    val columnIndex = getColumnIndex(columnName)
    if (columnIndex < 0 || isNull(columnIndex)) return null
    return getString(columnIndex)
}

private fun Cursor.readLongOrZero(columnName: String): Long {
    val columnIndex = getColumnIndex(columnName)
    if (columnIndex < 0 || isNull(columnIndex)) return 0L
    return getLong(columnIndex).coerceAtLeast(0L)
}

private fun resolveDocumentMetadata(
    contentResolver: ContentResolver,
    documentUri: Uri,
    fallbackName: String,
    fallbackMimeType: String
): SelectedDocumentMetadata {
    val projection = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
    val resolvedMimeType = contentResolver.getType(documentUri) ?: fallbackMimeType
    val cursor = contentResolver.query(documentUri, projection, null, null, null)
        ?: return SelectedDocumentMetadata(fallbackName, 0L, resolvedMimeType)

    return cursor.use { activeCursor ->
        if (!activeCursor.moveToFirst()) {
            return@use SelectedDocumentMetadata(fallbackName, 0L, resolvedMimeType)
        }
        val displayName = activeCursor.readStringOrNull(OpenableColumns.DISPLAY_NAME) ?: fallbackName
        val byteSize = activeCursor.readLongOrZero(OpenableColumns.SIZE)
        SelectedDocumentMetadata(displayName, byteSize, resolvedMimeType)
    }
}

private fun hasCameraPermission(context: Context): Boolean =
    ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
        PackageManager.PERMISSION_GRANTED

private fun createPendingCameraCapture(context: Context): PendingCameraCapture? = runCatching {
    val captureDirectory = File(context.cacheDir, SendScreenDefaults.CameraCacheSubdirectory)
    captureDirectory.mkdirs()
    val fileName = "${SendScreenDefaults.CameraFilePrefix}${System.currentTimeMillis()}${SendScreenDefaults.CameraFileExtension}"
    val outputFile = File(captureDirectory, fileName)
    val authority = "${context.packageName}${SendScreenDefaults.FileProviderAuthoritySuffix}"
    val contentUri = FileProvider.getUriForFile(context, authority, outputFile)
    PendingCameraCapture(outputFile = outputFile, contentUri = contentUri)
}.getOrNull()

@Composable
private fun AttachmentButton(
    label: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Button(
        onClick = onClick,
        modifier = modifier.height(48.dp),
        colors = ButtonDefaults.buttonColors(
            containerColor = AirShipColors.SecondaryCardBackground,
            contentColor = AirShipColors.AccentCyan
        ),
        shape = RoundedCornerShape(12.dp)
    ) {
        Text(text = label, fontSize = 12.sp)
    }
}

@Composable
private fun AttachmentActionRow(
    onPickPhotos: () -> Unit,
    onCaptureCamera: () -> Unit,
    onPickFiles: () -> Unit,
    onAddText: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        AttachmentButton("Photos", Modifier.weight(1f), onPickPhotos)
        AttachmentButton("Camera", Modifier.weight(1f), onCaptureCamera)
        AttachmentButton("Files", Modifier.weight(1f), onPickFiles)
        AttachmentButton("Text", Modifier.weight(1f), onAddText)
    }
}

@Composable
private fun StagedItemRow(
    item: StagedItem,
    onRemoveItem: (String) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column {
            Text(text = item.name, color = AirShipColors.TextPrimary, fontWeight = FontWeight.Medium)
            Text(text = "${item.byteSize / 1024} KB", color = AirShipColors.TextSecondary, fontSize = 12.sp)
        }
        Icon(
            imageVector = Icons.Default.Close,
            contentDescription = "Remove",
            tint = AirShipColors.TextSecondary,
            modifier = Modifier.clickable { onRemoveItem(item.identifier) }
        )
    }
}

@Composable
private fun StagingContainer(
    items: List<StagedItem>,
    onRemoveItem: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(280.dp)
            .clip(RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .background(AirShipColors.SecondaryCardBackground.copy(alpha = 0.6f))
            .padding(16.dp),
        contentAlignment = Alignment.Center
    ) {
        if (items.isEmpty()) {
            Text(text = "No files selected", color = AirShipColors.TextSecondary, fontSize = 14.sp)
        } else {
            LazyColumn(modifier = Modifier.fillMaxSize()) {
                items(items, key = { it.identifier }) { item ->
                    StagedItemRow(item = item, onRemoveItem = onRemoveItem)
                }
            }
        }
    }
}

@Composable
private fun rememberDocumentPickerLauncher(
    fallbackName: String,
    fallbackMimeType: String,
    onDocumentSelected: (SelectedDocumentMetadata, Uri) -> Unit
): ManagedActivityResultLauncher<Array<String>, List<Uri>> {
    val contentResolver = LocalContext.current.contentResolver
    return rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { selectedUris ->
        selectedUris.forEach { documentUri ->
            val metadata = resolveDocumentMetadata(contentResolver, documentUri, fallbackName, fallbackMimeType)
            onDocumentSelected(metadata, documentUri)
        }
    }
}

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
private fun rememberPermissionGatedCameraAction(
    onLaunchCamera: () -> Unit
): () -> Unit {
    val context = LocalContext.current
    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { isGranted ->
        if (isGranted) onLaunchCamera()
    }

    return {
        if (hasCameraPermission(context)) {
            onLaunchCamera()
        } else {
            permissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }
}

@Composable
fun SendScreen(
    viewModel: SendViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()
    val photoPickerLauncher = rememberDocumentPickerLauncher(
        fallbackName = SendScreenDefaults.FallbackPhotoName,
        fallbackMimeType = SendScreenDefaults.FallbackPhotoMimeType
    ) { metadata, documentUri ->
        viewModel.addPhoto(metadata.displayName, metadata.byteSize, metadata.mimeType, documentUri.toString())
    }
    val filePickerLauncher = rememberDocumentPickerLauncher(
        fallbackName = SendScreenDefaults.FallbackFileName,
        fallbackMimeType = SendScreenDefaults.FallbackFileMimeType
    ) { metadata, documentUri ->
        viewModel.addFile(metadata.displayName, metadata.byteSize, metadata.mimeType, documentUri.toString())
    }
    val launchCameraCapture = rememberCameraCaptureAction { name, byteSize, contentUri ->
        viewModel.addCameraCapture(name, byteSize, contentUri)
    }
    val requestCameraAndCapture = rememberPermissionGatedCameraAction(launchCameraCapture)

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryDarkBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween
        ) {
            SegmentedToggle(
                selectedOption = uiState.selectedMode,
                onOptionSelected = { viewModel.updateSelectedMode(it) }
            )
            Text(
                text = "Create your package",
                color = AirShipColors.TextPrimary,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold
            )
            AttachmentActionRow(
                onPickPhotos = { photoPickerLauncher.launch(SendScreenDefaults.PhotoMimeFilter) },
                onCaptureCamera = requestCameraAndCapture,
                onPickFiles = { filePickerLauncher.launch(SendScreenDefaults.AnyFileMimeFilter) },
                onAddText = {  }
            )
            StagingContainer(items = uiState.stagedItems, onRemoveItem = { viewModel.removeItem(it) })
            FloatingBottomBar(
                currentTab = activeTab,
                onTabSelected = onTabSelected,
                modifier = Modifier.padding(bottom = 16.dp)
            )
        }
    }
}
