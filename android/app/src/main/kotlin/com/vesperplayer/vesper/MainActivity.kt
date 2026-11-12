package com.vesperplayer.vesper

import android.app.SearchManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Vesper's one screen. Flutter draws everything; this only answers the three
 * channels the Dart side calls:
 *
 * - `vesper/update` (lib/core/updates.dart): hands a checked APK to Android.
 * - `vesper/voice` (lib/core/voice.dart): Android's own speech screen, and
 *   searches or the search key arriving from the box.
 * - `vesper/box` (lib/core/tv_box.dart): see [TvBox].
 *
 * Nothing here sends anything off the device.
 */
class MainActivity : FlutterActivity() {
    private var voice: MethodChannel? = null
    private var listening: MethodChannel.Result? = null
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "vesper/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "install" -> {
                    val path = call.arguments as? String
                    if (path == null) result.error("bad_path", "No file to install", null)
                    else try {
                        result.success(Updates.install(this, path))
                    } catch (e: Exception) {
                        result.error("install_failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        voice = MethodChannel(messenger, "vesper/voice").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "canListen" -> result.success(canListen())
                    "listen" -> listen(result)
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(messenger, "vesper/box").setMethodCallHandler(TvBox(this))

        // Opened by a spoken search, before Dart was running.
        searchFrom(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        searchFrom(intent)
    }

    /** The remote's search key, when Flutter left it to Android. */
    override fun onSearchRequested(): Boolean {
        tellDart("listen", null)
        return true
    }

    private fun searchFrom(i: Intent?) {
        if (i == null) return
        val action = i.action ?: return
        if (action != Intent.ACTION_SEARCH && action != "com.google.android.gms.actions.SEARCH_ACTION") return
        val q = i.getStringExtra(SearchManager.QUERY)?.trim()
        if (!q.isNullOrEmpty()) tellDart("search", q)
    }

    /**
     * Calls into Dart, trying again for a few seconds while Dart has not set its
     * handler yet (Vesper still starting), so a search that opened Vesper lands.
     */
    private fun tellDart(method: String, arg: Any?, tries: Int = 20) {
        val ch = voice ?: return
        ch.invokeMethod(method, arg, object : MethodChannel.Result {
            override fun success(result: Any?) {}
            override fun error(code: String, message: String?, details: Any?) {}
            override fun notImplemented() {
                if (tries > 0) main.postDelayed({ tellDart(method, arg, tries - 1) }, 500)
            }
        })
    }

    private fun speechIntent() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH)
        .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        .putExtra(RecognizerIntent.EXTRA_PROMPT, "Say a channel, film or show")

    /** False on a box with no speech screen an app may open, such as a Fire TV. */
    @Suppress("DEPRECATION")
    private fun canListen(): Boolean = packageManager.queryIntentActivities(speechIntent(), 0).isNotEmpty()

    @Suppress("DEPRECATION")
    private fun listen(result: MethodChannel.Result) {
        listening?.success(null)
        listening = result
        try {
            startActivityForResult(speechIntent(), SPEECH)
        } catch (e: ActivityNotFoundException) {
            listening = null
            result.error("no_service", "No speech service", null)
        } catch (e: SecurityException) {
            listening = null
            result.error("refused", "Speech was refused", null)
        }
    }

    @Deprecated("Android's speech screen still answers here")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SPEECH) return
        val r = listening ?: return
        listening = null
        when (resultCode) {
            RESULT_OK -> r.success(data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull())
            RESULT_CANCELED -> r.success(null)
            RecognizerIntent.RESULT_NO_MATCH -> r.error("not_heard", "Nothing was heard", null)
            RecognizerIntent.RESULT_AUDIO_ERROR -> r.error("no_mic", "No microphone", null)
            else -> r.error("no_service", "Speech failed", null)
        }
    }

    companion object {
        private const val SPEECH = 4107
    }
}
