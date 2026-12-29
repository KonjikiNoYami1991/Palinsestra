// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package org.palinsestra.palinsestra

import android.app.PictureInPictureParams
import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Stesso canale dei runner desktop: schermo acceso, mini lettore, luminosità e cartelle. */
class MainActivity : FlutterActivity() {
    private val pythonLock = Any()
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry
            .registerViewFactory("palinsestra/drm", DrmViewFactory())
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Pagina o app ufficiale di YouTube e Twitch.
        MethodChannel(messenger, "palinsestra/drm").setMethodCallHandler { call, result ->
            if (call.method == "open") {
                result.success(openOutside(this, Uri.parse(call.arguments as String)))
            } else {
                result.notImplemented()
            }
        }
        // Componente WorldLiveTV: parte nel Python incorporato, fuori dal thread dell'interfaccia.
        MethodChannel(messenger, "palinsestra/wltv").setMethodCallHandler { call, result ->
            if (call.method != "start") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val data = call.argument<String>("data") ?: filesDir.path
            val cache = call.argument<String>("cache") ?: cacheDir.path
            val token = call.argument<String>("token") ?: ""
            Thread {
                try {
                    val port = synchronized(pythonLock) {
                        if (!Python.isStarted()) Python.start(AndroidPlatform(applicationContext))
                        Python.getInstance().getModule("wltv_resolver.android")
                            .callAttr("start", data, cache, token).toInt()
                    }
                    runOnUiThread { result.success(port) }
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
                    "isTv" -> result.success(isTv())
                    "folders" -> result.success(
                        mapOf(
                            "data" to filesDir.path,
                            "cache" to cacheDir.path,
                            // Unico posto da cui Android lascia avviare programmi propri.
                            "programs" to applicationInfo.nativeLibraryDir,
                            // L'APK installato: si può passare a un'altra TV o telefono.
                            "package" to applicationInfo.sourceDir,
                            // Visibili col gestore dei file, senza permessi da chiedere.
                            "videos" to (getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: filesDir).path,
                            "pictures" to (getExternalFilesDir(Environment.DIRECTORY_PICTURES) ?: filesDir).path,
                        ),
                    )
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Televisore, box o chiavetta. I box con un Android da tablet di solito non dichiarano il tocco. */
    private fun isTv(): Boolean {
        val mode = (getSystemService(UI_MODE_SERVICE) as UiModeManager).currentModeType
        return mode == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            packageManager.hasSystemFeature("amazon.hardware.fire_tv") ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
    }

    /** Finestrella del sistema (picture-in-picture), dove c'è. */
    private fun setMiniPlayer(on: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
        ) return false
        // Si chiude dai comandi della finestrella: qui non c'è un modo.
        if (!on) return false
        return enterPictureInPictureMode(
            PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build(),
        )
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        channel?.invokeMethod("miniPlayer", inPip)
    }

    /** Quella scelta nell'app o, se non c'è ancora, quella del sistema. */
    private fun brightness(): Double {
        val own = window.attributes.screenBrightness
        if (own >= 0) return own.toDouble()
        return Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255.0
    }
}
