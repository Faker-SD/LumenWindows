import 'dart:ffi' show DynamicLibrary, DynamicLibraryExtension, Int32, IntPtr, Uint32;
import 'dart:io' show Platform;

import 'package:window_manager/window_manager.dart';

// What the Movies & Shows pop-out window (watch_popout_window.dart) asks of
// Windows itself, for the few things window_manager does not do: showing without
// taking the keyboard, handing it back to the main Vesper, and letting the
// main Vesper come forward. Plain calls into user32, the part of Windows that runs
// windows, through Dart's own FFI. No package.

/// Lets any app bring its window forward once. Windows otherwise refuses the
/// main Vesper, which is not the app in front while this window is.
void letOthersForward() {
  if (!Platform.isWindows) return;
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final allow = user32.lookupFunction<Int32 Function(Uint32), int Function(int)>('AllowSetForegroundWindow');
    allow(0xFFFFFFFF);
  } catch (_) {
    // Then the main window may only flash in the taskbar.
  }
}

/// Whether this window is on none of the screens there are now: the one it was on was unplugged.
Future<bool> offEveryScreen() async {
  if (!Platform.isWindows) return false;
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final on = user32.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('MonitorFromWindow');
    // MONITOR_DEFAULTTONULL.
    return on(await windowManager.getId(), 0) == 0;
  } catch (_) {
    return false;
  }
}

/// Shows the window, then gives the keyboard back to the main Vesper's window,
/// [main], where the person goes on browsing. Windows puts a new window in front
/// as it is made, before Vesper's own code runs, so it has to be handed back.
Future<void> showPopWindowQuietly(int? main) async {
  try {
    final id = await windowManager.getId();
    final user32 = DynamicLibrary.open('user32.dll');
    final show = user32.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>('ShowWindow');
    final front = user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('SetForegroundWindow');
    // SW_SHOWNOACTIVATE.
    show(id, 4);
    if (main != null && main != 0 && main != id) front(main);
  } catch (_) {
    await windowManager.show();
  }
}
