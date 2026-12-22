import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../ui/look.dart';
import 'sync_corner.dart';

/// Minimize, maximize and close, for a window drawn without the system's frame.
class WindowKeys extends StatelessWidget {
  const WindowKeys({super.key, this.color = Ink0.dim});
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      // what the account is doing, when it's worth saying (sync_corner.dart)
      const SyncCorner(),
      WindowKey(Icons.remove_rounded, 'Minimize', minimizeWindow, color: color),
      // the whole screen, the taskbar too (F does the same)
      WindowKey(Icons.fullscreen_rounded, 'Full screen (F)', () async => windowManager.setFullScreen(!await windowManager.isFullScreen()), color: color),
      WindowKey(Icons.crop_square_rounded, 'Maximize', () async => await windowManager.isMaximized() ? windowManager.unmaximize() : windowManager.maximize(), color: color),
      WindowKey(Icons.close_rounded, 'Close', windowManager.close, color: color),
    ],
  );
}

/// Minimize, from full screen too: Windows won't minimize a full-screen window, so it leaves full screen
/// first and goes back into it when the window comes back (the owner, 2026-12-02).
Future<void> minimizeWindow() async {
  if (await windowManager.isFullScreen()) {
    await windowManager.setFullScreen(false);
    _BackFull.on();
  }
  await windowManager.minimize();
}

class _BackFull with WindowListener {
  static final _one = _BackFull();
  static bool _listening = false;
  bool _pending = false;

  static void on() {
    _one._pending = true;
    if (!_listening) {
      windowManager.addListener(_one);
      _listening = true;
    }
  }

  @override
  void onWindowRestore() => _back();

  void _back() {
    if (!_pending) return;
    _pending = false;
    windowManager.setFullScreen(true);
  }
}

class WindowKey extends StatelessWidget {
  const WindowKey(this.icon, this.tip, this.onTap, {super.key, this.color = Ink0.dim});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final Color color;
  @override
  // Lumen's orange under the mouse, nothing otherwise (the owner, 2026-12-02)
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: tip,
    iconSize: 15,
    visualDensity: VisualDensity.compact,
    hoverColor: context.accent.withValues(alpha: 0.85),
    icon: Icon(icon, color: color),
  );
}
