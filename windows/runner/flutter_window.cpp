#include "flutter_window.h"

#include <optional>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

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
  placement.SetMethodCallHandler([this](const auto& call, auto result) {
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

void FlutterWindow::OnDestroy() {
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
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
