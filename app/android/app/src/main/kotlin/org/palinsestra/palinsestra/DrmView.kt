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
import android.view.ViewGroup
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * The player's local page in the system WebView: protected channels, with its DRM module, and
 * the official YouTube and Twitch players (`interactive`: taps and keys go to the page).
 */
class DrmViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        (args as Map<*, *>).let {
            DrmView(context, it["address"] as String, it["interactive"] == true)
        }
}

/** Opens [uri] in the app that handles it or in the browser; `false` = no app opens it. */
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

    /** The page's process ended: the view has already been destroyed. */
    private var gone = false

    private val web = WebView(context).apply {
        setBackgroundColor(Color.BLACK)
        if (!interactive) {
            // Touch and remote control stay with the app's controls.
            isFocusable = false
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        settings.javaScriptEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        webViewClient = object : WebViewClient() {
            // Only our own page, with the official player inside. Tapped links (e.g. "Watch on
            // YouTube") open in their app or in the browser.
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

            // Without this, the system closes the whole app when it kills the page's process (low
            // memory). The page's connection drops by itself, and the app tries again.
            override fun onRenderProcessGone(
                view: WebView,
                detail: RenderProcessGoneDetail,
            ): Boolean {
                gone = true
                (view.parent as? ViewGroup)?.removeView(view)
                view.destroy()
                return true
            }
        }
        webChromeClient = object : WebChromeClient() {
            // The DRM module asks for permission to use the device's protected identifier.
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

    override fun dispose() {
        if (!gone) web.destroy()
    }
}
