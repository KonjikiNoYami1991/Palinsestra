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
      if call.method == "setTitleBar", let bar = call.arguments as? [String: Any] {
        self?.setTitleBar(bar)
        result(true)
        return
      }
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

    keepZoomButton()
    NotificationCenter.default.addObserver(
      self, selector: #selector(didLeaveFullScreen(_:)),
      name: NSWindow.didExitFullScreenNotification, object: self)

    super.awakeFromNib()
  }

  // Il pulsante verde ingrandisce la finestra e basta, senza nascondere Dock
  // e barra dei menù: macOS lo fa solo con le finestre senza schermo intero.
  private func keepZoomButton() {
    collectionBehavior.remove(.fullScreenPrimary)
    collectionBehavior.insert(.fullScreenNone)
  }

  // Lo schermo intero del video (tasto F, doppio clic, menù) passa di qui: si
  // permette solo per quel momento.
  override func toggleFullScreen(_ sender: Any?) {
    if !styleMask.contains(.fullScreen) {
      collectionBehavior.remove(.fullScreenNone)
      collectionBehavior.insert(.fullScreenPrimary)
    }
    super.toggleFullScreen(sender)
  }

  @objc private func didLeaveFullScreen(_ notification: Notification) {
    keepZoomButton()
  }

  // Barra del titolo dello stesso colore della pagina, con il canale in
  // visione. Restano i pulsanti e il trascinamento di macOS.
  private func setTitleBar(_ bar: [String: Any]) {
    guard let line = bar["line"] as? String,
      let rgb = bar["background"] as? Int,
      let dark = bar["dark"] as? Bool
    else { return }
    title = line
    titlebarAppearsTransparent = true
    if #available(macOS 11.0, *) { titlebarSeparatorStyle = .none }
    // Il colore del testo e dei pulsanti segue l'aspetto chiaro o scuro.
    appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    backgroundColor = NSColor(
      srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
      green: CGFloat((rgb >> 8) & 0xFF) / 255,
      blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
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
