#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

// Keys sent by software, such as the Win+V panel pressing Ctrl+V, arrive with no
// scan code. Flutter tells keys apart by scan code, so it takes Ctrl and V for one
// key, lets go of Ctrl before V, and the paste is lost. This fills in the real code.
static void FillScanCode(MSG* msg) {
  const UINT m = msg->message;
  if (m != WM_KEYDOWN && m != WM_KEYUP && m != WM_SYSKEYDOWN && m != WM_SYSKEYUP) {
    return;
  }
  if (((msg->lParam >> 16) & 0xFF) != 0) {
    return;
  }
  const UINT code = ::MapVirtualKeyW(static_cast<UINT>(msg->wParam), MAPVK_VK_TO_VSC_EX);
  if ((code & 0xFF) == 0) {
    return;
  }
  msg->lParam |= static_cast<LPARAM>(code & 0xFF) << 16;
  if ((code & 0xFF00) != 0) {
    msg->lParam |= static_cast<LPARAM>(1) << 24;
  }
}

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
  if (!window.Create(L"vesper", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    FillScanCode(&msg);
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
