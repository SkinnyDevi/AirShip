package com.airship.features.auth

import android.net.DnsResolver
import android.os.Build
import android.os.CancellationSignal
import androidx.annotation.RequiresApi
import java.net.InetAddress
import java.net.UnknownHostException
import java.util.concurrent.Executors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

private object DnsMxConstants {
    const val DefaultTimeoutMillis = 5_000L
    const val DnsHeaderLength = 12
    const val DnsTypeMx = 15
    const val MinimumValidMxRdataLength = 4
    const val MxExchangeStartIndex = 2
    const val RcodeNoError = 0
    const val RcodeNxDomain = 3
}

object EmailDomainParser {
    fun extractDomain(email: String): AuthResult<String> {
        val trimmed = email.trim().lowercase()
        val parts = trimmed.split('@')
        if (parts.size != 2 || parts[1].isEmpty()) {
            return AuthResult.Failure(AuthError.InvalidEmailFormat)
        }
        return AuthResult.Success(parts[1])
    }
}

object MxRecordInspector {
    fun isValidMailExchangeRecord(rdata: ByteArray): Boolean {
        if (rdata.size < DnsMxConstants.MinimumValidMxRdataLength) return false
        // RFC 7505 Null MX encodes exchange as root label "." (0x00) at byte index 2.
        return rdata[DnsMxConstants.MxExchangeStartIndex] != 0.toByte()
    }
}

object DnsMxResponseParser {
    fun parse(packet: ByteArray): AuthResult<Unit> {
        if (packet.size < DnsMxConstants.DnsHeaderLength) {
            return AuthResult.Failure(AuthError.NetworkUnavailable)
        }

        val rcode = packet[3].toInt() and 0x0F
        if (rcode == DnsMxConstants.RcodeNxDomain) {
            return AuthResult.Failure(AuthError.EmailDomainNotFound)
        }
        if (rcode != DnsMxConstants.RcodeNoError) {
            return AuthResult.Failure(AuthError.NetworkUnavailable)
        }

        val questionCount = readUInt16(packet, 4)
        val answerCount = readUInt16(packet, 6)
        var offset = DnsMxConstants.DnsHeaderLength

        repeat(questionCount) {
            offset = skipDomainName(packet, offset)
                ?: return AuthResult.Failure(AuthError.NetworkUnavailable)
            if (offset + 4 > packet.size) {
                return AuthResult.Failure(AuthError.NetworkUnavailable)
            }
            offset += 4
        }

        repeat(answerCount) {
            offset = skipDomainName(packet, offset)
                ?: return AuthResult.Failure(AuthError.NetworkUnavailable)
            if (offset + 10 > packet.size) {
                return AuthResult.Failure(AuthError.NetworkUnavailable)
            }
            val rrType = readUInt16(packet, offset)
            val rdLength = readUInt16(packet, offset + 8)
            offset += 10
            if (offset + rdLength > packet.size) {
                return AuthResult.Failure(AuthError.NetworkUnavailable)
            }
            if (rrType == DnsMxConstants.DnsTypeMx) {
                val rdata = packet.copyOfRange(offset, offset + rdLength)
                if (MxRecordInspector.isValidMailExchangeRecord(rdata)) {
                    return AuthResult.Success(Unit)
                }
            }
            offset += rdLength
        }

        return AuthResult.Failure(AuthError.EmailDomainNotFound)
    }

    private fun readUInt16(packet: ByteArray, index: Int): Int =
        ((packet[index].toInt() and 0xFF) shl 8) or (packet[index + 1].toInt() and 0xFF)

    private fun skipDomainName(packet: ByteArray, startOffset: Int): Int? {
        var offset = startOffset
        var visitedLabels = 0
        while (offset < packet.size && visitedLabels < 128) {
            val length = packet[offset].toInt() and 0xFF
            if (length == 0) {
                return offset + 1
            }
            if ((length and 0xC0) == 0xC0) {
                return if (offset + 2 <= packet.size) offset + 2 else null
            }
            offset += 1 + length
            visitedLabels += 1
        }
        return null
    }
}

class DnsEmailDomainValidator(
    private val timeoutMillis: Long = DnsMxConstants.DefaultTimeoutMillis
) : EmailDomainValidating {

    private val queryExecutor = Executors.newCachedThreadPool()

    override suspend fun ensureDomainCanReceiveEmail(normalizedEmail: String): AuthResult<Unit> {
        val domainResult = EmailDomainParser.extractDomain(normalizedEmail)
        if (domainResult is AuthResult.Failure) return domainResult
        val domain = (domainResult as AuthResult.Success).value

        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            queryMxWithDnsResolver(domain)
        } else {
            queryHostFallback(domain)
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private suspend fun queryMxWithDnsResolver(domain: String): AuthResult<Unit> {
        val cancellationSignal = CancellationSignal()
        val result = withTimeoutOrNull(timeoutMillis) {
            suspendCancellableCoroutine<AuthResult<Unit>> { continuation ->
                continuation.invokeOnCancellation { cancellationSignal.cancel() }
                DnsResolver.getInstance().rawQuery(
                    null,
                    domain,
                    DnsResolver.CLASS_IN,
                    DnsMxConstants.DnsTypeMx,
                    DnsResolver.FLAG_EMPTY,
                    queryExecutor,
                    cancellationSignal,
                    object : DnsResolver.Callback<ByteArray> {
                        override fun onAnswer(answer: ByteArray, rcode: Int) {
                            if (!continuation.isActive) return
                            continuation.resume(DnsMxResponseParser.parse(answer))
                        }

                        override fun onError(error: DnsResolver.DnsException) {
                            if (!continuation.isActive) return
                            continuation.resume(AuthResult.Failure(AuthError.NetworkUnavailable))
                        }
                    }
                )
            }
        }
        if (result == null) {
            cancellationSignal.cancel()
            return AuthResult.Failure(AuthError.NetworkUnavailable)
        }
        return result
    }

    private suspend fun queryHostFallback(domain: String): AuthResult<Unit> =
        withContext(Dispatchers.IO) {
            val result = withTimeoutOrNull(timeoutMillis) {
                runCatching {
                    InetAddress.getAllByName(domain)
                    AuthResult.Success(Unit)
                }.getOrElse { error ->
                    when (error) {
                        is UnknownHostException -> AuthResult.Failure(AuthError.EmailDomainNotFound)
                        else -> AuthResult.Failure(AuthError.NetworkUnavailable)
                    }
                }
            }
            result ?: AuthResult.Failure(AuthError.NetworkUnavailable)
        }
}
