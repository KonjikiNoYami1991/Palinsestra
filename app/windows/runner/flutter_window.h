// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

#include "drm_view.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "palinsestra/window" channel: mini player always on top.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // "palinsestra/drm" channel: video of the protected channels.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      drm_channel_;
  std::unique_ptr<DrmView> drm_view_;
  bool mini_ = false;
  bool on_top_ = false;
  RECT saved_frame_{};
  // Maximised before the mini player.
  bool was_zoomed_ = false;

  void CreateDrmChannel();
  bool ApplyTitleBar(const flutter::EncodableMap& bar);
  void SetMiniPlayer(bool on);
  void SetAlwaysOnTop(bool on);
  void SetKeepAwake(bool on);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
