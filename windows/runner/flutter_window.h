#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // HKCU Control Panel\Cursors\CursorBaseSize (px), else Accessibility CursorSize → px.
  void RegisterPointerChannel();
  void NotifyPointerSizeIfChanged();

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Kept so WM_SETTINGCHANGE can push a new cursor size to Dart (nvimos/pointer).
  std::shared_ptr<flutter::MethodChannel<flutter::EncodableValue>> pointer_channel_;
  DWORD last_cursor_base_size_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
