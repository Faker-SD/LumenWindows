package com.vesperplayer.vesper

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.content.ContextCompat

/**
 * "Start Vesper with the TV". A box mostly sleeps rather than switching off,
 * and Android only tells a running app that the screen woke, so this quiet
 * service, with a silent notification, stays running while the setting is on.
 * It waits a moment after waking ([WAKE_WAIT]) or starting up ([BOOT_WAIT]), so
 * the box's own screen comes up first, then opens Vesper over it. Opening over
 * another app needs "Display over other apps" ([TvBox.canOpenItself]).
 */
class WakeWatch : Service() {
    private val main = Handler(Looper.getMainLooper())

    private val woke = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            if (i.action == Intent.ACTION_SCREEN_ON) openSoon(WAKE_WAIT)
        }
    }

    override fun onCreate() {
        super.onCreate()
        quietlyInFront()
        ContextCompat.registerReceiver(this, woke, IntentFilter(Intent.ACTION_SCREEN_ON), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        quietlyInFront()
        if (!TvBox.prefs(this).getBoolean(TvBox.START_WITH_TV, false)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (intent?.getBooleanExtra(BOOT, false) == true) openSoon(BOOT_WAIT)
        return START_STICKY
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        try {
            unregisterReceiver(woke)
        } catch (e: IllegalArgumentException) {
            // Never registered.
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun openSoon(wait: Long) {
        main.removeCallbacksAndMessages(null)
        main.postDelayed({
            try {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
                )
            } catch (e: Exception) {
                // The box would not let Vesper open itself; nothing else to do.
            }
        }, wait)
    }

    @Suppress("DEPRECATION")
    private fun quietlyInFront() {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Start with the TV", NotificationManager.IMPORTANCE_MIN).apply {
                setShowBadge(false)
            })
        }
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val n = b.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Vesper opens when the TV turns on")
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(ID, n)
    }

    companion object {
        const val WAKE_WAIT = 1500L
        const val BOOT_WAIT = 4000L
        private const val CHANNEL = "wake"
        private const val ID = 7
        private const val BOOT = "boot"

        fun start(c: Context, boot: Boolean) {
            try {
                ContextCompat.startForegroundService(c, Intent(c, WakeWatch::class.java).putExtra(BOOT, boot))
            } catch (e: Exception) {
                // Android refused a start from the background; the next boot tries again.
            }
        }

        fun stop(c: Context) {
            c.stopService(Intent(c, WakeWatch::class.java))
        }
    }
}

/** Starts [WakeWatch] when the box starts, or after Vesper was updated, if the setting is on. */
class BootWatch : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (!TvBox.prefs(c).getBoolean(TvBox.START_WITH_TV, false)) return
        WakeWatch.start(c, boot = i.action != Intent.ACTION_MY_PACKAGE_REPLACED)
    }
}
