// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
#ifndef RUNNER_DRM_VIEW_H_
#define RUNNER_DRM_VIEW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

struct ICoreWebView2Controller;
struct ICoreWebView2Environment;

// Video of the protected channels: the player's local page inside WebView2, the Microsoft Edge
// system component, which brings the official DRM module along. It is a child window of Flutter's,
// usually without input: mouse and keys stay with the app.
class DrmView {
 public:
  // |on_failed|: WebView2 did not start, another way is needed.
  DrmView(HWND parent, std::function<void()> on_failed);
  ~DrmView();

  DrmView(const DrmView&) = delete;
  DrmView& operator=(const DrmView&) = delete;

  // WebView2 is installed (always, on Windows 11; almost always on 10).
  static bool Available();

  // Shows |url| in the frame, in pixels of Flutter's window. |interactive|: mouse and keys go to
  // the page (official YouTube and Twitch players), otherwise they stay with the app.
  void Show(const std::wstring& url, const RECT& frame, bool interactive);
  void Hide();

 private:
  bool CreateHost();
  void CreateWebView();
  void OnEnvironment(HRESULT result, ICoreWebView2Environment* environment);
  void OnController(HRESULT result, ICoreWebView2Controller* controller);
  void Navigate();
  void Resize();
  void Reset();
  void Fail();

  HWND parent_;
  HWND host_ = nullptr;
  std::function<void()> on_failed_;
  ICoreWebView2Controller* controller_ = nullptr;
  bool creating_ = false;
  std::wstring url_;
  std::wstring loaded_;
  // WebView2's answers arrive later: if the view is gone in the meantime, they are discarded.
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
};

#endif  // RUNNER_DRM_VIEW_H_
