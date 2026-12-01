#include "flutter_window.h"

#include <shobjidl.h>

#include <optional>
#include <utility>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT kMsgOpenNativeFilePicker = WM_APP + 102;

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
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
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

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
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
    case WM_APP + 101:
      // Asynchronous non-reentrant focus & capture restoration after external pickers.
      ::EnableWindow(hwnd, TRUE);
      if (::IsIconic(hwnd)) {
        ::ShowWindow(hwnd, SW_RESTORE);
      }
      ::SetForegroundWindow(hwnd);
      ::BringWindowToTop(hwnd);
      if (flutter_controller_ && flutter_controller_->view()) {
        HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
        if (view_hwnd != nullptr) {
          ::SendMessage(view_hwnd, WM_CANCELMODE, 0, 0);
          ::SetFocus(view_hwnd);
        }
      }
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
      ::EnableWindow(hwnd, TRUE);
      ::SetForegroundWindow(hwnd);
      ::BringWindowToTop(hwnd);
      if (flutter_controller_ && flutter_controller_->view()) {
        HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
        if (view_hwnd != nullptr) {
          ::SendMessage(view_hwnd, WM_CANCELMODE, 0, 0);
          ::SetFocus(view_hwnd);
        }
      }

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
