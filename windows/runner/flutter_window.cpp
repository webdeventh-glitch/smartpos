#include "flutter_window.h"

#include <shobjidl.h>

#include <optional>
#include <utility>
#include <vector>

#include "boot_logger.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT kMsgRestoreFlutterFocus = WM_APP + 101;
constexpr UINT kMsgOpenNativeFilePicker = WM_APP + 102;
constexpr UINT_PTR kTimerVerifyFocus = 0x5051;
constexpr UINT_PTR kTimerShowFallback = 0x5052;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                        static_cast<int>(utf8.size()), &wide[0], len);
  return wide;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int len = ::WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                  static_cast<int>(wide.size()), nullptr, 0,
                                  nullptr, nullptr);
  if (len <= 0) return std::string();
  std::string utf8(static_cast<size_t>(len), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                        static_cast<int>(wide.size()), &utf8[0], len, nullptr,
                        nullptr);
  return utf8;
}

std::vector<std::wstring> SplitPipeFilter(const std::string& pipe_filter) {
  std::vector<std::wstring> segments;
  size_t start = 0;
  while (start <= pipe_filter.size()) {
    size_t pos = pipe_filter.find('|', start);
    if (pos == std::string::npos) {
      segments.push_back(Utf8ToWide(pipe_filter.substr(start)));
      break;
    }
    segments.push_back(Utf8ToWide(pipe_filter.substr(start, pos - start)));
    start = pos + 1;
  }
  return segments;
}

bool ShowNativeOpenFileDialog(HWND owner,
                              const std::string& title,
                              const std::string& pipe_filter,
                              std::string* out_path,
                              bool* out_cancelled) {
  *out_cancelled = false;
  out_path->clear();

  IFileOpenDialog* file_open = nullptr;
  HRESULT hr = ::CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_ALL,
                                  IID_PPV_ARGS(&file_open));
  if (FAILED(hr) || file_open == nullptr) {
    return false;
  }

  DWORD options = 0;
  if (SUCCEEDED(file_open->GetOptions(&options))) {
    file_open->SetOptions(options | FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST |
                          FOS_FILEMUSTEXIST | FOS_NOCHANGEDIR);
  }

  if (!title.empty()) {
    std::wstring wide_title = Utf8ToWide(title);
    file_open->SetTitle(wide_title.c_str());
  }

  std::vector<std::wstring> segments = SplitPipeFilter(pipe_filter);
  std::vector<COMDLG_FILTERSPEC> specs;
  for (size_t i = 0; i + 1 < segments.size(); i += 2) {
    if (!segments[i].empty() && !segments[i + 1].empty()) {
      COMDLG_FILTERSPEC spec;
      spec.pszName = segments[i].c_str();
      spec.pszSpec = segments[i + 1].c_str();
      specs.push_back(spec);
    }
  }
  if (!specs.empty()) {
    file_open->SetFileTypes(static_cast<UINT>(specs.size()), specs.data());
    file_open->SetFileTypeIndex(1);
  }

  hr = file_open->Show(owner);
  bool success = false;
  if (SUCCEEDED(hr)) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(file_open->GetResult(&item)) && item != nullptr) {
      PWSTR file_path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &file_path)) &&
          file_path != nullptr) {
        *out_path = WideToUtf8(std::wstring(file_path));
        ::CoTaskMemFree(file_path);
        success = true;
      }
      item->Release();
    }
  } else if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    *out_cancelled = true;
    success = true;
  }

  file_open->Release();
  return success;
}

}  // namespace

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
  smartpos::BootLogger::Log(L"INFO", L"Creating FlutterViewController...");
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    std::wstring reason = L"FlutterViewController initialization failed (engine=";
    reason += flutter_controller_->engine() ? L"ok" : L"null";
    reason += L", view=";
    reason += flutter_controller_->view() ? L"ok" : L"null";
    reason += L"). Check graphics/DirectX drivers and data\\app.so.";
    smartpos::BootLogger::Log(L"FATAL", reason);
    return false;
  }
  smartpos::BootLogger::Log(L"INFO",
                            L"FlutterViewController engine and view ready.");
  RegisterPlugins(flutter_controller_->engine());

  file_picker_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "smartpos/native_file_picker",
          &flutter::StandardMethodCodec::GetInstance());

  file_picker_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "getWindowHandle") {
          const auto hwnd_int =
              static_cast<int64_t>(reinterpret_cast<intptr_t>(GetHandle()));
          result->Success(flutter::EncodableValue(hwnd_int));
          return;
        }
        if (call.method_name() == "restoreFocus") {
          if (GetHandle() != nullptr) {
            ::PostMessage(GetHandle(), kMsgRestoreFlutterFocus, 0, 0);
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() != "pickFile") {
          result->NotImplemented();
          return;
        }
        if (pending_pick_result_) {
          result->Error("BUSY", "File dialog is already open.");
          return;
        }
        pending_pick_title_ = "Select File";
        pending_pick_filter_ = "All Files (*.*)|*.*";
        if (const auto* args =
                std::get_if<flutter::EncodableMap>(call.arguments())) {
          auto title_it = args->find(flutter::EncodableValue("title"));
          if (title_it != args->end()) {
            if (const auto* t = std::get_if<std::string>(&title_it->second)) {
              pending_pick_title_ = *t;
            }
          }
          auto filter_it = args->find(flutter::EncodableValue("filter"));
          if (filter_it != args->end()) {
            if (const auto* f = std::get_if<std::string>(&filter_it->second)) {
              pending_pick_filter_ = *f;
            }
          }
        }
        pending_pick_result_ = std::move(result);
        ::PostMessage(GetHandle(), kMsgOpenNativeFilePicker, 0, 0);
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  window_shown_ = false;
  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (GetHandle() != nullptr) {
      ::KillTimer(GetHandle(), kTimerShowFallback);
    }
    if (!window_shown_) {
      window_shown_ = true;
      smartpos::BootLogger::Log(L"INFO", L"First Flutter frame ready; showing window.");
      this->Show();
    }
  });

  // Safety fallback: if frame 1 is delayed (e.g. slow GPU init), reveal the
  // window after 2.5s so Smart POS never hangs invisibly in Task Manager.
  if (GetHandle() != nullptr) {
    ::SetTimer(GetHandle(), kTimerShowFallback, 2500, nullptr);
  }

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ForceRestoreFlutterFocus(bool bounce_view_focus) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || !::IsWindow(hwnd)) {
    return;
  }

  ::EnableWindow(hwnd, TRUE);
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }

  if (::GetCapture() != nullptr) {
    ::ReleaseCapture();
  }

  HWND fg_hwnd = ::GetForegroundWindow();
  const DWORD fg_thread =
      fg_hwnd != nullptr ? ::GetWindowThreadProcessId(fg_hwnd, nullptr) : 0;
  const DWORD cur_thread = ::GetCurrentThreadId();
  bool attached = false;
  if (fg_thread != 0 && fg_thread != cur_thread) {
    attached = ::AttachThreadInput(cur_thread, fg_thread, TRUE) != FALSE;
  }

  ::BringWindowToTop(hwnd);
  ::SetForegroundWindow(hwnd);
  ::SetActiveWindow(hwnd);

  if (attached) {
    ::AttachThreadInput(cur_thread, fg_thread, FALSE);
  }

  HWND view_hwnd = nullptr;
  if (flutter_controller_ && flutter_controller_->view()) {
    view_hwnd = flutter_controller_->view()->GetNativeWindow();
  }

  if (view_hwnd != nullptr && ::IsWindow(view_hwnd)) {
    ::EnableWindow(view_hwnd, TRUE);
    restoring_focus_ = true;
    if (bounce_view_focus && ::GetFocus() == view_hwnd) {
      // Force a clean WM_KILLFOCUS -> WM_SETFOCUS transition on FLUTTERVIEW so
      // Flutter re-creates the caret, re-binds Win32 IME/TSF, and resyncs
      // ViewFocusState::kFocused + AppLifecycleState::resumed.
      ::SetFocus(hwnd);
    }
    ::SetFocus(view_hwnd);
    restoring_focus_ = false;
  } else {
    ::SetFocus(hwnd);
  }
}

void FlutterWindow::OnDestroy() {
  if (GetHandle() != nullptr) {
    ::KillTimer(GetHandle(), kTimerVerifyFocus);
    ::KillTimer(GetHandle(), kTimerShowFallback);
  }
  pending_pick_result_.reset();
  file_picker_channel_.reset();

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
    case WM_SETFOCUS:
      if (!restoring_focus_ && flutter_controller_ &&
          flutter_controller_->view()) {
        HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
        if (view_hwnd != nullptr && ::IsWindow(view_hwnd) &&
            ::GetFocus() != view_hwnd) {
          ::SetFocus(view_hwnd);
        }
      }
      break;
    case WM_MOUSEACTIVATE:
      if (LOWORD(lparam) == HTCLIENT && flutter_controller_ &&
          flutter_controller_->view()) {
        HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
        if (view_hwnd != nullptr && ::IsWindow(view_hwnd) &&
            ::GetFocus() != view_hwnd) {
          ::SetFocus(view_hwnd);
        }
      }
      break;
    case WM_PARENTNOTIFY: {
      const UINT child_event = LOWORD(wparam);
      if ((child_event == WM_LBUTTONDOWN || child_event == WM_RBUTTONDOWN ||
           child_event == WM_MBUTTONDOWN) &&
          flutter_controller_ && flutter_controller_->view()) {
        HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
        if (view_hwnd != nullptr && ::IsWindow(view_hwnd) &&
            ::GetFocus() != view_hwnd) {
          ::SetFocus(view_hwnd);
        }
      }
      break;
    }
    case WM_TIMER:
      if (wparam == kTimerShowFallback) {
        ::KillTimer(hwnd, kTimerShowFallback);
        if (!window_shown_) {
          window_shown_ = true;
          smartpos::BootLogger::Log(
              L"WARN",
              L"First frame exceeded 2500ms; forcing window visible.");
          this->Show();
        }
        return 0;
      }
      if (wparam == kTimerVerifyFocus) {
        ::KillTimer(hwnd, kTimerVerifyFocus);
        if (flutter_controller_ && flutter_controller_->view()) {
          HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
          if (view_hwnd != nullptr && ::IsWindow(view_hwnd) &&
              ::GetForegroundWindow() == hwnd && ::GetFocus() != view_hwnd) {
            ForceRestoreFlutterFocus(/*bounce_view_focus=*/false);
          }
        }
        return 0;
      }
      break;
    case kMsgRestoreFlutterFocus:
      ForceRestoreFlutterFocus(/*bounce_view_focus=*/true);
      ::SetTimer(hwnd, kTimerVerifyFocus, 100, nullptr);
      return 0;
    case kMsgOpenNativeFilePicker: {
      auto result = std::move(pending_pick_result_);
      std::string title = std::move(pending_pick_title_);
      std::string filter = std::move(pending_pick_filter_);
      if (!result) {
        return 0;
      }
      std::string picked_path;
      bool cancelled = false;
      const bool ok = ShowNativeOpenFileDialog(hwnd, title, filter,
                                               &picked_path, &cancelled);
      // Wait briefly if user double-clicked a file so VK_LBUTTON is released
      // before FLUTTERVIEW resumes pointer tracking.
      for (int i = 0; i < 35; ++i) {
        if ((::GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) break;
        ::Sleep(10);
      }
      // Restore Win32 enabled state, clear any stuck capture, and restore focus.
      ForceRestoreFlutterFocus(/*bounce_view_focus=*/true);
      ::SetTimer(hwnd, kTimerVerifyFocus, 100, nullptr);

      if (ok) {
        if (cancelled || picked_path.empty()) {
          result->Success(flutter::EncodableValue());
        } else {
          result->Success(flutter::EncodableValue(picked_path));
        }
      } else {
        result->Error("DIALOG_FAILED",
                      "Unable to open Windows IFileOpenDialog.");
      }
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
