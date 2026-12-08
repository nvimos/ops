#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

// The title says which build runs: "Ops" for a release build; a debug build adds the kind of run,
// from OPS_BUILD (`make live` sets "live"), else "dev".
static std::wstring WindowTitle() {
#ifdef NDEBUG
  return L"Ops";
#else
  wchar_t kind[32];
  DWORD n = ::GetEnvironmentVariableW(L"OPS_BUILD", kind, 32);
  return L"Ops (" + std::wstring(n > 0 && n < 32 ? kind : L"dev") + L")";
#endif
}

// This exe is a console-subsystem program (see CMakeLists.txt): from a shell it starts with the
// shell's console and its redirects, so `ops.exe --crawl` prints, redirects and returns its exit
// code like any command-line tool, and the shell waits for it.
int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(WindowTitle(), origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
