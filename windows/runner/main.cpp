#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "boot_logger.h"
#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  smartpos::BootLogger::InstallCrashHandler();
  smartpos::BootLogger::Log(
      L"INFO", L"Smart POS starting. ExeDir=" +
                   smartpos::BootLogger::GetExeDirectory());

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  if (!smartpos::BootLogger::CheckRequiredAssets()) {
    return EXIT_FAILURE;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  const HRESULT com_hr = ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (FAILED(com_hr)) {
    wchar_t com_buf[128] = {0};
    std::swprintf(com_buf, 128, L"CoInitializeEx failed with HRESULT 0x%08lX",
                  static_cast<unsigned long>(com_hr));
    smartpos::BootLogger::Log(L"WARN", com_buf);
  }

  flutter::DartProject project(L"data");

  // Run Dart UI isolate on a dedicated thread separate from the Win32 platform
  // message loop so modal OS dialogs, focus transitions, and external pickers
  // never deadlock or freeze Flutter's input pipeline on Windows.
  project.set_ui_thread_policy(flutter::UIThreadPolicy::RunOnSeparateThread);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Smart POS System", origin, size)) {
    wchar_t err_buf[256] = {0};
    std::swprintf(
        err_buf, 256,
        L"Failed to initialize Smart POS window (Win32 error %lu). "
        L"This usually indicates outdated graphics/DirectX drivers, missing "
        L"Visual C++ 2015-2022 Redistributable (x64), or antivirus interference.",
        static_cast<unsigned long>(::GetLastError()));
    smartpos::BootLogger::ShowFatalError(L"Smart POS Failed to Launch", err_buf);
    if (SUCCEEDED(com_hr)) {
      ::CoUninitialize();
    }
    return EXIT_FAILURE;
  }
  smartpos::BootLogger::Log(L"INFO", L"Main FlutterWindow created cleanly.");
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  smartpos::BootLogger::Log(L"INFO", L"Smart POS message loop exited cleanly.");
  if (SUCCEEDED(com_hr)) {
    ::CoUninitialize();
  }
  return EXIT_SUCCESS;
}
