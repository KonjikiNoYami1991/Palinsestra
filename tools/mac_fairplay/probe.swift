// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
//
// An app window with the system's web view (WKWebView) on the page given, for some seconds: does
// it have Apple's official DRM module? The page reports to the server that serves it.
import Cocoa
import WebKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let configuration = WKWebViewConfiguration()
configuration.mediaTypesRequiringUserActionForPlayback = []
let frame = NSRect(x: 100, y: 100, width: 960, height: 540)
let window = NSWindow(
  contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
let view = WKWebView(frame: frame, configuration: configuration)
window.contentView = view
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
view.load(URLRequest(url: URL(string: CommandLine.arguments[1])!))
DispatchQueue.main.asyncAfter(deadline: .now() + 45) { exit(0) }
app.run()
