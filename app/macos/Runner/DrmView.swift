// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
import Cocoa
import FlutterMacOS
import WebKit

// Protected channels inside the window: the system's web view on the page the app serves on
// 127.0.0.1. Decryption belongs to macOS's own FairPlay module; nothing of the video comes here.
class DrmViewFactory: NSObject, FlutterPlatformViewFactory {
  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    return DrmView(address: args as? String ?? "")
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class DrmView: NSView, WKNavigationDelegate {
  private let web: WKWebView
  private let host: URL?

  init(address: String) {
    let configuration = WKWebViewConfiguration()
    // The user has already chosen the channel: no second click to hear it.
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.websiteDataStore = .nonPersistent()
    web = WKWebView(frame: .zero, configuration: configuration)
    host = URL(string: address)
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    web.autoresizingMask = [.width, .height]
    web.navigationDelegate = self
    if #available(macOS 12.0, *) { web.underPageBackgroundColor = .black }
    addSubview(web)
    if let host = host, host.scheme == "http", host.host == "127.0.0.1" {
      web.load(URLRequest(url: host))
    }
  }

  required init?(coder: NSCoder) { return nil }

  // The mouse is for the app's controls, which are drawn above.
  override func hitTest(_ point: NSPoint) -> NSView? { return nil }

  // Only the app's page, never anything else.
  func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    let to = navigationAction.request.url
    decisionHandler(to?.host == host?.host && to?.port == host?.port ? .allow : .cancel)
  }
}
