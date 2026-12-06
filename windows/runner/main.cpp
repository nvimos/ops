#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cstdio>
#include <io.h>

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

// True for a handle that goes to a file, a pipe or NUL: output the user redirected, to be left alone.
// A console handle does not count: a program that starts without a console (a GUI program) may be
// handed one from its parent that does not work in it.
static bool IsRedirected(HANDLE handle) {
  if (handle == nullptr || handle == INVALID_HANDLE_VALUE) return false;
  DWORD type = ::GetFileType(handle);
  if (type == FILE_TYPE_DISK || type == FILE_TYPE_PIPE) return true;
  DWORD mode;
  return type == FILE_TYPE_CHAR && !::GetConsoleMode(handle, &mode);
}

// `ops.exe --crawl` prints a report. A GUI program starts without standard output; when the parent has
// a console and the handles were not redirected, point them at that console. Dart writes through the C
// runtime's descriptors 1 and 2, which were set up at startup and do not follow SetStdHandle: freopen
// opens the console on them (and sets the handles too).
static void BindToConsole(DWORD id, int fd) {
  if (IsRedirected(::GetStdHandle(id))) return;
  HANDLE console = ::CreateFileW(L"CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                 nullptr, OPEN_EXISTING, 0, nullptr);
  if (console == INVALID_HANDLE_VALUE) return;
  int opened = _open_osfhandle(reinterpret_cast<intptr_t>(console), 0);
  if (opened < 0) return;
  _dup2(opened, fd);
  _close(opened);
  ::SetStdHandle(id, reinterpret_cast<HANDLE>(_get_osfhandle(fd)));
}

static void BindConsoleStdio() {
  BindToConsole(STD_OUTPUT_HANDLE, 1);
  BindToConsole(STD_ERROR_HANDLE, 2);
  // The engine keeps its own copy of the output streams from startup: tell it they moved, as the
  // template's CreateAndAttachConsole does after it opens a console.
  FlutterDesktopResyncOutputStreams();
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }
  // A flag on the command line (`--crawl`, or a typo of it) prints to the terminal.
  if (std::wstring(command_line).find(L"--") != std::wstring::npos) {
    BindConsoleStdio();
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
