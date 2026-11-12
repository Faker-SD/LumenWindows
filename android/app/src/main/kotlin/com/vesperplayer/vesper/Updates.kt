package com.vesperplayer.vesper

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File

/**
 * Update now on a box: the APK Vesper downloaded and checked (into the app's
 * cache, see res/xml/update_paths.xml) goes to Android's installer, which asks
 * the person before installing. The first time, Android wants Vesper allowed to
 * install apps; then this opens that screen and says "permission", and the
 * person presses Update now again.
 */
object Updates {
    fun install(a: Activity, path: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !a.packageManager.canRequestPackageInstalls()) {
            try {
                a.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${a.packageName}")))
                return "permission"
            } catch (e: ActivityNotFoundException) {
                // Some boxes (Fire OS) have no such screen: let the installer ask instead.
            }
        }
        val uri = FileProvider.getUriForFile(a, "${a.packageName}.files", File(path))
        val i = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        a.startActivity(i)
        return "started"
    }
}
