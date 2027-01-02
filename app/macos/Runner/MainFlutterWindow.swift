// SPDX-License-Identifier: GPL-3.0-or-later
import Cocoa
import FlutterMacOS
import IOKit.pwr_mgt

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  // "palinsestra/window" channel: mini player always on top.
  private var windowChannel: FlutterMethodChannel?
  private var savedFrame: NSRect?
  // Leaving full screen is an animation: until it ends the window does not have its frame back, and
  // would not keep a new one. A mini player asked meanwhile waits.
  private var leavingFullScreen = false
  private var miniPlayerWaits = false
  // Window above the others, chosen by the user.
  private var alwaysOnTop = false
  // Second click on the title bar, waiting for the finger to be lifted.
  private var titleBarDoubleClick = false
  // Screen on while watching (0 = no active request).
  private var awakeAssertion: IOPMAssertionID = 0
  // The close button has already asked Dart whether the app can quit.
  private var exitAsked = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    flutterViewController.registrar(forPlugin: "PalinsestraDrm")
      .register(DrmViewFactory(), withId: "palinsestra/drm")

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

    delegate = self
    keepZoomButton()
    NotificationCenter.default.addObserver(
      self, selector: #selector(didLeaveFullScreen(_:)),
      name: NSWindow.didExitFullScreenNotification, object: self)

    super.awakeFromNib()
  }

  // The red button asks to quit with the window still there: it is where Dart asks for confirmation
  // while recording. If Dart agrees, the app quits by itself; while it is deciding or closing, a
  // second click must not quit at once (that is what "terminate now" would do).
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    let reply = NSApp.delegate?.applicationShouldTerminate?(NSApp)
    if reply == .terminateCancel {
      exitAsked = true
    } else if !exitAsked {
      NSApp.terminate(nil)
    }
    return false
  }

  // The green button enlarges the window and nothing else, without hiding Dock and menu bar: macOS
  // only does that with windows without full screen.
  private func keepZoomButton() {
    collectionBehavior.remove(.fullScreenPrimary)
    collectionBehavior.insert(.fullScreenNone)
    // It can still be tiled with other windows.
    collectionBehavior.insert(.fullScreenAllowsTiling)
  }

  // Double click on the title bar. With full screen removed and a transparent bar AppKit may not
  // handle it: the app does, and the double click does not reach AppKit too, which would otherwise
  // undo it. The rest (single clicks, dragging, buttons) does not change.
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

  // On the bar, but not on the buttons nor on the resizing edge.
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

  // The one chosen in System Settings › Desktop & Dock. "Fill" cannot be requested by a program:
  // zooming has the same effect, and doing it again puts the window back as it was.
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

  // The video's full screen (F key, double click, menu) goes through here: it is allowed only for
  // that moment.
  override func toggleFullScreen(_ sender: Any?) {
    if !styleMask.contains(.fullScreen) {
      collectionBehavior.remove(.fullScreenNone)
      collectionBehavior.insert(.fullScreenPrimary)
    } else {
      leavingFullScreen = true
    }
    super.toggleFullScreen(sender)
  }

  @objc private func didLeaveFullScreen(_ notification: Notification) {
    leavingFullScreen = false
    keepZoomButton()
    // Also if it was left with the green button: the app puts menus and columns back.
    windowChannel?.invokeMethod("leftFullscreen", arguments: nil)
    if miniPlayerWaits { setMiniPlayer(true) }
  }

  // Title bar in the same colour as the page, with the channel being watched. macOS's buttons and
  // dragging remain.
  private func setTitleBar(_ bar: [String: Any]) {
    guard let line = bar["line"] as? String,
      let rgb = bar["background"] as? Int,
      let dark = bar["dark"] as? Bool
    else { return }
    title = line
    titlebarAppearsTransparent = true
    if #available(macOS 11.0, *) { titlebarSeparatorStyle = .none }
    // The colour of text and buttons follows the light or dark appearance.
    appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    backgroundColor = NSColor(
      srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
      green: CGFloat((rgb >> 8) & 0xFF) / 255,
      blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
  }

  // The mini player is always on top: there the choice applies later.
  private func setAlwaysOnTop(_ on: Bool) {
    alwaysOnTop = on
    if savedFrame == nil { level = on ? .floating : .normal }
  }

  // No screen saver or display sleep while watching.
  private func setKeepAwake(_ on: Bool) {
    if on, awakeAssertion == 0 {
      var id: IOPMAssertionID = 0
      let italian = Locale.preferredLanguages.first?.hasPrefix("it") == true
      let ok = IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn),
        (italian ? "Riproduzione video in corso" : "Playing video") as CFString, &id)
      if ok == kIOReturnSuccess { awakeAssertion = id }
    } else if !on, awakeAssertion != 0 {
      IOPMAssertionRelease(awakeAssertion)
      awakeAssertion = 0
    }
  }

  // Small 16:9 window above the others, at the bottom right of the screen; then back to the
  // previous position and size.
  private func setMiniPlayer(_ on: Bool) {
    miniPlayerWaits = on && (leavingFullScreen || styleMask.contains(.fullScreen))
    if miniPlayerWaits {
      if !leavingFullScreen { toggleFullScreen(nil) }
      return
    }
    if on, savedFrame == nil {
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
