// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package org.palinsestra.palinsestra

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.view.View
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * La pagina locale del lettore nella WebView di sistema: canali protetti, col suo modulo DRM, e
 * lettori ufficiali di YouTube e Twitch (`interactive`: tocchi e tasti vanno alla pagina).
 */
class DrmViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        (args as Map<*, *>).let {
            DrmView(context, it["address"] as String, it["interactive"] == true)
        }
}

/** Apre [uri] nell'app che lo gestisce o nel browser; `false` = nessuna app lo apre. */
fun openOutside(context: Context, uri: Uri): Boolean {
    if (uri.scheme != "https") return false
    return try {
        val intent = Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE)
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: ActivityNotFoundException) {
        false
    }
}

@SuppressLint("SetJavaScriptEnabled")
private class DrmView(context: Context, address: String, interactive: Boolean) : PlatformView {
    private val own = Uri.parse(address)

    private fun isOwn(uri: Uri?) =
        uri != null && uri.scheme == own.scheme && uri.host == own.host && uri.port == own.port

    private val web = WebView(context).apply {
        setBackgroundColor(Color.BLACK)
        if (!interactive) {
            // Tocchi e telecomando restano ai comandi dell'app.
            isFocusable = false
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        settings.javaScriptEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        webViewClient = object : WebViewClient() {
            // Solo la nostra pagina, con dentro il lettore ufficiale. I link toccati (es. «Guarda su
            // YouTube») si aprono nella loro app o nel browser.
            override fun shouldOverrideUrlLoading(
                view: WebView,
                request: WebResourceRequest,
            ): Boolean {
                if (isOwn(request.url)) return false
                if (!interactive) return true
                if (!request.isForMainFrame) return false
                if (request.hasGesture()) openOutside(view.context, request.url)
                return true
            }
        }
        webChromeClient = object : WebChromeClient() {
            // Il modulo DRM chiede il permesso di usare l'identificativo protetto del dispositivo.
            override fun onPermissionRequest(request: PermissionRequest) {
                val drm = PermissionRequest.RESOURCE_PROTECTED_MEDIA_ID
                if (isOwn(request.origin) && drm in request.resources) {
                    request.grant(arrayOf(drm))
                } else {
                    request.deny()
                }
            }
        }
        loadUrl(address)
    }

    override fun getView(): View = web

    override fun dispose() = web.destroy()
}
