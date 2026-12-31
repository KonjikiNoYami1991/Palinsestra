// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
#include "drm_view.h"

#include <objbase.h>

#include <atomic>
#include <utility>

#include "WebView2.h"

namespace {

constexpr const wchar_t kHostClass[] = L"PALINSESTRA_DRM_VIEW";

// WebView2Loader.dll is loaded only when needed: if it is missing, the app starts anyway and
// protected channels open in the browser.
template <typename Function>
Function Loader(const char* name) {
  static HMODULE module = LoadLibraryW(L"WebView2Loader.dll");
  if (module == nullptr) return nullptr;
  return reinterpret_cast<Function>(
      reinterpret_cast<void*>(GetProcAddress(module, name)));
}

// WebView2 callback (COM interface with only the Invoke method).
template <typename Interface, typename First, typename Second>
class Handler : public Interface {
 public:
  explicit Handler(std::function<void(First, Second)> run)
      : run_(std::move(run)) {}
  virtual ~Handler() = default;

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** out) override {
    if (out == nullptr) return E_POINTER;
    if (id != __uuidof(IUnknown) && id != __uuidof(Interface)) {
      *out = nullptr;
      return E_NOINTERFACE;
    }
    *out = static_cast<Interface*>(this);
    AddRef();
    return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG left = --count_;
    if (left == 0) delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE Invoke(First first, Second second) override {
    run_(first, second);
    return S_OK;
  }

 private:
  std::atomic<ULONG> count_{1};
  std::function<void(First, Second)> run_;
};

using EnvironmentHandler =
    Handler<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, HRESULT,
            ICoreWebView2Environment*>;
using ControllerHandler =
    Handler<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler, HRESULT,
            ICoreWebView2Controller*>;
using ProcessFailedHandler =
    Handler<ICoreWebView2ProcessFailedEventHandler, ICoreWebView2*,
            ICoreWebView2ProcessFailedEventArgs*>;

// WebView2's data (licenses included) next to that of the other apps.
std::wstring DataFolder() {
  wchar_t base[MAX_PATH];
  const DWORD size = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
  if (size == 0 || size >= MAX_PATH) return L"";
  const std::wstring folder = std::wstring(base) + L"\\Palinsestra";
  CreateDirectoryW(folder.c_str(), nullptr);
  return folder + L"\\WebView2";
}

}  // namespace

DrmView::DrmView(HWND parent, std::function<void()> on_failed)
    : parent_(parent), on_failed_(std::move(on_failed)) {}

DrmView::~DrmView() {
  *alive_ = false;
  Reset();
  if (host_ != nullptr) DestroyWindow(host_);
}

bool DrmView::Available() {
  auto version = Loader<HRESULT(STDAPICALLTYPE*)(PCWSTR, LPWSTR*)>(
      "GetAvailableCoreWebView2BrowserVersionString");
  if (version == nullptr) return false;
  LPWSTR text = nullptr;
  const bool found = SUCCEEDED(version(nullptr, &text)) && text != nullptr;
  CoTaskMemFree(text);
  return found;
}

void DrmView::Show(const std::wstring& url, const RECT& frame,
                   bool interactive) {
  if (!CreateHost()) return Fail();
  EnableWindow(host_, interactive ? TRUE : FALSE);
  url_ = url;
  SetWindowPos(host_, HWND_TOP, frame.left, frame.top,
               frame.right - frame.left, frame.bottom - frame.top,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  if (controller_ == nullptr) return CreateWebView();
  Resize();
  Navigate();
}

void DrmView::Hide() {
  if (host_ != nullptr) ShowWindow(host_, SW_HIDE);
}

bool DrmView::CreateHost() {
  if (host_ != nullptr) return true;
  WNDCLASSW window_class{};
  window_class.lpfnWndProc = DefWindowProcW;
  window_class.hInstance = GetModuleHandleW(nullptr);
  window_class.hbrBackground =
      static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
  window_class.lpszClassName = kHostClass;
  // Already registered, if the view was recreated: that is fine too.
  RegisterClassW(&window_class);
  // WS_DISABLED: Windows passes clicks, movements and wheel to the parent window, that is to the
  // app's controls.
  host_ = CreateWindowExW(0, kHostClass, L"",
                          WS_CHILD | WS_DISABLED | WS_CLIPCHILDREN |
                              WS_CLIPSIBLINGS,
                          0, 0, 0, 0, parent_, nullptr,
                          window_class.hInstance, nullptr);
  return host_ != nullptr;
}

void DrmView::CreateWebView() {
  if (creating_) return;
  auto create = Loader<HRESULT(STDAPICALLTYPE*)(
      PCWSTR, PCWSTR, ICoreWebView2EnvironmentOptions*,
      ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler*)>(
      "CreateCoreWebView2EnvironmentWithOptions");
  if (create == nullptr) return Fail();
  creating_ = true;
  // The channel starts by itself, with audio: the click already happened in the app.
  SetEnvironmentVariableW(L"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
                          L"--autoplay-policy=no-user-gesture-required");
  SetEnvironmentVariableW(L"WEBVIEW2_DEFAULT_BACKGROUND_COLOR", L"FF000000");
  const std::wstring folder = DataFolder();
  auto* handler = new EnvironmentHandler(
      [this, alive = alive_](HRESULT result, ICoreWebView2Environment* e) {
        if (*alive) OnEnvironment(result, e);
      });
  const HRESULT result = create(
      nullptr, folder.empty() ? nullptr : folder.c_str(), nullptr, handler);
  handler->Release();
  if (FAILED(result)) Fail();
}

void DrmView::OnEnvironment(HRESULT result,
                            ICoreWebView2Environment* environment) {
  if (FAILED(result) || environment == nullptr) return Fail();
  auto* handler = new ControllerHandler(
      [this, alive = alive_](HRESULT r, ICoreWebView2Controller* c) {
        if (*alive) {
          OnController(r, c);
        } else if (c != nullptr) {
          c->Close();
        }
      });
  const HRESULT started =
      environment->CreateCoreWebView2Controller(host_, handler);
  handler->Release();
  if (FAILED(started)) Fail();
}

void DrmView::OnController(HRESULT result,
                           ICoreWebView2Controller* controller) {
  creating_ = false;
  if (FAILED(result) || controller == nullptr) return Fail();
  controller_ = controller;
  controller_->AddRef();
  ICoreWebView2* view = nullptr;
  if (FAILED(controller_->get_CoreWebView2(&view)) || view == nullptr) {
    return Fail();
  }
  ICoreWebView2Settings* settings = nullptr;
  if (SUCCEEDED(view->get_Settings(&settings)) && settings != nullptr) {
    settings->put_AreDefaultContextMenusEnabled(FALSE);
    settings->put_AreDevToolsEnabled(FALSE);
    settings->put_IsStatusBarEnabled(FALSE);
    settings->put_IsZoomControlEnabled(FALSE);
    settings->Release();
  }
  // If Edge's process crashes, the next Show opens a new one (the app notices by itself: the page
  // no longer answers).
  auto* failed = new ProcessFailedHandler(
      [this, alive = alive_](ICoreWebView2*,
                             ICoreWebView2ProcessFailedEventArgs* args) {
        COREWEBVIEW2_PROCESS_FAILED_KIND kind{};
        if (!*alive || args == nullptr ||
            FAILED(args->get_ProcessFailedKind(&kind))) {
          return;
        }
        if (kind == COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED ||
            kind == COREWEBVIEW2_PROCESS_FAILED_KIND_RENDER_PROCESS_EXITED) {
          Reset();
        }
      });
  EventRegistrationToken token{};
  view->add_ProcessFailed(failed, &token);
  failed->Release();
  view->Release();
  Resize();
  Navigate();
}

void DrmView::Navigate() {
  if (controller_ == nullptr || url_ == loaded_) return;
  ICoreWebView2* view = nullptr;
  if (FAILED(controller_->get_CoreWebView2(&view)) || view == nullptr) return;
  if (SUCCEEDED(view->Navigate(url_.c_str()))) loaded_ = url_;
  view->Release();
}

void DrmView::Resize() {
  RECT bounds{};
  if (controller_ == nullptr || !GetClientRect(host_, &bounds)) return;
  controller_->put_Bounds(bounds);
}

void DrmView::Reset() {
  loaded_.clear();
  creating_ = false;
  if (controller_ == nullptr) return;
  ICoreWebView2Controller* old = std::exchange(controller_, nullptr);
  old->Close();
  old->Release();
}

void DrmView::Fail() {
  Reset();
  Hide();
  if (on_failed_) on_failed_();
}
