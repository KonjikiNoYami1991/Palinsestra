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

/** Stesso canale dei runner desktop: schermo acceso, mini lettore, luminosità e cartelle. */
class MainActivity : FlutterActivity() {
    private val pythonLock = Any()
    private var channel: MethodChannel? = null

    /** File da copiare dove si sceglierà, e a chi dirlo. */
    private var saving: Pair<File, MethodChannel.Result>? = null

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
                    "saveFile" -> saveFile(
                        File(call.argument<String>("path")!!),
                        call.argument<String>("name")!!,
                        result,
                    )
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

    /** Fa scegliere una cartella o un'app (Drive…) e ci copia [file]; il nome scelto, o `null`. */
    private fun saveFile(file: File, name: String, result: MethodChannel.Result) {
        if (saving != null) {
            result.error("busy", "C'è già un file da salvare", null)
            return
        }
        // Un tipo che non va d'accordo con l'estensione ne farebbe aggiungere un'altra.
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

    @Deprecated("Quella nuova vuole un'altra classe base di Flutter")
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
                // "wt": se il file c'era già ed era più lungo, non ne resta la coda.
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

    private companion object {
        const val SAVE_REQUEST = 8755
    }
}
