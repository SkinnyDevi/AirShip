package com.airship.corebridge.platform

import android.content.Context
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

private object TransferVibrationPatterns {
    val IncomingOfferTimingsMillis = longArrayOf(0L, 120L, 80L, 160L)
    val IncomingOfferAmplitudes = intArrayOf(0, 180, 0, 220)
    const val ConfirmationPulseMillis = 150L
    const val ConfirmationAmplitude = 220
    const val DoNotRepeatIndex = -1
}

interface IncomingPackageAlerting {
    fun notifyIncomingPackage()
}

interface TransferConfirmationAlerting {
    fun notifyTransferConfirmed()
}

object NoOpIncomingPackageAlert : IncomingPackageAlerting {
    override fun notifyIncomingPackage() = Unit
}

object NoOpTransferConfirmationAlert : TransferConfirmationAlerting {
    override fun notifyTransferConfirmed() = Unit
}

private fun resolveSystemVibrator(context: Context): Vibrator? {
    val appContext = context.applicationContext
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val vibratorManager = appContext.getSystemService(VibratorManager::class.java)
        return vibratorManager?.defaultVibrator
    }
    @Suppress("DEPRECATION")
    return appContext.getSystemService(Vibrator::class.java)
}

private fun createIncomingPackageEffect(supportsAmplitudeControl: Boolean): VibrationEffect {
    if (supportsAmplitudeControl) {
        return VibrationEffect.createWaveform(
            TransferVibrationPatterns.IncomingOfferTimingsMillis,
            TransferVibrationPatterns.IncomingOfferAmplitudes,
            TransferVibrationPatterns.DoNotRepeatIndex
        )
    }
    return VibrationEffect.createWaveform(
        TransferVibrationPatterns.IncomingOfferTimingsMillis,
        TransferVibrationPatterns.DoNotRepeatIndex
    )
}

private fun createConfirmationEffect(supportsAmplitudeControl: Boolean): VibrationEffect {
    val amplitude = if (supportsAmplitudeControl) {
        TransferVibrationPatterns.ConfirmationAmplitude
    } else {
        VibrationEffect.DEFAULT_AMPLITUDE
    }
    return VibrationEffect.createOneShot(
        TransferVibrationPatterns.ConfirmationPulseMillis,
        amplitude
    )
}

private fun dispatchNotificationVibration(
    vibrator: Vibrator,
    effect: VibrationEffect
) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        val attributes = VibrationAttributes.createForUsage(VibrationAttributes.USAGE_NOTIFICATION)
        vibrator.vibrate(effect, attributes)
        return
    }
    vibrator.vibrate(effect)
}

class AndroidTransferVibrator(
    context: Context
) : IncomingPackageAlerting, TransferConfirmationAlerting {
    private val systemVibrator: Vibrator? = resolveSystemVibrator(context)

    override fun notifyIncomingPackage() {
        val vibrator = activeVibrator() ?: return
        val effect = createIncomingPackageEffect(vibrator.hasAmplitudeControl())
        runCatching {
            dispatchNotificationVibration(vibrator, effect)
        }
    }

    override fun notifyTransferConfirmed() {
        val vibrator = activeVibrator() ?: return
        val effect = createConfirmationEffect(vibrator.hasAmplitudeControl())
        runCatching {
            dispatchNotificationVibration(vibrator, effect)
        }
    }

    private fun activeVibrator(): Vibrator? {
        val vibrator = systemVibrator ?: return null
        return if (vibrator.hasVibrator()) vibrator else null
    }
}
