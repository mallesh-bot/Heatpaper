#ifndef RUNNER_DESKTOP_INTEGRATION_H_
#define RUNNER_DESKTOP_INTEGRATION_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// Heatpaper's Windows bits: tray icon, hide-to-tray on close, start at login,
// and setting the desktop wallpaper. Dart talks to it on "heatpaper/desktop".
class DesktopIntegration {
 public:
  DesktopIntegration(HWND window, flutter::BinaryMessenger* messenger);
  ~DesktopIntegration();

  // Returns a result if the message was handled here.
  std::optional<LRESULT> HandleMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void AddTrayIcon();
  void RemoveTrayIcon();
  void ShowWindowFront();
  void Quit();
  void ShowTrayMenu();

  HWND window_;
  bool quitting_ = false;
  bool told_about_tray_ = false;
  UINT taskbar_created_msg_;
  UINT show_window_msg_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_DESKTOP_INTEGRATION_H_
