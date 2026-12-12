package com.airship.corebridge.platform

import android.content.ContentResolver
import android.net.Uri
import com.airship.designsystem.AirShipLocalization
import uniffi.airship_ffi.FfiAirShipException
import uniffi.airship_ffi.FfiPayloadByteStream
import uniffi.airship_ffi.FfiPayloadByteStreamProvider
import java.io.InputStream

private const val MAX_SINGLE_CHUNK_BYTES = 1_048_576

internal class InputStreamFfiByteStream(
    private val inputStream: InputStream
) : FfiPayloadByteStream {
    private var isClosed = false

    @Synchronized
    override fun readChunk(maxBytes: ULong): ByteArray {
        if (isClosed) return ByteArray(0)
        val boundedLength = maxBytes
            .coerceAtMost(MAX_SINGLE_CHUNK_BYTES.toULong())
            .toInt()
            .coerceAtLeast(1)
        val buffer = ByteArray(boundedLength)
        val bytesRead = try {
            inputStream.read(buffer)
        } catch (error: Exception) {
            closeQuietly()
            throw FfiAirShipException.TransferFailed(
                error.message ?: AirShipLocalization.string("Failed reading attachment stream")
            )
        }
        if (bytesRead <= 0) {
            closeQuietly()
            return ByteArray(0)
        }
        return if (bytesRead == buffer.size) buffer else buffer.copyOf(bytesRead)
    }

    private fun closeQuietly() {
        isClosed = true
        runCatching { inputStream.close() }
    }
}

class ContentUriStreamAdapter(
    private val contentResolver: ContentResolver,
    private val contentUriString: String
) : FfiPayloadByteStreamProvider {

    override fun openStream(): FfiPayloadByteStream {
        val parsedUri = Uri.parse(contentUriString)
        val stream = try {
            contentResolver.openInputStream(parsedUri)
        } catch (error: Exception) {
            throw FfiAirShipException.InvalidPayload(
                error.message ?: AirShipLocalization.format("Unable to open attachment URI: %s", contentUriString)
            )
        } ?: throw FfiAirShipException.InvalidPayload(
            AirShipLocalization.format("Attachment URI is not readable: %s", contentUriString)
        )
        return InputStreamFfiByteStream(stream)
    }
}

