// SPDX-License-Identifier: GPL-3.0-or-later
import Cocoa
import FlutterMacOS
import IOKit.pwr_mgt

class MainFlutterWindow: NSWindow {
  // Canale "palinsestra/window": mini lettore sempre in primo piano.
  private var windowChannel: FlutterMethodChannel?
  private var savedFrame: NSRect?
  // Finestra sopra le altre, scelta dall'utente.
  private var alwaysOnTop = false
  // Schermo acceso durante la visione (0 = nessuna richiesta attiva).
  private var awakeAssertion: IOPMAssertionID = 0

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
      guard let on = call.arguments as? Bool else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "setMiniPlayer": self?.setMiniPlayer(on)
      case "setKeepAwake": self?.setKeepAwake(on)
      case "setAlwaysOnTop": self?.setAlwaysOnTop(on)
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      result(true)
    }
    windowChannel = channel

    super.awakeFromNib()
  }

  // Il mini lettore è sempre in primo piano: lì la scelta vale dopo.
  private func setAlwaysOnTop(_ on: Bool) {
    alwaysOnTop = on
    if savedFrame == nil { level = on ? .floating : .normal }
  }

  // Niente salvaschermo né stop dello schermo mentre si guarda.
  private func setKeepAwake(_ on: Bool) {
    if on, awakeAssertion == 0 {
      var id: IOPMAssertionID = 0
      let ok = IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn),
        "Riproduzione video in corso" as CFString, &id)
      if ok == kIOReturnSuccess { awakeAssertion = id }
    } else if !on, awakeAssertion != 0 {
      IOPMAssertionRelease(awakeAssertion)
      awakeAssertion = 0
    }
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
      level = alwaysOnTop ? .floating : .normal
      setFrame(saved, display: true, animate: true)
      savedFrame = nil
    }
  }
}
