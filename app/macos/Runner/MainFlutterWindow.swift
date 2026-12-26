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
  // Secondo clic sulla barra del titolo, in attesa che si alzi il dito.
  private var titleBarDoubleClick = false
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
    // Resta affiancabile ad altre finestre.
    collectionBehavior.insert(.fullScreenAllowsTiling)
  }

  // Doppio clic sulla barra del titolo. Con lo schermo intero tolto e la barra
  // trasparente AppKit può non farlo: ci pensa l'app, e il doppio clic non
  // arriva anche a lui, che altrimenti lo disferebbe. Il resto (clic singoli,
  // trascinamento, pulsanti) non cambia.
  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      titleBarDoubleClick = event.clickCount == 2 && isOnTitleBar(event.locationInWindow)
      if titleBarDoubleClick { return }
    case .leftMouseDragged:
      if titleBarDoubleClick { return }
    case .leftMouseUp:
      if titleBarDoubleClick {
        titleBarDoubleClick = false
        runTitleBarAction()
        return
      }
    default:
      break
    }
    super.sendEvent(event)
  }

  // Sulla barra, ma non sui pulsanti né sul bordo che ridimensiona.
  private func isOnTitleBar(_ point: NSPoint) -> Bool {
    if styleMask.contains(.fullScreen) { return false }
    let edge: CGFloat = 4
    guard point.y > contentLayoutRect.maxY, point.y < frame.height - edge,
      point.x > edge, point.x < frame.width - edge
    else { return false }
    let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    for kind in kinds {
      if let button = standardWindowButton(kind),
        button.convert(button.bounds, to: nil).contains(point)
      {
        return false
      }
    }
    return true
  }

  // Quello scelto in Impostazioni di Sistema › Scrivania e Dock. "Riempi" non
  // si può chiedere dal programma: ingrandire ha lo stesso effetto, e rifarlo
  // riporta la finestra com'era.
  private func runTitleBarAction() {
    let defaults = UserDefaults.standard
    let action =
      defaults.string(forKey: "AppleActionOnDoubleClick")
      ?? (defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick") ? "Minimize" : "Maximize")
    switch action {
    case "None": break
    case "Minimize": performMiniaturize(nil)
    default: zoom(nil)
    }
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
    // Anche se si è usciti dal pulsante verde: l'app rimette menù e colonne.
    windowChannel?.invokeMethod("leftFullscreen", arguments: nil)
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
