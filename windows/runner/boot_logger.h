#ifndef RUNNER_BOOT_LOGGER_H_
#define RUNNER_BOOT_LOGGER_H_

#include <windows.h>

#include <cstdio>
#include <string>

namespace smartpos {

class BootLogger {
 public:
  static std::wstring GetExeDirectory() {
    wchar_t path[MAX_PATH] = {0};
    DWORD len = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (len == 0 || len >= MAX_PATH) {
      return L".";
    }
    std::wstring full(path, len);
    size_t slash = full.find_last_of(L"\\/");
    return (slash != std::wstring::npos) ? full.substr(0, slash) : L".";
  }

  static std::wstring GetLogFilePath() {
    wchar_t base[MAX_PATH] = {0};
    DWORD n = ::GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) {
      n = ::GetEnvironmentVariableW(L"APPDATA", base, MAX_PATH);
    }
    if (n > 0 && n < MAX_PATH) {
      std::wstring root(base, n);
      std::wstring app_dir = root + L"\\SmartPOS";
      std::wstring logs_dir = app_dir + L"\\logs";
      ::CreateDirectoryW(app_dir.c_str(), nullptr);
      ::CreateDirectoryW(logs_dir.c_str(), nullptr);
      std::wstring candidate = logs_dir + L"\\startup_crash.log";
      HANDLE h = ::CreateFileW(candidate.c_str(), FILE_APPEND_DATA,
                               FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                               OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
      if (h != INVALID_HANDLE_VALUE) {
        ::CloseHandle(h);
        return candidate;
      }
    }
    wchar_t temp[MAX_PATH] = {0};
    DWORD tn = ::GetTempPathW(MAX_PATH, temp);
    if (tn > 0 && tn < MAX_PATH) {
      return std::wstring(temp, tn) + L"SmartPOS_startup_crash.log";
    }
    return L"SmartPOS_startup_crash.log";
  }

  static void Log(const std::wstring& level, const std::wstring& message) {
    SYSTEMTIME st{};
    ::GetLocalTime(&st);
    wchar_t ts[64] = {0};
    std::swprintf(ts, 64, L"[%04u-%02u-%02u %02u:%02u:%02u.%03u] ",
                  st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute,
                  st.wSecond, st.wMilliseconds);

    std::wstring line = std::wstring(ts) + L"[" + level + L"] " + message + L"\r\n";

    int utf8_len = ::WideCharToMultiByte(
        CP_UTF8, 0, line.data(), static_cast<int>(line.size()), nullptr, 0,
        nullptr, nullptr);
    if (utf8_len <= 0) {
      return;
    }
    std::string utf8(static_cast<size_t>(utf8_len), '\0');
    ::WideCharToMultiByte(CP_UTF8, 0, line.data(), static_cast<int>(line.size()),
                          &utf8[0], utf8_len, nullptr, nullptr);

    std::wstring log_path = GetLogFilePath();
    HANDLE h = ::CreateFileW(log_path.c_str(), FILE_APPEND_DATA,
                             FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                             OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h != INVALID_HANDLE_VALUE) {
      DWORD written = 0;
      ::WriteFile(h, utf8.data(), static_cast<DWORD>(utf8.size()), &written,
                  nullptr);
      ::FlushFileBuffers(h);
      ::CloseHandle(h);
    }
  }

  static void ShowFatalError(const std::wstring& title,
                             const std::wstring& detail) {
    std::wstring log_path = GetLogFilePath();
    Log(L"FATAL", title + L" — " + detail);
    std::wstring body = detail +
                        L"\r\n\r\nDiagnostic log saved at:\r\n" + log_path +
                        L"\r\n\r\nPlease share this log file with Smart POS Support.";
    ::MessageBoxW(nullptr, body.c_str(), title.c_str(),
                  MB_OK | MB_ICONERROR | MB_TOPMOST);
  }

  static bool FileOrDirExists(const std::wstring& path) {
    DWORD attrs = ::GetFileAttributesW(path.c_str());
    return attrs != INVALID_FILE_ATTRIBUTES;
  }

  static bool CheckRequiredAssets() {
    std::wstring exe_dir = GetExeDirectory();
    std::wstring icu = exe_dir + L"\\data\\icudtl.dat";
    std::wstring assets = exe_dir + L"\\data\\flutter_assets";
    if (!FileOrDirExists(icu)) {
      ShowFatalError(
          L"Smart POS Startup Error — Missing ICU Data",
          L"Required file not found:\r\n" + icu +
              L"\r\n\r\nReinstall Smart POS Enterprise or check if antivirus quarantined application files.");
      return false;
    }
    if (!FileOrDirExists(assets)) {
      ShowFatalError(
          L"Smart POS Startup Error — Missing App Assets",
          L"Required folder not found:\r\n" + assets +
              L"\r\n\r\nReinstall Smart POS Enterprise or check if antivirus quarantined application files.");
      return false;
    }
#ifndef _DEBUG
    std::wstring app_so = exe_dir + L"\\data\\app.so";
    if (!FileOrDirExists(app_so)) {
      ShowFatalError(
          L"Smart POS Startup Error — Missing App Binary",
          L"Required file not found:\r\n" + app_so +
              L"\r\n\r\nReinstall Smart POS Enterprise or check if antivirus quarantined application files.");
      return false;
    }
#endif
    return true;
  }

  static LONG WINAPI UnhandledExceptionHandler(EXCEPTION_POINTERS* info) {
    wchar_t buf[512] = {0};
    DWORD code = (info && info->ExceptionRecord)
                     ? info->ExceptionRecord->ExceptionCode
                     : 0;
    void* addr = (info && info->ExceptionRecord)
                     ? info->ExceptionRecord->ExceptionAddress
                     : nullptr;

    wchar_t mod_path[MAX_PATH] = {0};
    HMODULE hmod = nullptr;
    if (addr != nullptr &&
        ::GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                                 GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                             reinterpret_cast<LPCWSTR>(addr), &hmod) &&
        hmod != nullptr) {
      ::GetModuleFileNameW(hmod, mod_path, MAX_PATH);
    }

    std::swprintf(
        buf, 512,
        L"Unhandled native exception 0x%08lX at address 0x%p (module: %ls). ExeDir: %ls",
        static_cast<unsigned long>(code), addr,
        mod_path[0] ? mod_path : L"unknown", GetExeDirectory().c_str());

    ShowFatalError(
        L"Smart POS Crashed Unexpectedly",
        std::wstring(L"Smart POS encountered a fatal system error and had to close.\r\n\r\n") +
            buf);
    return EXCEPTION_EXECUTE_HANDLER;
  }

  static void InstallCrashHandler() {
    ::SetUnhandledExceptionFilter(UnhandledExceptionHandler);
  }
};

}  // namespace smartpos

#endif  // RUNNER_BOOT_LOGGER_H_
