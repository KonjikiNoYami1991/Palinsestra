// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import Flutter
import UIKit

/// Same channel as the desktop runners: screen kept on, brightness and the app's folders.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PalinsestraWindow")
    else { return }
    let channel = FlutterMethodChannel(
      name: "palinsestra/window", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "setKeepAwake":
        UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) ?? false
        result(true)
      case "getBrightness":
        result(Double(UIScreen.main.brightness))
      case "setBrightness":
        UIScreen.main.brightness = CGFloat((call.arguments as? Double) ?? 0.5)
        result(true)
      case "folders":
        let files = FileManager.default
        func path(_ directory: FileManager.SearchPathDirectory) -> String {
          files.urls(for: directory, in: .userDomainMask)[0].path
        }
        // I documenti si vedono nell'app File (UIFileSharingEnabled).
        let documents = path(.documentDirectory)
        result([
          "data": path(.applicationSupportDirectory) + "/Palinsestra",
          "cache": path(.cachesDirectory),
          "videos": documents,
          "pictures": documents,
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
