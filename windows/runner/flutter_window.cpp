#include "flutter_window.h"

#include <filesystem>
#include <optional>
#include <shellapi.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kTrayCallback = WM_APP + 1;
constexpr UINT kTrayId = 1;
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
  flutter::MethodChannel<flutter::EncodableValue> placement(
      flutter_controller_->engine()->messenger(), "odin/window",
      &flutter::StandardMethodCodec::GetInstance());
  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  placement.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "setAppearance") {
      const auto* light = std::get_if<bool>(call.arguments());
      if (!light) {
        result->Error("invalid-appearance");
      } else {
        SetAppearance(*light);
        result->Success();
      }
      return;
    }
    if (call.method_name() == "setIcon") {
      const auto* path = std::get_if<std::string>(call.arguments());
      if (!path || !SetIdentityIcon(std::filesystem::u8path(*path).wstring())) {
        result->Error("invalid-icon");
      } else {
        result->Success();
      }
      return;
    }
    if (call.method_name() != "configurePlacement") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("invalid-placement");
      return;
    }
    const auto profile_entry = args->find(flutter::EncodableValue("profile"));
    const auto width_entry = args->find(flutter::EncodableValue("clientWidth"));
    const auto height_entry = args->find(flutter::EncodableValue("windowHeight"));
    if (profile_entry == args->end() || width_entry == args->end() ||
        height_entry == args->end()) {
      result->Error("invalid-placement");
      return;
    }
    const auto* profile = std::get_if<std::string>(&profile_entry->second);
    const auto* width = std::get_if<int32_t>(&width_entry->second);
    const auto* height = std::get_if<int32_t>(&height_entry->second);
    if (profile == nullptr ||
        (*profile != "development" && *profile != "production") ||
        width == nullptr || *width <= 0 || height == nullptr || *height <= 0) {
      result->Error("invalid-placement");
      return;
    }
    ConfigurePlacement(*profile == "development" ? L"development" : L"production",
                       *width, *height);
    result->Success();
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

bool FlutterWindow::SetIdentityIcon(const std::wstring& path) {
  const UINT dpi = GetDpiForWindow(GetHandle());
  HICON large = static_cast<HICON>(LoadImageW(nullptr, path.c_str(), IMAGE_ICON,
      GetSystemMetricsForDpi(SM_CXICON, dpi), GetSystemMetricsForDpi(SM_CYICON, dpi),
      LR_LOADFROMFILE));
  HICON small_handle = static_cast<HICON>(LoadImageW(nullptr, path.c_str(), IMAGE_ICON,
      GetSystemMetricsForDpi(SM_CXSMICON, dpi), GetSystemMetricsForDpi(SM_CYSMICON, dpi),
      LR_LOADFROMFILE));
  if (!large || !small_handle) {
    if (large) DestroyIcon(large);
    if (small_handle) DestroyIcon(small_handle);
    return false;
  }
  SendMessageW(GetHandle(), WM_SETICON, ICON_BIG, reinterpret_cast<LPARAM>(large));
  SendMessageW(GetHandle(), WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(small_handle));
  if (large_icon_) DestroyIcon(large_icon_);
  if (small_icon_) DestroyIcon(small_icon_);
  large_icon_ = large;
  small_icon_ = small_handle;
  UpdateTrayIcon();
  return true;
}

void FlutterWindow::UpdateTrayIcon() {
  if (!small_icon_) return;
  NOTIFYICONDATAW tray = {};
  tray.cbSize = sizeof(tray);
  tray.hWnd = GetHandle();
  tray.uID = kTrayId;
  tray.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  tray.uCallbackMessage = kTrayCallback;
  tray.hIcon = small_icon_;
  wcscpy_s(tray.szTip, L"ODIN");
  if (!Shell_NotifyIconW(NIM_MODIFY, &tray)) Shell_NotifyIconW(NIM_ADD, &tray);
}

void FlutterWindow::ReleaseIdentityIcons(HWND window) {
  if (small_icon_) {
    NOTIFYICONDATAW tray = {};
    tray.cbSize = sizeof(tray);
    tray.hWnd = window;
    tray.uID = kTrayId;
    Shell_NotifyIconW(NIM_DELETE, &tray);
    SendMessageW(window, WM_SETICON, ICON_SMALL, 0);
    SendMessageW(window, WM_SETICON, ICON_BIG, 0);
    DestroyIcon(small_icon_);
    DestroyIcon(large_icon_);
    small_icon_ = nullptr;
    large_icon_ = nullptr;
  }
}

void FlutterWindow::OnDestroy() {
  ReleaseIdentityIcons(GetHandle());
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_DESTROY) ReleaseIdentityIcons(hwnd);
  if (message == taskbar_created_ && taskbar_created_ != 0) UpdateTrayIcon();
  if (message == kTrayCallback && lparam == WM_LBUTTONUP) {
    if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
    SetForegroundWindow(hwnd);
    return 0;
  }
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
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
