package com.vesperplayer.vesper

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Process

/**
 * Opens Vesper again from the start (settings_device.dart, reopenAppNow):
 * after signing out clears the device, the person lands on the welcome rather
 * than a closed app (the owner, 2026-11-17). It runs in its own process
 * (":reborn" in the manifest), ends Vesper's, starts Vesper fresh and ends.
 */
class Reborn : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val old = intent.getIntExtra(PID, -1)
        if (old > 0) Process.killProcess(old)
        val again = packageManager.getLeanbackLaunchIntentForPackage(packageName)
            ?: packageManager.getLaunchIntentForPackage(packageName)
        if (again != null) startActivity(again.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        finish()
        Runtime.getRuntime().exit(0)
    }

    companion object {
        private const val PID = "pid"

        fun restart(from: Activity) {
            from.startActivity(
                Intent(from, Reborn::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    .putExtra(PID, Process.myPid())
            )
        }
    }
}
