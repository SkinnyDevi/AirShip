package com.airship.corebridge.platform

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.TransferProtocolConstants
import com.airship.corebridge.resolvedPeerDeviceName
import com.skdvcsm.airship.R

fun truncatedUtf8Prefix(rawValue: String, maxBytes: Int): String {
    if (maxBytes <= 0 || rawValue.isEmpty()) return ""
    if (rawValue.toByteArray(Charsets.UTF_8).size <= maxBytes) return rawValue

    val builder = StringBuilder()
    var accumulatedBytes = 0
    var index = 0
    while (index < rawValue.length) {
        val codePoint = rawValue.codePointAt(index)
        val charString = String(Character.toChars(codePoint))
        val charBytes = charString.toByteArray(Charsets.UTF_8).size
        if (accumulatedBytes + charBytes > maxBytes) break
        builder.append(charString)
        accumulatedBytes += charBytes
        index += Character.charCount(codePoint)
    }
    return builder.toString()
}

interface NsdPortAdvertising {
    fun startAdvertising(
        identity: LocalDeviceIdentity,
        listeningPort: Int,
        onRegistrationFailed: (reason: String, isRecoverable: Boolean) -> Unit
    )
    fun stopAdvertising()
    fun currentRegisteredServiceName(): String?
}

private fun buildNsdServiceInfo(
    identity: LocalDeviceIdentity,
    listeningPort: Int
): NsdServiceInfo = NsdServiceInfo().apply {
    serviceName = identity.userNameId
    serviceType = TransferProtocolConstants.ServiceType
    port = listeningPort
    setAttribute(TransferProtocolConstants.TxtPeerIdKey, identity.userNameId)
    setAttribute(TransferProtocolConstants.TxtAliasKey, identity.displayAlias)
    setAttribute(TransferProtocolConstants.TxtFingerprintKey, identity.fingerprintHex)
    setAttribute(TransferProtocolConstants.TxtAvatarKey, identity.avatarEmoji)
    setAttribute(TransferProtocolConstants.TxtVersionKey, TransferProtocolConstants.ProtocolVersion)
    val truncatedDeviceName = truncatedUtf8Prefix(
        rawValue = resolvedPeerDeviceName(identity.deviceName),
        maxBytes = TransferProtocolConstants.MaxTxtDeviceNameUtf8Bytes
    )
    setAttribute(TransferProtocolConstants.TxtDeviceNameKey, truncatedDeviceName)
}

class NsdPortAdvertiser(
    context: Context
) : NsdPortAdvertising {
    private val appContext = context.applicationContext
    private val nsdManager =
        appContext.getSystemService(Context.NSD_SERVICE) as NsdManager

    @Volatile
    private var registrationListener: NsdManager.RegistrationListener? = null

    @Volatile
    private var registeredServiceName: String? = null

    @Synchronized
    override fun startAdvertising(
        identity: LocalDeviceIdentity,
        listeningPort: Int,
        onRegistrationFailed: (reason: String, isRecoverable: Boolean) -> Unit
    ) {
        stopAdvertising()
        val serviceInfo = buildNsdServiceInfo(identity, listeningPort)
        val listener = createRegistrationListener(onRegistrationFailed)
        registrationListener = listener
        runCatching {
            nsdManager.registerService(serviceInfo, NsdManager.PROTOCOL_DNS_SD, listener)
        }.onFailure { error ->
            registrationListener = null
            onRegistrationFailed(error.message ?: appContext.getString(R.string.airship_nsd_registration_threw_exception), true)
        }
    }

    @Synchronized
    override fun stopAdvertising() {
        val activeListener = registrationListener ?: return
        registrationListener = null
        registeredServiceName = null
        runCatching { nsdManager.unregisterService(activeListener) }
    }

    override fun currentRegisteredServiceName(): String? = registeredServiceName

    private fun createRegistrationListener(
        onRegistrationFailed: (reason: String, isRecoverable: Boolean) -> Unit
    ): NsdManager.RegistrationListener = object : NsdManager.RegistrationListener {
        override fun onServiceRegistered(info: NsdServiceInfo) {
            registeredServiceName = info.serviceName
        }

        override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) {
            registrationListener = null
            onRegistrationFailed(appContext.getString(R.string.airship_nsd_registration_failed_code_num, errorCode), true)
        }

        override fun onServiceUnregistered(info: NsdServiceInfo) = Unit

        override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) = Unit
    }
}

