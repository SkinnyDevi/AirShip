package com.airship.corebridge.platform

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import com.airship.designsystem.UiText
import com.airship.service.TransferForegroundService
import java.util.concurrent.atomic.AtomicInteger

interface ForegroundTransferGuarding {
    fun beginTransfer(statusText: UiText)
    fun endTransfer()
}

class ForegroundTransferGuard(
    context: Context
) : ForegroundTransferGuarding {
    private val appContext = context.applicationContext
    private val activeTransferCount = AtomicInteger(0)

    override fun beginTransfer(statusText: UiText) {
        if (activeTransferCount.getAndIncrement() > 0) return
        val serviceIntent = Intent(appContext, TransferForegroundService::class.java).apply {
            putExtra(TransferForegroundService.EXTRA_STATUS_TEXT, statusText.asString(appContext))
        }
        runCatching { ContextCompat.startForegroundService(appContext, serviceIntent) }
    }

    override fun endTransfer() {
        val remaining = activeTransferCount.decrementAndGet().coerceAtLeast(0)
        if (remaining > 0) return
        activeTransferCount.set(0)
        val serviceIntent = Intent(appContext, TransferForegroundService::class.java)
        runCatching { appContext.stopService(serviceIntent) }
    }
}

