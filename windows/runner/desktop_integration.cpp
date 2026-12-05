#include "desktop_integration.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shobjidl.h>

#include <string>

#include "resource.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kTrayId = 1;
constexpr UINT kMenuOpen = 1001;
constexpr UINT kMenuQuit = 1002;
constexpr wchar_t kRunKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValue[] = L"Heatpaper";

std::wstring Widen(const std::string& s) {
  if (s.empty()) return L"";
  int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
  std::wstring w(n, 0);
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n);
  return w;
}

std::string Narrow(const std::wstring& w) {
  if (w.empty()) return "";
  int n = ::WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
  std::string s(n, 0);
  ::WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), s.data(), n, nullptr, nullptr);
  return s;
}

std::wstring ExePath() {
  wchar_t buf[MAX_PATH];
  DWORD n = ::GetModuleFileNameW(nullptr, buf, MAX_PATH);
  return std::wstring(buf, n);
}

std::wstring StartupCommand() { return L"\"" + ExePath() + L"\" --hidden"; }

bool GetStartAtLogin() {
  wchar_t buf[1024];
  DWORD size = sizeof(buf);
  if (::RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValue, RRF_RT_REG_SZ, nullptr, buf, &size) != ERROR_SUCCESS) {
    return false;
  }
  return StartupCommand() == buf;  // stale entries (app moved) count as off
}

bool SetStartAtLogin(bool on);

// If "start with Windows" was on but points at an old location (e.g. before
// installing or after an update moved files), point it at this exe.
void RepairStartAtLogin() {
  wchar_t buf[1024];
  DWORD size = sizeof(buf);
  if (::RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValue, RRF_RT_REG_SZ, nullptr, buf, &size) == ERROR_SUCCESS &&
      StartupCommand() != buf) {
    SetStartAtLogin(true);
  }
}

bool SetStartAtLogin(bool on) {
  HKEY key;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, kRunKey, 0, KEY_SET_VALUE, &key) != ERROR_SUCCESS) return false;
  LSTATUS r;
  if (on) {
    std::wstring cmd = StartupCommand();
    r = ::RegSetValueExW(key, kRunValue, 0, REG_SZ, reinterpret_cast<const BYTE*>(cmd.c_str()),
                         (DWORD)((cmd.size() + 1) * sizeof(wchar_t)));
  } else {
    r = ::RegDeleteValueW(key, kRunValue);
    if (r == ERROR_FILE_NOT_FOUND) r = ERROR_SUCCESS;
  }
  ::RegCloseKey(key);
  return r == ERROR_SUCCESS;
}

// IDesktopWallpaper reads and sets what each monitor really shows (Windows 8+).
// The older SystemParametersInfo path is kept as a fallback.
IDesktopWallpaper* OpenDesktopWallpaper() {
  IDesktopWallpaper* dw = nullptr;
  if (FAILED(::CoCreateInstance(__uuidof(DesktopWallpaper), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&dw)))) return nullptr;
  return dw;
}

bool SetWallpaper(const std::wstring& path) {
  // "Fill" so the image covers the screen without bars.
  HKEY key;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, L"Control Panel\\Desktop", 0, KEY_SET_VALUE, &key) == ERROR_SUCCESS) {
    const wchar_t style[] = L"10";
    const wchar_t tile[] = L"0";
    ::RegSetValueExW(key, L"WallpaperStyle", 0, REG_SZ, reinterpret_cast<const BYTE*>(style), sizeof(style));
    ::RegSetValueExW(key, L"TileWallpaper", 0, REG_SZ, reinterpret_cast<const BYTE*>(tile), sizeof(tile));
    ::RegCloseKey(key);
  }
  bool ok = false;
  if (IDesktopWallpaper* dw = OpenDesktopWallpaper()) {
    dw->Enable(TRUE);
    dw->SetPosition(DWPOS_FILL);
    // nullptr = every monitor; this also stops a slideshow or "Windows spotlight" background.
    ok = SUCCEEDED(dw->SetWallpaper(nullptr, path.c_str()));
    dw->Release();
  }
  // Also update the classic setting so it survives sign-out and older shells agree.
  bool spi = ::SystemParametersInfoW(SPI_SETDESKWALLPAPER, 0, (PVOID)path.c_str(),
                                     SPIF_UPDATEINIFILE | SPIF_SENDWININICHANGE) != FALSE;
  return ok || spi;
}

std::wstring GetWallpaper() {
  if (IDesktopWallpaper* dw = OpenDesktopWallpaper()) {
    std::wstring result;
    UINT count = 0;
    if (SUCCEEDED(dw->GetMonitorDevicePathCount(&count)) && count > 0) {
      LPWSTR monitor = nullptr;
      if (SUCCEEDED(dw->GetMonitorDevicePathAt(0, &monitor))) {
        LPWSTR wp = nullptr;
        if (SUCCEEDED(dw->GetWallpaper(monitor, &wp)) && wp) {
          result = wp;
          ::CoTaskMemFree(wp);
        }
        ::CoTaskMemFree(monitor);
      }
    }
    dw->Release();
    if (!result.empty()) return result;
  }
  wchar_t buf[MAX_PATH] = {0};
  ::SystemParametersInfoW(SPI_GETDESKWALLPAPER, MAX_PATH, buf, 0);
  return buf;
}

}  // namespace

DesktopIntegration::DesktopIntegration(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window),
      taskbar_created_msg_(::RegisterWindowMessageW(L"TaskbarCreated")),
      show_window_msg_(::RegisterWindowMessageW(L"HeatpaperShowWindow")) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "heatpaper/desktop", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& name = call.method_name();
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    auto arg = [&](const char* k) -> const flutter::EncodableValue* {
      if (!args) return nullptr;
      auto it = args->find(flutter::EncodableValue(k));
      return it == args->end() ? nullptr : &it->second;
    };
    if (name == "setWallpaper") {
      const auto* p = arg("path");
      const auto* s = p ? std::get_if<std::string>(p) : nullptr;
      result->Success(flutter::EncodableValue(s != nullptr && SetWallpaper(Widen(*s))));
    } else if (name == "getWallpaper") {
      result->Success(flutter::EncodableValue(Narrow(GetWallpaper())));
    } else if (name == "getStartAtLogin") {
      result->Success(flutter::EncodableValue(GetStartAtLogin()));
    } else if (name == "setStartAtLogin") {
      const auto* v = arg("on");
      const bool* on = v ? std::get_if<bool>(v) : nullptr;
      result->Success(flutter::EncodableValue(on != nullptr && SetStartAtLogin(*on)));
    } else if (name == "screenSize") {
      // Physical pixels of the primary screen (the runner is per-monitor DPI aware).
      flutter::EncodableMap m;
      m[flutter::EncodableValue("width")] = flutter::EncodableValue(::GetSystemMetrics(SM_CXSCREEN));
      m[flutter::EncodableValue("height")] = flutter::EncodableValue(::GetSystemMetrics(SM_CYSCREEN));
      result->Success(flutter::EncodableValue(m));
    } else if (name == "show") {
      ShowWindowFront();
      result->Success();
    } else if (name == "quit") {
      result->Success();
      Quit();
    } else {
      result->NotImplemented();
    }
  });
  AddTrayIcon();
  RepairStartAtLogin();
}

DesktopIntegration::~DesktopIntegration() { RemoveTrayIcon(); }

void DesktopIntegration::AddTrayIcon() {
  NOTIFYICONDATAW nid = {sizeof(nid)};
  nid.hWnd = window_;
  nid.uID = kTrayId;
  nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  nid.uCallbackMessage = kTrayMessage;
  nid.hIcon = (HICON)::LoadImageW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
                                  ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON), 0);
  wcscpy_s(nid.szTip, L"Heatpaper");
  ::Shell_NotifyIconW(NIM_ADD, &nid);
}

void DesktopIntegration::RemoveTrayIcon() {
  NOTIFYICONDATAW nid = {sizeof(nid)};
  nid.hWnd = window_;
  nid.uID = kTrayId;
  ::Shell_NotifyIconW(NIM_DELETE, &nid);
}

void DesktopIntegration::ShowWindowFront() {
  if (::IsIconic(window_)) {
    ::ShowWindow(window_, SW_RESTORE);
  } else {
    ::ShowWindow(window_, SW_SHOW);
  }
  ::SetForegroundWindow(window_);
}

void DesktopIntegration::Quit() {
  quitting_ = true;
  RemoveTrayIcon();
  ::PostMessageW(window_, WM_CLOSE, 0, 0);
}

void DesktopIntegration::ShowTrayMenu() {
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open Heatpaper");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);
  POINT pt;
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(window_);  // so the menu closes when clicking elsewhere
  UINT cmd = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, 0, window_, nullptr);
  ::DestroyMenu(menu);
  if (cmd == kMenuOpen) ShowWindowFront();
  if (cmd == kMenuQuit) Quit();
}

std::optional<LRESULT> DesktopIntegration::HandleMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == show_window_msg_) {  // a second launch asked us to come forward
    ShowWindowFront();
    return 0;
  }
  if (message == taskbar_created_msg_) {  // Explorer restarted: put the icon back
    AddTrayIcon();
    return 0;
  }
  switch (message) {
    case kTrayMessage:
      switch (LOWORD(lparam)) {
        case WM_LBUTTONUP:
        case WM_LBUTTONDBLCLK:
          ShowWindowFront();
          return 0;
        case WM_RBUTTONUP:
        case WM_CONTEXTMENU:
          ShowTrayMenu();
          return 0;
      }
      return 0;
    case WM_CLOSE:
      if (quitting_) return std::nullopt;
      // Closing the window keeps Heatpaper running in the tray so the wallpaper rolls over at midnight.
      ::ShowWindow(hwnd, SW_HIDE);
      if (!told_about_tray_) {
        told_about_tray_ = true;
        NOTIFYICONDATAW nid = {sizeof(nid)};
        nid.hWnd = window_;
        nid.uID = kTrayId;
        nid.uFlags = NIF_INFO;
        wcscpy_s(nid.szInfoTitle, L"Heatpaper is still running");
        wcscpy_s(nid.szInfo, L"It keeps your wallpaper up to date. Right-click the tray icon to quit.");
        ::Shell_NotifyIconW(NIM_MODIFY, &nid);
      }
      return 0;
    case WM_ENDSESSION:
      quitting_ = true;
      return std::nullopt;
  }
  return std::nullopt;
}
