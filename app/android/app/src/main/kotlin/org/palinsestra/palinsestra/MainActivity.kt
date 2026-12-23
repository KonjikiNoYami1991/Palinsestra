// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package org.palinsestra.palinsestra

import android.os.Environment
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Stesso canale dei runner desktop: schermo acceso e cartelle dell'app. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "palinsestra/window")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepAwake" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(true)
                    }
                    "folders" -> result.success(
                        mapOf(
                            "data" to filesDir.path,
                            "cache" to cacheDir.path,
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
