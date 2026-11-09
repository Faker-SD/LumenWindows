import 'dart:io' show exit;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../core/data/key_data.dart';
import '../core/data/look_data.dart';
import '../core/data/profile_data.dart';
import '../core/store.dart';
import '../ui/controls.dart';
import '../ui/tv.dart';
import 'shortcuts_sheet.dart';

/// Where the person has been, so Back works on a desktop whose screens replace
/// each other rather than stack up.
class BackTrail {
  final _paths = <String>[];
  static const _most = 30;

  void visit(String path) {
    if (_paths.isNotEmpty && _paths.last == path) return;
    if (_paths.length >= 2 && _paths[_paths.length - 2] == path) {
      _paths.removeLast();
      return;
    }
    _paths.add(path);
    if (_paths.length > _most) _paths.removeAt(0);
  }

  /// The place before this one, or null at the start.
  String? back() {
    if (_paths.length < 2) return null;
    _paths.removeLast();
    return _paths.last;
  }
}

/// The screen a command goes to.
const cmdScreens = {
  Cmd.home: '/home',
  Cmd.live: '/live',
  Cmd.guide: '/guide',
  Cmd.sports: '/sports',
  Cmd.movies: '/movies',
  Cmd.series: '/series',
  Cmd.watch: '/watch',
  Cmd.settings: '/settings',
  Cmd.search: '/search',
};

/// Keys that work wherever you are. These run last, after anything focused has
/// had its say, so a screen's own use of a key always comes first. On a TV the
/// remote has its own handling and this never runs.
class AppKeys {
  AppKeys({required this.store, required this.go, required this.back, required this.sheet});
  final Store store;
  final void Function(String path) go;
  final VoidCallback back;
  final BuildContext? Function() sheet;

  static bool get _typing => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  /// The command for a press, or null when a text box should get the key instead.
  static Cmd? commandFor(KeyMap keys, Bind press, {required bool typing}) {
    if (typing && press.typed) return null;
    return keys.hit(KeyScope.anywhere, press);
  }

  KeyEventResult handle(KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final press = pressOf(e);
    final c = press == null ? null : commandFor(store.keys, press, typing: _typing);
    if (c == null) return KeyEventResult.ignored;
    // A held key repeats the size, and nothing else.
    if (e is KeyRepeatEvent && c != Cmd.sizeUp && c != Cmd.sizeDown) return KeyEventResult.handled;
    run(c);
    return KeyEventResult.handled;
  }

  void run(Cmd c) {
    final to = cmdScreens[c];
    if (to != null) {
      if (!store.needsProfilePick) go(to);
      return;
    }
    switch (c) {
      case Cmd.shortcuts:
        final at = sheet();
        if (at != null) showShortcutSheet(at);
      case Cmd.back:
        back();
      case Cmd.fullscreen:
        windowManager.isFullScreen().then((on) => windowManager.setFullScreen(!on));
      case Cmd.sizeUp:
        store.stepUiScale(1);
      case Cmd.sizeDown:
        store.stepUiScale(-1);
      case Cmd.sizeReset:
        store.setUiScale(1);
      case Cmd.quit:
        hasWindow ? windowManager.close() : exit(0);
      default:
        break;
    }
  }
}
