// SPDX-License-Identifier: GPL-3.0-or-later
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // Canale "palinsestra/window": mini lettore sempre in primo piano.
  private var windowChannel: FlutterMethodChannel?
  private var savedFrame: NSRect?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "palinsestra/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setMiniPlayer", let on = call.arguments as? Bool
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.setMiniPlayer(on)
      result(true)
    }
    windowChannel = channel

    super.awakeFromNib()
  }

  // Finestra 16:9 piccola sopra le altre, in basso a destra dello schermo;
  // poi ritorno alla posizione e alla dimensione di prima.
  private func setMiniPlayer(_ on: Bool) {
    if on, savedFrame == nil {
      if styleMask.contains(.fullScreen) { toggleFullScreen(nil) }
      savedFrame = frame
      let area = screen?.visibleFrame ?? frame
      let size = NSSize(width: 480, height: 270)
      let mini = NSRect(
        x: area.maxX - size.width - 24, y: area.minY + 24,
        width: size.width, height: size.height)
      level = .floating
      setFrame(mini, display: true, animate: true)
    } else if !on, let saved = savedFrame {
      level = .normal
      setFrame(saved, display: true, animate: true)
      savedFrame = nil
    }
  }
}
