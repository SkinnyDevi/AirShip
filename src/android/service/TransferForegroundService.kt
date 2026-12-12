package com.airship.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.airship.designsystem.AirShipLocalization

class TransferForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "airship_transfer_channel"
        const val NOTIFICATION_ID = 1001
        const val EXTRA_STATUS_TEXT = "airship_transfer_status_text"
        private const val DEFAULT_STATUS_TEXT = "Active transfer in progress..."
    }

    override fun onCreate() {
        super.onCreate()
        AirShipLocalization.bindResources(resources)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val statusText = intent?.getStringExtra(EXTRA_STATUS_TEXT)
            ?.takeIf { it.isNotBlank() }
            ?: AirShipLocalization.string(DEFAULT_STATUS_TEXT)
        val notification = buildForegroundNotification(statusText)
        startForeground(NOTIFICATION_ID, notification)
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            AirShipLocalization.string("AirShip Active Transfers"),
            NotificationManager.IMPORTANCE_LOW
        )
        val notificationManager = getSystemService(NotificationManager::class.java)
        notificationManager?.createNotificationChannel(channel)
    }

    private fun buildForegroundNotification(contentText: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(AirShipLocalization.string("AirShip Transfer"))
            .setContentText(contentText)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .build()
    }
}
