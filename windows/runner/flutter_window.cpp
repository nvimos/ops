#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Accessibility pointer size → physical px.
// Prefer HKCU\Control Panel\Cursors\CursorBaseSize (pixels; default ~32).
// Software\Microsoft\Accessibility\CursorSize is the 1–15 slider; used only when
// BaseSize is missing. Inferred map (docs + this machine size 4 → 80): N → 16*(N+1)
// (1→32, 6→112, 15→256). The value is the size at 100 % scale: Windows draws it times
// the display scale, so the Dart side takes it as logical px unchanged.
DWORD ReadCursorBaseSize() {
  DWORD size = 0;
  DWORD cb = sizeof(size);
  LSTATUS st = RegGetValueW(HKEY_CURRENT_USER, L"Control Panel\\Cursors",
                            L"CursorBaseSize", RRF_RT_REG_DWORD, nullptr, &size,
                            &cb);
  if (st == ERROR_SUCCESS && size > 0) {
    return size;
  }

  DWORD step = 0;
  cb = sizeof(step);
  st = RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Accessibility",
                    L"CursorSize", RRF_RT_REG_DWORD, nullptr, &step, &cb);
  if (st == ERROR_SUCCESS && step >= 1 && step <= 15) {
    return 16u * (step + 1u);
  }
  return 32;  // Windows default when neither value is present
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
  RegisterPointerChannel();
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

void FlutterWindow::RegisterPointerChannel() {
  pointer_channel_ =
      std::make_shared<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "nvimos/pointer",
          &flutter::StandardMethodCodec::GetInstance());
  last_cursor_base_size_ = ReadCursorBaseSize();
  pointer_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "cursorBaseSize") {
          last_cursor_base_size_ = ReadCursorBaseSize();
          result->Success(flutter::EncodableValue(
              static_cast<int>(last_cursor_base_size_)));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::NotifyPointerSizeIfChanged() {
  if (!pointer_channel_) {
    return;
  }
  const DWORD size = ReadCursorBaseSize();
  if (size == last_cursor_base_size_) {
    return;
  }
  last_cursor_base_size_ = size;
  pointer_channel_->InvokeMethod(
      "cursorBaseSizeChanged",
      std::make_unique<flutter::EncodableValue>(static_cast<int>(size)));
}

void FlutterWindow::OnDestroy() {
  pointer_channel_ = nullptr;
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
    case WM_SETTINGCHANGE:
      // Pointer size (and other metrics) may have changed; re-read CursorBaseSize.
      NotifyPointerSizeIfChanged();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
