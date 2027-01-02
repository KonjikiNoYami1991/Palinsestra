// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package org.palinsestra.palinsestra

import android.app.Activity
import android.app.PictureInPictureParams
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import android.webkit.MimeTypeMap
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

/** Same channel as the desktop runners: screen on, mini player, brightness and folders. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    /** File to copy to the place about to be chosen, and whom to tell. */
    private var saving: Pair<File, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry
            .registerViewFactory("palinsestra/drm", DrmViewFactory())
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Official YouTube and Twitch page or app.
        MethodChannel(messenger, "palinsestra/drm").setMethodCallHandler { call, result ->
            if (call.method == "open") {
                result.success(openOutside(this, Uri.parse(call.arguments as String)))
            } else {
                result.notImplemented()
            }
        }
        // WorldLiveTV component: it starts in the embedded Python, off the UI thread.
        MethodChannel(messenger, "palinsestra/wltv").setMethodCallHandler { call, result ->
            if (call.method != "start") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val data = call.argument<String>("data") ?: filesDir.path
            val cache = call.argument<String>("cache") ?: cacheDir.path
            val proposed = call.argument<String>("token") ?: ""
            Thread {
                try {
                    val started = synchronized(pythonLock) {
                        val token = wltvToken ?: proposed
                        if (!Python.isStarted()) Python.start(AndroidPlatform(applicationContext))
                        val port = Python.getInstance().getModule("wltv_resolver.android")
                            .callAttr("start", data, cache, token).toInt()
                        wltvToken = token
                        mapOf("port" to port, "token" to token)
                    }
                    runOnUiThread { result.success(started) }
                } catch (e: Throwable) {
                    runOnUiThread { result.error("wltv", e.message, null) }
                }
            }.start()
        }
        channel = MethodChannel(messenger, "palinsestra/window").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepAwake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(true)
                    }
                    "setMiniPlayer" -> result.success(setMiniPlayer(call.arguments == true))
                    "getBrightness" -> result.success(brightness())
                    "setBrightness" -> {
                        val value = (call.arguments as? Double)?.toFloat() ?: -1f
                        window.attributes = window.attributes.apply { screenBrightness = value }
                        result.success(true)
                    }
                    "getMetered" -> result.success(watchMetered())
                    // Dart has already closed everything in order.
                    "exit" -> {
                        result.success(true)
                        finishAndRemoveTask()
                    }
                    "isTv" -> result.success(isTv())
                    "saveFile" -> saveFile(
                        File(call.argument<String>("path")!!),
                        call.argument<String>("name")!!,
                        result,
                    )
                    "folders" -> result.success(
                        mapOf(
                            "data" to filesDir.path,
                            "cache" to cacheDir.path,
                            // The only place Android lets an app start its own programs from.
                            "programs" to applicationInfo.nativeLibraryDir,
                            // The installed APK: it can be passed on to another TV or phone.
                            "package" to applicationInfo.sourceDir,
                            // Visible in the file manager, with no permissions to ask for.
                            "videos" to (getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: filesDir).path,
                            "pictures" to (getExternalFilesDir(Environment.DIRECTORY_PICTURES) ?: filesDir).path,
                        ),
                    )
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Back on the home page: as with Home, nothing is closed (it would cut a recording). */
    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }

    /** Lets the user pick a folder or an app (Drive…) and copies [file] there; the chosen name, or
    `null`. */
    private fun saveFile(file: File, name: String, result: MethodChannel.Result) {
        if (saving != null) {
            val italian = Locale.getDefault().language == "it"
            result.error("busy", if (italian) "C'è già un file da salvare" else "There is already a file to save", null)
            return
        }
        // A type that disagrees with the extension would make the system add another one.
        val type = MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(name.substringAfterLast('.').lowercase())
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(type ?: "application/octet-stream")
            .putExtra(Intent.EXTRA_TITLE, name)
        saving = file to result
        try {
            startActivityForResult(intent, SAVE_REQUEST)
        } catch (e: ActivityNotFoundException) {
            saving = null
            result.error("noapp", e.message, null)
        }
    }

    @Deprecated("The new one needs a different Flutter base class")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != SAVE_REQUEST) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (file, result) = saving ?: return
        saving = null
        val to = data?.data
        if (resultCode != Activity.RESULT_OK || to == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                // "wt": if the file already existed and was longer, its tail does not survive.
                contentResolver.openOutputStream(to, "wt")!!.use { out ->
                    file.inputStream().use { it.copyTo(out) }
                }
                val name = contentResolver
                    .query(to, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
                runOnUiThread { result.success(name ?: file.name) }
            } catch (e: Exception) {
                runOnUiThread { result.error("write", e.message, null) }
            }
        }.start()
    }

    /** TV, box or stick. Boxes running tablet Android usually do not declare touch support. */
    private fun isTv(): Boolean {
        val mode = (getSystemService(UI_MODE_SERVICE) as UiModeManager).currentModeType
        return mode == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature("amazon.hardware.fire_tv") ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
    }

    /** System picture-in-picture window, where available. */
    private fun setMiniPlayer(on: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
        ) return false
        // It is closed from the small window's own controls: there is no way to do it here.
        if (!on) return false
        return enterPictureInPictureMode(
            PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build(),
        )
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        channel?.invokeMethod("miniPlayer", inPip)
    }

    /** The one chosen in the app or, if there is none yet, the system's. */
    private fun brightness(): Double {
        val own = window.attributes.screenBrightness
        if (own >= 0) return own.toDouble()
        return Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255.0
    }

    private var network: ConnectivityManager.NetworkCallback? = null

    /** Whether the network in use is metered; every change is then told to the app. */
    private fun watchMetered(): Boolean {
        val manager = getSystemService(ConnectivityManager::class.java)
        if (network == null) {
            val callback = object : ConnectivityManager.NetworkCallback() {
                private var last: Boolean? = null

                override fun onCapabilitiesChanged(changed: Network, now: NetworkCapabilities) {
                    val metered = !now.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                    if (metered == last) return
                    last = metered
                    runOnUiThread { channel?.invokeMethod("metered", metered) }
                }
            }
            manager.registerDefaultNetworkCallback(callback)
            network = callback
        }
        return manager.isActiveNetworkMetered
    }

    override fun onDestroy() {
        network?.let { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) }
        network = null
        super.onDestroy()
    }

    private companion object {
        const val SAVE_REQUEST = 8755

        /** The embedded Python lasts as long as the process, even if the app is closed and opened
        again: it keeps the token it started with. */
        val pythonLock = Any()
        var wltvToken: String? = null
    }
}
