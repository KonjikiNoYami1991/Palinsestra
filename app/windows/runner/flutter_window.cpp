// SPDX-License-Identifier: GPL-3.0-or-later
#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "palinsestra/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "setTitleBar") {
          const auto* bar =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (bar == nullptr || !ApplyTitleBar(*bar)) {
            result->Error("arguments");
          } else {
            result->Success(flutter::EncodableValue(true));
          }
          return;
        }
        const auto* on = std::get_if<bool>(call.arguments());
        if (on == nullptr ||
            (method != "setMiniPlayer" && method != "setKeepAwake" &&
             method != "setAlwaysOnTop" && method != "present")) {
          result->NotImplemented();
          return;
        }
        if (method == "setMiniPlayer") {
          SetMiniPlayer(*on);
        } else if (method == "setAlwaysOnTop") {
          SetAlwaysOnTop(*on);
        } else if (method == "present") {
          // If Windows does not let it come to the front, it flashes in the taskbar.
          if (IsIconic(GetHandle())) ShowWindow(GetHandle(), SW_RESTORE);
          SetForegroundWindow(GetHandle());
        } else {
          SetKeepAwake(*on);
        }
        result->Success(flutter::EncodableValue(true));
      });

  CreateDrmChannel();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

// Dart says where the protected video goes; if WebView2 does not start it is notified ("failed")
// and the channel opens in the browser.
void FlutterWindow::CreateDrmChannel() {
  drm_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "palinsestra/drm",
          &flutter::StandardMethodCodec::GetInstance());
  drm_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "available") {
          result->Success(flutter::EncodableValue(DrmView::Available()));
          return;
        }
        if (method == "hide") {
          if (drm_view_) drm_view_->Hide();
          result->Success();
          return;
        }
        const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
        if (method != "show" || args == nullptr || args->size() != 6) {
          result->NotImplemented();
          return;
        }
        const auto* url = std::get_if<std::string>(&(*args)[0]);
        const auto* interactive = std::get_if<bool>(&(*args)[5]);
        LONG frame[4]{};
        for (size_t i = 0; i < 4; ++i) {
          const auto* value = std::get_if<int32_t>(&(*args)[i + 1]);
          if (value == nullptr) {
            result->Error("arguments");
            return;
          }
          frame[i] = *value;
        }
        if (url == nullptr) {
          result->Error("arguments");
          return;
        }
        if (!drm_view_) {
          drm_view_ = std::make_unique<DrmView>(
              flutter_controller_->view()->GetNativeWindow(), [this]() {
                if (drm_channel_) drm_channel_->InvokeMethod("failed", nullptr);
              });
        }
        // The address is ASCII only (127.0.0.1 and a code).
        drm_view_->Show(std::wstring(url->begin(), url->end()),
                        RECT{frame[0], frame[1], frame[0] + frame[2],
                             frame[1] + frame[3]},
                        interactive != nullptr && *interactive);
        result->Success();
      });
}

// Mini player: small 16:9 window above the others (at the bottom right of the screen), then back to
// the previous position and size.
bool FlutterWindow::ApplyTitleBar(const flutter::EncodableMap& bar) {
  const auto value = [&bar](const char* key) -> const flutter::EncodableValue* {
    const auto it = bar.find(flutter::EncodableValue(key));
    return it == bar.end() ? nullptr : &it->second;
  };
  const auto* line = std::get_if<std::string>(value("line"));
  const auto* background = std::get_if<int32_t>(value("background"));
  const auto* foreground = std::get_if<int32_t>(value("foreground"));
  const auto* dark = std::get_if<bool>(value("dark"));
  if (!line || !background || !foreground || !dark) return false;
  const int bytes = static_cast<int>(line->size());
  const int length =
      MultiByteToWideChar(CP_UTF8, 0, line->data(), bytes, nullptr, 0);
  std::wstring title(length, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, line->data(), bytes, title.data(), length);
  const auto color = [](int32_t rgb) {
    return RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
  };
  SetTitleBar(title, color(*background), color(*foreground), *dark);
  return true;
}

void FlutterWindow::SetMiniPlayer(bool on) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || on == mini_) return;
  if (on) {
    saved_zoomed_ = IsZoomed(hwnd) != FALSE;
    ShowWindow(hwnd, SW_RESTORE);
    GetWindowRect(hwnd, &saved_frame_);
    HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
    const int width = static_cast<int>(480 * scale);
    const int height = static_cast<int>(270 * scale);
    MONITORINFO info{sizeof(MONITORINFO)};
    GetMonitorInfo(monitor, &info);
    const int margin = static_cast<int>(24 * scale);
    SetWindowPos(hwnd, HWND_TOPMOST, info.rcWork.right - width - margin,
                 info.rcWork.bottom - height - margin, width, height,
                 SWP_SHOWWINDOW);
  } else {
    SetWindowPos(hwnd, on_top_ ? HWND_TOPMOST : HWND_NOTOPMOST,
                 saved_frame_.left, saved_frame_.top,
                 saved_frame_.right - saved_frame_.left,
                 saved_frame_.bottom - saved_frame_.top, SWP_SHOWWINDOW);
    if (saved_zoomed_) ShowWindow(hwnd, SW_MAXIMIZE);
  }
  mini_ = on;
}

// Window above the others, where it is and as it is. The mini player always is.
void FlutterWindow::SetAlwaysOnTop(bool on) {
  on_top_ = on;
  if (mini_ || GetHandle() == nullptr) return;
  SetWindowPos(GetHandle(), on ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

// No screen saver or suspension while watching.
void FlutterWindow::SetKeepAwake(bool on) {
  SetThreadExecutionState(on ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED |
                                   ES_SYSTEM_REQUIRED
                             : ES_CONTINUOUS);
}

void FlutterWindow::OnDestroy() {
  drm_view_ = nullptr;
  drm_channel_ = nullptr;
  window_channel_ = nullptr;
  SetKeepAwake(false);
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
