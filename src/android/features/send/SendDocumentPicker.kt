package com.airship.features.send

import android.content.ContentResolver
import android.database.Cursor
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import com.airship.designsystem.AirShipLocalization

internal object SendDocumentDefaults {
    val PhotoMimeFilter = arrayOf("image/*", "video/*")
    val DocumentMimeFilter = arrayOf(
        "application/pdf",
        "text/*",
        "application/msword",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "application/vnd.ms-excel",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/vnd.ms-powerpoint",
        "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "application/zip",
        "application/json",
        "application/octet-stream"
    )
    const val FallbackPhotoName = "Selected Photo"
    const val FallbackPhotoMimeType = "image/jpeg"
    const val FallbackFileName = "Selected File"
    const val FallbackFileMimeType = "application/octet-stream"
}

internal data class SelectedDocumentMetadata(
    val displayName: String,
    val byteSize: Long,
    val mimeType: String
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

internal fun resolveDocumentMetadata(
    contentResolver: ContentResolver,
    documentUri: Uri,
    fallbackName: String,
    fallbackMimeType: String
): SelectedDocumentMetadata {
    val projection = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
    val resolvedMimeType = contentResolver.getType(documentUri) ?: fallbackMimeType
    val resolvedFallbackName = AirShipLocalization.string(fallbackName)
    val cursor = contentResolver.query(documentUri, projection, null, null, null)
        ?: return SelectedDocumentMetadata(resolvedFallbackName, 0L, resolvedMimeType)

    return cursor.use { activeCursor ->
        if (!activeCursor.moveToFirst()) {
            return@use SelectedDocumentMetadata(resolvedFallbackName, 0L, resolvedMimeType)
        }
        val displayName = activeCursor.readStringOrNull(OpenableColumns.DISPLAY_NAME) ?: resolvedFallbackName
        val byteSize = activeCursor.readLongOrZero(OpenableColumns.SIZE)
        SelectedDocumentMetadata(displayName, byteSize, resolvedMimeType)
    }
}

@Composable
internal fun rememberDocumentPickerAction(
    mimeFilter: Array<String>,
    fallbackName: String,
    fallbackMimeType: String,
    onDocumentSelected: (SelectedDocumentMetadata, Uri) -> Unit
): () -> Unit {
    val contentResolver = LocalContext.current.contentResolver
    val launcher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { selectedUris ->
        selectedUris.forEach { documentUri ->
            val metadata = resolveDocumentMetadata(
                contentResolver = contentResolver,
                documentUri = documentUri,
                fallbackName = fallbackName,
                fallbackMimeType = fallbackMimeType
            )
            onDocumentSelected(metadata, documentUri)
        }
    }

    return { launcher.launch(mimeFilter) }
}
