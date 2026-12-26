import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/addons/streams.dart';
import '../core/brain/addon_events.dart';
import '../core/db.dart' show Row0;
import '../core/popout_open.dart';
import '../core/popout_wire.dart';
import '../core/data/player_prefs.dart';
import '../core/engine.dart' show BufferSize;
import '../core/knobs.dart' show videoHwdec, videoOutput, videoSimple;
import '../core/store.dart';
import '../ui/look.dart';
import 'game_addon_preview.dart';
import 'game_addon_events.dart' show lastAddonPref;

// A game in a window of its own, to take to another screen while Lumen goes on here: from Multi (the owner,
// 2026-12-07: two monitors, one Lumen), and with a right click on a game in Sports or on an addon in its page
// (2026-12-26).

/// Tests put a stand-in here, since the real one is a second Lumen.
Future<PopLink> Function() startGameWindow = PopChild.start;

/// Tests choose; null leaves it to the device.
bool? gameWindowsChoice;

/// A game can go to its own window, on Windows: the pop-out window (ADR 0017) as a plain one.
bool get gameWindows => gameWindowsChoice ?? Platform.isWindows;

/// Where a game's window was last, as "x,y,width,height": the next one opens there, the other screen too.
const gameWindowPlacePref = 'popout.game_window';

/// The games in their own windows, kept so their pipes stay open; each closes itself when Lumen does.
final _open = <PopLink>[];

/// Starts a window playing [url], and in turn each of [more] when it doesn't play. The links go only over the
/// window's pipe, as the pop-out's do. False when the window would not start; [onFailed] when none played.
Future<bool> openGameWindow(Store s, String label, String url, {Map<String, String> headers = const {}, List<WatchStream> more = const [], VoidCallback? onFailed}) async {
  final PopLink link;
  try {
    link = await startGameWindow();
  } catch (_) {
    return false;
  }
  // a second one a little off the first, not hidden behind it
  final beside = _open.length * 36.0;
  _open.add(link);
  final next = more.where((w) => w.url != null && w.url != url).take(4).toList();

  void play(String url, Map<String, String> headers) {
    final kept = s.pref(gameWindowPlacePref)?.split(',').map(double.tryParse).toList();
    final place = kept != null && kept.length == 4 && !kept.contains(null) ? kept.cast<double>() : null;
    link.send(
      PopOpen(
        url: url,
        headers: headers,
        title: label,
        props: s.playerPrefs.engineProps(live: true),
        hwdec: videoHwdec,
        output: videoOutput,
        simple: videoSimple,
        buffer: s.pref('player.buffer') ?? BufferSize.standard.name,
        place: place == null ? null : [place[0] + beside, place[1] + beside, place[2], place[3]],
        game: true,
      ).toMsg(),
    );
  }

  link.messages.listen(
    (m) {
      switch (m.type) {
        case PopFrom.closed || PopFrom.expand:
          _open.remove(link);
        case PopFrom.place:
          final v = [for (final k in const ['x', 'y', 'w', 'h']) m.number(k)];
          // quietly: nothing on screen shows it
          if (!v.contains(null)) s.db.execute('INSERT OR REPLACE INTO pref (name, value) VALUES (?, ?)', [gameWindowPlacePref, v.map((x) => x!.toStringAsFixed(0)).join(',')]);
        case PopFrom.failed:
          if (next.isNotEmpty) {
            final w = next.removeAt(0);
            play(w.url!, w.headers);
          } else {
            link.send(const PopMsg(PopTo.close));
            onFailed?.call();
          }
      }
    },
    onDone: () => _open.remove(link),
    onError: (_) => _open.remove(link),
  );
  play(url, headers);
  return true;
}

void _say(ScaffoldMessengerState? at, String text) => at
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), width: 460));

/// [e]'s best stream in a window of its own, its others tried when it doesn't play. False when it has none now.
Future<bool> eventInWindow(BuildContext context, Row0 g, AddonEvent e) => _eventInWindow(context.storeOnce, ScaffoldMessenger.maybeOf(context), g, e);

Future<bool> _eventInWindow(Store s, ScaffoldMessengerState? at, Row0 g, AddonEvent e) async {
  final l = await addonEventLinks(s, e);
  if (l.isEmpty) return false;
  // the same game isn't left playing here too: twice the sound, and an addon may allow only one at a time
  stopAddonPreview('${g['id']}');
  final name = gameName(g);
  if (await openGameWindow(s, name, l.first.url!, headers: l.first.headers, more: l.skip(1).toList(), onFailed: () => _say(at, '$name did not play from ${e.addonName}. Its page has the other sources.'))) {
    at?.hideCurrentSnackBar();
  } else {
    _say(at, 'Its own window would not open.');
  }
  return true;
}

String gameName(Row0 g) => '${g['home'] ?? ''} v ${g['away'] ?? ''}';

/// The first of the addons that has [g] now, straight into a window of its own (the owner, 2026-12-26). The one
/// opened last goes first when it's among them.
Future<void> gameInWindow(BuildContext context, Row0 g) async {
  final s = context.storeOnce;
  final at = ScaffoldMessenger.maybeOf(context);
  final name = gameName(g);
  at
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Finding $name in your addons…'), width: 460, duration: const Duration(seconds: 40)));
  final came = StreamController<List<AddonEvent>>();
  unawaited(
    addonEventsFor(
      s,
      home: '${g['home'] ?? ''}',
      away: '${g['away'] ?? ''}',
      homeShort: '${g['home_short'] ?? ''}',
      awayShort: '${g['away_short'] ?? ''}',
      onSome: (l) => came.isClosed ? null : came.add(l),
    ).then<void>(came.add).catchError((Object _) {}).whenComplete(came.close),
  );
  final tried = <String>{};
  final fav = s.pref(lastAddonPref) ?? '';
  // as each addon answers: the first with something to play is enough
  await for (final l in came.stream) {
    for (final e in [...l.where((e) => e.addonName == fav), ...l.where((e) => e.addonName != fav)]) {
      if (!tried.add('${e.addonId}|${e.meta.id}')) continue;
      if (await _eventInWindow(s, at, g, e)) return;
    }
  }
  _say(at, tried.isEmpty ? 'None of your addons has $name right now.' : '$name has nothing to play yet.');
}

/// One line of a right-click menu.
PopupMenuItem<String> menuLine(String value, IconData icon, String text) => PopupMenuItem(
  value: value,
  child: Row(children: [Icon(icon, size: 19), const SizedBox(width: 12), Flexible(child: Text(text, style: ts(14.5, w: FontWeight.w500)))]),
);
