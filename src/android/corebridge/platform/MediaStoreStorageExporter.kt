package com.airship.corebridge.platform

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import com.airship.corebridge.TransferProtocolConstants
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException

private const val STREAM_COPY_BUFFER_BYTES = 65_536

interface ReceivedFileExporting {
    fun exportStagedFile(
        stagedFile: File,
        preferredName: String,
        mimeType: String
    ): String
}

private fun sanitizeExportFileName(rawName: String): String =
    rawName.replace(Regex("[^A-Za-z0-9._ -]"), "_").trim().ifBlank { "airship_file" }

private fun uniqueLegacyDestination(directory: File, safeName: String): File {
    val initial = File(directory, safeName)
    if (!initial.exists()) return initial
    val baseName = safeName.substringBeforeLast('.', safeName)
    val extension = safeName.substringAfterLast('.', "")
    var attempt = 1
    while (true) {
        val candidateName = if (extension.isNotEmpty() && baseName != safeName) {
            "$baseName ($attempt).$extension"
        } else {
            "$baseName ($attempt)"
        }
        val candidate = File(directory, candidateName)
        if (!candidate.exists()) return candidate
        attempt += 1
    }
}

class MediaStoreStorageExporter(
    context: Context
) : ReceivedFileExporting {
    private val appContext = context.applicationContext

    override fun exportStagedFile(
        stagedFile: File,
        preferredName: String,
        mimeType: String
    ): String {
        val safeName = sanitizeExportFileName(preferredName)
        val resolvedMime = mimeType.ifBlank { "application/octet-stream" }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                return exportViaMediaStore(stagedFile, safeName, resolvedMime)
            }
            return exportViaLegacyDownloads(stagedFile, safeName)
        } finally {
            runCatching { stagedFile.delete() }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun exportViaMediaStore(
        stagedFile: File,
        safeName: String,
        mimeType: String
    ): String {
        val resolver = appContext.contentResolver
        val relativePath =
            "${Environment.DIRECTORY_DOWNLOADS}/${TransferProtocolConstants.ReceivedFolderName}"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, safeName)
            put(MediaStore.Downloads.MIME_TYPE, mimeType)
            put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val insertedUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Failed creating MediaStore entry for $safeName")

        try {
            val outputStream = resolver.openOutputStream(insertedUri)
                ?: throw IOException("Failed opening MediaStore output stream for $safeName")
            outputStream.use { output ->
                FileInputStream(stagedFile).use { input ->
                    input.copyTo(output, bufferSize = STREAM_COPY_BUFFER_BYTES)
                }
            }
            val finalizedValues = ContentValues().apply {
                put(MediaStore.Downloads.IS_PENDING, 0)
            }
            resolver.update(insertedUri, finalizedValues, null, null)
            return "Downloads/${TransferProtocolConstants.ReceivedFolderName}/$safeName"
        } catch (error: Throwable) {
            runCatching { resolver.delete(insertedUri, null, null) }
            throw error
        }
    }

    private fun exportViaLegacyDownloads(stagedFile: File, safeName: String): String {
        @Suppress("DEPRECATION")
        val downloadsRoot =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val targetDir = File(downloadsRoot, TransferProtocolConstants.ReceivedFolderName).apply {
            mkdirs()
        }
        val destination = uniqueLegacyDestination(targetDir, safeName)
        FileInputStream(stagedFile).use { input ->
            FileOutputStream(destination).use { output ->
                input.copyTo(output, bufferSize = STREAM_COPY_BUFFER_BYTES)
            }
        }
        return "Downloads/${TransferProtocolConstants.ReceivedFolderName}/${destination.name}"
    }
}

