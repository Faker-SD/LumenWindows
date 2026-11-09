import 'package:flutter/material.dart';

import '../core/data/capture_data.dart';
import '../core/db.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/look.dart';
import 'player_guide.dart' show span;

/// How long a clip can be, from what was just on screen.
const clipLengths = [(Duration(seconds: 30), '30 seconds'), (Duration(minutes: 1), '1 minute'), (Duration(minutes: 5), '5 minutes')];

// A clip a few seconds short of what was asked for is still that clip.
const _clipSlack = Duration(seconds: 5);

/// Asks how much of what was just watched to keep, then saves it under
/// Recordings, Clips. A channel that can't be clipped says why instead.
Future<void> saveClipFrom(BuildContext context, Engine e, Store s, {required String? itemId, required String title}) async {
  void say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), width: 460));
  if (!e.canClip || itemId == null) {
    return say(e.current?.live == true ? 'This channel can\'t be clipped. Clips work on most live channels, but not this kind of stream.' : 'Clips are for live channels.');
  }
  final reach = e.clipReach;
  if (reach < const Duration(seconds: 10)) return say('Keep watching for a few more seconds, then try again.');
  final pick = await showDialog<Duration>(
    context: context,
    builder: (d) {
      final open = [for (final (len, _) in clipLengths) reach + _clipSlack >= len];
      return AlertDialog(
        title: Text('Save a clip', style: ts(21, w: FontWeight.w600)),
        content: SizedBox(width: 420, child: Text('Keeps what you just watched. ${span(reach)} is held right now, up to five minutes.', style: ts(15, c: Ink0.dim))),
        actions: [
          Action0('Cancel', onTap: () => Navigator.of(d).pop()),
          for (final (i, (len, label)) in clipLengths.indexed)
            Action0('Last $label', main: i == 1, start: i == open.lastIndexWhere((o) => o), onTap: open[i] ? () => Navigator.of(d).pop(len) : null),
        ],
      );
    },
  );
  if (pick == null) return;
  final length = pick > reach ? reach : pick;
  final stamp = nowS();
  final name = '$title clip';
  final out = await s.clipFilePath(name, stamp);
  if (await e.saveClip(length, out)) {
    s.addClip(itemId, name, out, stamp - length.inSeconds, stamp);
    say('Clip saved. It is under Recordings, in Clips.');
  } else {
    say('That clip could not be saved. Try a shorter one.');
  }
}
