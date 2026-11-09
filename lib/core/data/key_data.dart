import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../store.dart';

const keysPref = 'keys.map';

/// One press: a key and the modifiers held with it.
class Bind {
  const Bind(this.key, {this.ctrl = false, this.shift = false, this.alt = false});
  final LogicalKeyboardKey key;
  final bool ctrl;
  final bool shift;
  final bool alt;

  /// Free to type, so it must stay quiet while a text box has focus.
  bool get typed => !ctrl && !alt;

  String get code => '${ctrl ? 'c' : ''}${shift ? 's' : ''}${alt ? 'a' : ''}:${key.keyId}';

  static Bind? parse(Object? text) {
    final parts = '$text'.split(':');
    final id = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (id == null) return null;
    return Bind(LogicalKeyboardKey(id), ctrl: parts[0].contains('c'), shift: parts[0].contains('s'), alt: parts[0].contains('a'));
  }

  bool same(Bind o) => code == o.code;

  String get label => [if (ctrl) 'Ctrl', if (alt) 'Alt', if (shift) 'Shift', keyName(key)].join(' ');
}

String keyName(LogicalKeyboardKey k) {
  const words = {'Arrow Up': 'Up', 'Arrow Down': 'Down', 'Arrow Left': 'Left', 'Arrow Right': 'Right', 'Escape': 'Esc', 'Numpad Add': 'Num +', 'Numpad Subtract': 'Num -', ' ': 'Space'};
  final name = k.keyLabel;
  if (name.isEmpty) return k.debugName ?? 'Key';
  if (name.trim().isEmpty) return 'Space';
  return words[name] ?? (name.length == 1 ? name.toUpperCase() : name);
}

/// Where a command works. A key can do different things in different places,
/// so only commands that can be reached at the same time compete for one.
enum KeyScope {
  anywhere('Anywhere'),
  player('While watching'),
  guide('On the Guide screen'),
  multi('On the Multi screen');

  const KeyScope(this.title);
  final String title;
}

const _d1 = LogicalKeyboardKey.digit1;
const _d2 = LogicalKeyboardKey.digit2;
const _d3 = LogicalKeyboardKey.digit3;
const _d4 = LogicalKeyboardKey.digit4;
const _d5 = LogicalKeyboardKey.digit5;
const _d6 = LogicalKeyboardKey.digit6;

/// Every command a key can be given. Commands with no starting key still work
/// once one is set, so nothing here is a label for something that does not exist.
enum Cmd {
  search('Search everything', KeyScope.anywhere, [Bind(LogicalKeyboardKey.keyK, ctrl: true), Bind(LogicalKeyboardKey.slash)]),
  shortcuts('Show this list', KeyScope.anywhere, [Bind(LogicalKeyboardKey.f1), Bind(LogicalKeyboardKey.question), Bind(LogicalKeyboardKey.question, shift: true), Bind(LogicalKeyboardKey.slash, shift: true)]),
  back('Go back', KeyScope.anywhere, [Bind(LogicalKeyboardKey.escape)]),
  fullscreen('Full screen', KeyScope.anywhere, [Bind(LogicalKeyboardKey.keyF)]),
  home('Go to Home', KeyScope.anywhere, [Bind(_d1, ctrl: true)]),
  live('Go to Live', KeyScope.anywhere, [Bind(_d2, ctrl: true)]),
  guide('Go to Guide', KeyScope.anywhere, [Bind(_d3, ctrl: true)]),
  sports('Go to Sports', KeyScope.anywhere, [Bind(_d4, ctrl: true)]),
  movies('Go to Movies', KeyScope.anywhere, [Bind(_d5, ctrl: true)]),
  series('Go to Series', KeyScope.anywhere, [Bind(_d6, ctrl: true)]),
  watch('Go to Movies & Shows', KeyScope.anywhere, [Bind(LogicalKeyboardKey.digit7, ctrl: true)]),
  settings('Open Settings', KeyScope.anywhere, [Bind(LogicalKeyboardKey.comma, ctrl: true)]),
  sizeUp('Larger interface', KeyScope.anywhere, [Bind(LogicalKeyboardKey.equal, ctrl: true), Bind(LogicalKeyboardKey.equal, ctrl: true, shift: true), Bind(LogicalKeyboardKey.numpadAdd, ctrl: true)]),
  sizeDown('Smaller interface', KeyScope.anywhere, [Bind(LogicalKeyboardKey.minus, ctrl: true), Bind(LogicalKeyboardKey.numpadSubtract, ctrl: true)]),
  sizeReset('Reset interface size', KeyScope.anywhere, [Bind(LogicalKeyboardKey.digit0, ctrl: true), Bind(LogicalKeyboardKey.numpad0, ctrl: true)]),
  quit('Close Vesper', KeyScope.anywhere, []),

  playPause('Play or pause', KeyScope.player, [Bind(LogicalKeyboardKey.space)]),
  channelUp('Previous channel in the list', KeyScope.player, [Bind(LogicalKeyboardKey.arrowUp), Bind(LogicalKeyboardKey.pageUp)]),
  channelDown('Next channel in the list', KeyScope.player, [Bind(LogicalKeyboardKey.arrowDown), Bind(LogicalKeyboardKey.pageDown)]),
  channelFirst('First channel', KeyScope.player, []),
  channelLast('Last channel', KeyScope.player, []),
  previousChannel('Back to the channel you were just on', KeyScope.player, [Bind(LogicalKeyboardKey.backspace)]),
  back10('Back 10 seconds', KeyScope.player, [Bind(LogicalKeyboardKey.arrowLeft), Bind(LogicalKeyboardKey.keyJ)]),
  forward10('Forward 10 seconds', KeyScope.player, [Bind(LogicalKeyboardKey.arrowRight)]),
  back60('Back 1 minute', KeyScope.player, [Bind(LogicalKeyboardKey.arrowLeft, shift: true)]),
  forward60('Forward 1 minute', KeyScope.player, [Bind(LogicalKeyboardKey.arrowRight, shift: true)]),
  toLive('Back to live', KeyScope.player, [Bind(LogicalKeyboardKey.keyL)]),
  popOut('Pop out', KeyScope.player, [Bind(LogicalKeyboardKey.keyP)]),
  mute('Mute or unmute', KeyScope.player, [Bind(LogicalKeyboardKey.keyM)]),
  volumeUp('Volume up', KeyScope.player, []),
  volumeDown('Volume down', KeyScope.player, []),
  guidePanel('Open channels and guide', KeyScope.player, [Bind(LogicalKeyboardKey.keyG)]),
  more('Open the More menu', KeyScope.player, [Bind(LogicalKeyboardKey.keyO)]),
  stats('Show or hide stream stats', KeyScope.player, [Bind(LogicalKeyboardKey.keyI)]),
  subtitles('Turn subtitles on or off', KeyScope.player, [Bind(LogicalKeyboardKey.keyC)]),
  nextAudio('Next audio track', KeyScope.player, []),
  aspect('Next picture shape', KeyScope.player, []),
  zoomIn('Zoom in', KeyScope.player, []),
  zoomOut('Zoom out', KeyScope.player, []),
  frameNext('Next frame', KeyScope.player, [Bind(LogicalKeyboardKey.period)]),
  framePrevious('Previous frame', KeyScope.player, [Bind(LogicalKeyboardKey.comma)]),
  record('Start or stop recording a live channel', KeyScope.player, [Bind(LogicalKeyboardKey.keyR)]),
  star('Star this channel', KeyScope.player, [Bind(LogicalKeyboardKey.keyD, ctrl: true)]),
  closePlayer('Close the open panel, or leave the player', KeyScope.player, [Bind(LogicalKeyboardKey.escape)]),

  dayBack('Previous day', KeyScope.guide, [Bind(LogicalKeyboardKey.bracketLeft)]),
  dayNext('Next day', KeyScope.guide, [Bind(LogicalKeyboardKey.bracketRight)]),
  guideNow('Jump to now', KeyScope.guide, []),

  layout('Next layout', KeyScope.multi, [Bind(LogicalKeyboardKey.keyL)]),
  maximize('Fill Multi with the sound tile, or go back to the grid', KeyScope.multi, [Bind(LogicalKeyboardKey.keyM)]);

  const Cmd(this.does, this.scope, this.keys);
  final String does;
  final KeyScope scope;
  final List<Bind> keys;
}

/// The saved keys laid over the ones Vesper starts with.
class KeyMap {
  KeyMap([Map<Cmd, Bind?>? changed]) : changed = changed ?? {};

  /// A null value means the command was left with no key.
  final Map<Cmd, Bind?> changed;

  static KeyMap read(String? text) {
    final out = <Cmd, Bind?>{};
    try {
      final m = jsonDecode(text ?? '{}') as Map<String, dynamic>;
      for (final c in Cmd.values) {
        if (m.containsKey(c.name)) out[c] = Bind.parse(m[c.name]);
      }
    } catch (_) {
      // A damaged preference only costs the changed keys.
    }
    return KeyMap(out);
  }

  String write() => jsonEncode({for (final e in changed.entries) e.key.name: e.value?.code});

  bool get isDefault => changed.isEmpty;
  List<Bind> of(Cmd c) => changed.containsKey(c) ? [?changed[c]] : c.keys;
  bool isChanged(Cmd c) => changed.containsKey(c);

  /// The words shown for a command. Two is enough: the rest are the same key on the number pad.
  List<String> labels(Cmd c) {
    return of(c).map((b) => b.label).toSet().take(2).toList();
  }

  static bool _meet(KeyScope a, KeyScope b) => a == b || a == KeyScope.anywhere || b == KeyScope.anywhere;

  /// Which other command already answers [b] wherever [c] would.
  Cmd? holder(Cmd c, Bind b) {
    for (final o in Cmd.values) {
      if (o != c && _meet(o.scope, c.scope) && of(o).any(b.same)) return o;
    }
    return null;
  }

  /// A new map with [c] on [b], or null for no key. See [holder] for what is free.
  KeyMap withKey(Cmd c, Bind? b) => KeyMap({...changed, c: b});

  /// The command in [scope] for a press.
  Cmd? hit(KeyScope scope, Bind press) {
    for (final c in Cmd.values) {
      if (c.scope == scope && of(c).any(press.same)) return c;
    }
    return null;
  }
}

KeyMap _kept = KeyMap();
String? _keptText;

extension KeyData on Store {
  /// Read on every key handler build, so it is parsed only when it changes.
  KeyMap get keys {
    final text = pref(keysPref);
    if (text != _keptText) {
      _keptText = text;
      _kept = KeyMap.read(text);
    }
    return _kept;
  }

  void saveKeys(KeyMap m) => setPref(keysPref, m.write());
  void resetKeys() => setPref(keysPref, '{}');
}
