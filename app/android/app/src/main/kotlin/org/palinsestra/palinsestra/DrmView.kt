// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package org.palinsestra.palinsestra

import android.annotation.SuppressLint
import android.content.Context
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

/** Video dei canali protetti: la pagina locale del lettore nella WebView di sistema, col suo modulo DRM. */
class DrmViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        DrmView(context, args as String)
}

@SuppressLint("SetJavaScriptEnabled")
private class DrmView(context: Context, address: String) : PlatformView {
    private val own = Uri.parse(address)

    private fun isOwn(uri: Uri?) =
        uri != null && uri.scheme == own.scheme && uri.host == own.host && uri.port == own.port

    private val web = WebView(context).apply {
        setBackgroundColor(Color.BLACK)
        // Tocchi e telecomando restano ai comandi dell'app.
        isFocusable = false
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        settings.javaScriptEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        webViewClient = object : WebViewClient() {
            // Solo la nostra pagina.
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                !isOwn(request.url)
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
