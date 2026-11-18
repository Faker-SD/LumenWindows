package com.vesperplayer.vesper

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * The `vesper/box` channel (lib/core/tv_box.dart): being the box's home screen,
 * opening with the TV, and opening the box's other apps for the Apps page.
 * The box keeps these switches, not Vesper's database, since it acts on them
 * while Vesper is closed. Both are off until the person turns them on.
 */
class TvBox(private val a: Activity) : MethodChannel.MethodCallHandler {
    private val pm: PackageManager get() = a.packageManager
    private val home = ComponentName(a, "${a.packageName}.HomeScreen")

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "state" -> result.success(state())
            "setHome" -> {
                val on = call.arguments == true
                pm.setComponentEnabledSetting(
                    home,
                    if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
                result.success(state())
            }
            "setStartWithTv" -> {
                val on = call.arguments == true
                prefs(a).edit().putBoolean(START_WITH_TV, on).apply()
                if (on) WakeWatch.start(a, boot = false) else WakeWatch.stop(a)
                result.success(state())
            }
            "askToOpenItself" -> result.success(
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                    go(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${a.packageName}")))
            )
            "askForHome" -> result.success(go(Intent(Settings.ACTION_HOME_SETTINGS)))
            "openBoxSettings" -> result.success(go(Intent(Settings.ACTION_SETTINGS)))
            // Opens Vesper again from the start, after signing out cleared it.
            "restart" -> {
                result.success(true)
                Reborn.restart(a)
            }
            "open" -> {
                val p = call.arguments as? String
                val i = p?.let { pm.getLeanbackLaunchIntentForPackage(it) ?: pm.getLaunchIntentForPackage(it) }
                result.success(i != null && go(i))
            }
            // Pictures take a moment on a slow box, so off the main thread.
            "apps" -> Thread {
                val list = try { apps() } catch (e: Exception) { emptyList() }
                a.runOnUiThread { result.success(list) }
            }.start()
            else -> result.notImplemented()
        }
    }

    private fun go(i: Intent): Boolean = try {
        a.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        false
    } catch (e: SecurityException) {
        false
    }

    @Suppress("DEPRECATION")
    private fun state(): Map<String, Any> {
        val r = pm.resolveActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY)
        val who = r?.activityInfo
        val goes = when {
            who == null -> "ask"
            who.packageName == a.packageName -> "vesper"
            who.packageName == "android" || who.name.endsWith("ResolverActivity") -> "ask"
            else -> "box"
        }
        return mapOf(
            "home" to (pm.getComponentEnabledSetting(home) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED),
            "homeGoes" to goes,
            "kind" to kind(),
            "startWithTv" to prefs(a).getBoolean(START_WITH_TV, false),
            "canOpenItself" to canOpenItself(a),
        )
    }

    private fun kind(): String = when {
        pm.hasSystemFeature("amazon.hardware.fire_tv") || Build.MANUFACTURER.equals("Amazon", ignoreCase = true) -> "fire"
        installed("com.google.android.apps.tv.launcherx") -> "googletv"
        pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) -> "androidtv"
        else -> "other"
    }

    @Suppress("DEPRECATION")
    private fun installed(p: String): Boolean = try {
        pm.getPackageInfo(p, 0)
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** The box's other apps, TV ones first, with a wide banner where they have one. */
    @Suppress("DEPRECATION")
    private fun apps(): List<Map<String, Any>> {
        val seen = LinkedHashMap<String, Map<String, Any>>()
        for (cat in listOf(Intent.CATEGORY_LEANBACK_LAUNCHER, Intent.CATEGORY_LAUNCHER)) {
            for (ri in pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(cat), 0)) {
                val ai = ri.activityInfo
                val p = ai.packageName
                if (p == a.packageName || seen.containsKey(p)) continue
                val banner: Drawable? = ai.loadBanner(pm) ?: ai.applicationInfo?.loadBanner(pm)
                val picture = banner ?: ai.loadIcon(pm)
                seen[p] = mapOf(
                    "package" to p,
                    "label" to ri.loadLabel(pm).toString(),
                    "banner" to (banner != null),
                    "picture" to png(picture, banner != null),
                )
            }
        }
        return seen.values.sortedBy { (it["label"] as String).lowercase() }
    }

    private fun png(d: Drawable, wide: Boolean): ByteArray {
        val w = if (wide) 320 else 192
        val h = if (wide) 180 else 192
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, w, h)
        d.draw(Canvas(bmp))
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        bmp.recycle()
        return out.toByteArray()
    }

    companion object {
        const val START_WITH_TV = "startWithTv"

        fun prefs(c: Context) = c.getSharedPreferences("vesper_box", Context.MODE_PRIVATE)

        /** "Display over other apps", which Android wants before Vesper opens over the box's own screen. */
        fun canOpenItself(c: Context): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(c)
    }
}
