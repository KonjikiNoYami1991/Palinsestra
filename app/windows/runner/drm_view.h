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

// Video dei canali protetti: la pagina locale del lettore dentro WebView2, il
// componente di sistema di Microsoft Edge, che porta con se' il modulo DRM
// ufficiale. E' una finestra figlia di quella di Flutter, di solito senza
// input: mouse e tasti restano all'app.
class DrmView {
 public:
  // |on_failed|: WebView2 non e' partito, serve un'altra strada.
  DrmView(HWND parent, std::function<void()> on_failed);
  ~DrmView();

  DrmView(const DrmView&) = delete;
  DrmView& operator=(const DrmView&) = delete;

  // WebView2 e' installato (sempre, su Windows 11; quasi sempre sul 10).
  static bool Available();

  // Mostra |url| nel riquadro, in pixel della finestra di Flutter.
  // |interactive|: mouse e tasti vanno alla pagina (lettori ufficiali di
  // YouTube e Twitch), altrimenti restano all'app.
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
  // Le risposte di WebView2 arrivano dopo: se intanto la vista non c'e' piu',
  // si scartano.
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
};

#endif  // RUNNER_DRM_VIEW_H_
