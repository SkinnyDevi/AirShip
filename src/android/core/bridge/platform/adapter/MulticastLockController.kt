package com.airship.corebridge.platform

import android.content.Context
import android.net.wifi.WifiManager

private const val MULTICAST_LOCK_TAG = "AirShip:mDNSDiscovery"

interface MulticastLockControlling {
    fun acquire()
    fun release()
}

class MulticastLockController(
    context: Context
) : MulticastLockControlling {
    private val wifiManager =
        context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private var activeLock: WifiManager.MulticastLock? = null

    @Synchronized
    override fun acquire() {
        if (activeLock?.isHeld == true) return
        val lock = wifiManager?.createMulticastLock(MULTICAST_LOCK_TAG) ?: return
        lock.setReferenceCounted(false)
        runCatching { lock.acquire() }
        activeLock = lock
    }

    @Synchronized
    override fun release() {
        val lock = activeLock ?: return
        activeLock = null
        if (lock.isHeld) {
            runCatching { lock.release() }
        }
    }
}

