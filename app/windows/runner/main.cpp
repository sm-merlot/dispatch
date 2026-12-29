#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "desktop.h"
#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  bool minimized = false, hidden = false;
  std::string link;
  for (const std::string& argument : GetCommandLineArguments()) {
    // After an update that nobody asked for.
    if (argument == "--minimized") minimized = true;
    // With Windows, or when it was closed before an update.
    if (argument == "--hidden") hidden = true;
    // An invitation, or a notification that was clicked: windows/installer.iss
    // has Windows open these with the app.
    if (argument.rfind("com.scme0.dispatch:", 0) == 0) link = argument;
  }

  // One at a time: a second one would open the same chats. The installer looks
  // for this name, too (windows/installer.iss).
  ::CreateMutexW(nullptr, FALSE, L"DispatchApp");
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND open = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Dispatch");
    if (open != nullptr && !minimized && !hidden) {
      ::AllowSetForegroundWindow(ASFW_ANY);
      COPYDATASTRUCT data = {Desktop::kOpen, static_cast<DWORD>(link.size()),
                             link.data()};
      ::SendMessageTimeoutW(open, WM_COPYDATA, 0,
                            reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                            5000, nullptr);
    }
    return EXIT_SUCCESS;
  }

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

  FlutterWindow window(project, minimized, hidden, link);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Dispatch", origin, size)) {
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
