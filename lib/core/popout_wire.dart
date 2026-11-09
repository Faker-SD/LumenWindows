import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'log.dart';

// The Movies & Shows pop-out window is a second Vesper, started by the first
// with [popOutFlag] (ADR 0017). The two talk over the second one's own stdin
// and stdout: one JSON object per line. Only the open message carries the
// stream's link and the addon's headers, which hold the person's debrid key.
// They live in memory and the pipe only: never on the command line, in a
// file, an environment variable or the log. The log gets message types alone.

/// The argument that starts Vesper as the pop-out window.
const popOutFlag = '--popout';

/// Vesper to its pop-out window.
abstract final class PopTo {
  /// Play this. The only message with a link in it.
  static const open = 'open';

  /// Live TV started making sound in the main window.
  static const mute = 'mute';

  /// Stop, report the place, and close.
  static const close = 'close';
}

/// The pop-out window to Vesper.
abstract final class PopFrom {
  /// Where playback is. Every 10 seconds while playing, and on a pause.
  static const at = 'at';
  static const ended = 'ended';

  /// Back to the full player, from this place. The window then closes.
  static const expand = 'expand';

  /// Closed by its key, or by [PopTo.close]. The place comes with it.
  static const closed = 'closed';

  /// The stream would not play. No reason text: it could quote the link.
  static const failed = 'failed';

  /// The window moved or changed size.
  static const place = 'place';

  /// The person pressed something, so they are watching.
  static const touched = 'touched';
}

/// Fields that hold a link or a key. Only [PopTo.open] may carry them.
const popLinkFields = {'url', 'headers', 'subUrl', 'art'};

/// One message, one line of JSON.
class PopMsg {
  const PopMsg(this.type, [this.data = const {}]);
  final String type;
  final Map<String, Object?> data;

  /// The line to send. Link fields are dropped from anything but an open, so
  /// no other message can carry one by mistake.
  String encode() {
    final open = type == PopTo.open;
    return jsonEncode({
      't': type,
      for (final e in data.entries)
        if (open || !popLinkFields.contains(e.key)) e.key: e.value,
    });
  }

  /// Null for a line that is not a message.
  static PopMsg? decode(String line) {
    try {
      final j = jsonDecode(line);
      if (j is! Map || j['t'] is! String) return null;
      return PopMsg(j['t'] as String, {
        for (final e in j.entries)
          if (e.key != 't') '${e.key}': e.value,
      });
    } on FormatException {
      return null;
    }
  }

  int? integer(String k) => (data[k] as num?)?.toInt();
  double? number(String k) => (data[k] as num?)?.toDouble();
  String? text(String k) => data[k] is String ? data[k] as String : null;
  bool flag(String k) => data[k] == true;
}

/// A place in a message: milliseconds in, length, whether it plays, and the volume.
PopMsg popPlace(String type, {required Duration at, required Duration length, bool playing = false, double? volume}) =>
    PopMsg(type, {'ms': at.inMilliseconds, 'len': length.inMilliseconds, 'playing': playing, 'vol': ?volume});

/// One end of the pipe. [messages] may be listened to once, and holds what
/// comes in until then; it ends when the other end has gone.
abstract class PopLink {
  Stream<PopMsg> get messages;
  void send(PopMsg m);

  /// Stops the other end at once, for a window that stopped answering.
  void kill();
}

/// The lines coming in on [bytes], as messages. Anything else is skipped.
Stream<PopMsg> popMessages(Stream<List<int>> bytes) => bytes.transform(utf8.decoder).transform(const LineSplitter()).map(PopMsg.decode).where((m) => m != null).cast<PopMsg>();

/// The pop-out window, as Vesper sees it: a second Vesper with pipes.
class PopChild implements PopLink {
  PopChild._(this._p) {
    // Read and thrown away, so the child never blocks on a full pipe. It can
    // quote a link, so none of it is logged.
    _p.stderr.listen((_) {}, onError: (_) {});
    _p.stdin.done.catchError((_) {});
    unawaited(
      _p.exitCode.then((code) {
        _gone = true;
        vlog.info('popout', 'The pop-out window ended, code $code');
      }),
    );
  }

  final Process _p;
  bool _gone = false;

  /// Starts this same Vesper as the pop-out window.
  static Future<PopLink> start() async {
    final p = await Process.start(Platform.resolvedExecutable, const [popOutFlag]);
    vlog.info('popout', 'Started the pop-out window');
    return PopChild._(p);
  }

  @override
  Stream<PopMsg> get messages => popMessages(_p.stdout);

  @override
  void send(PopMsg m) {
    if (_gone) return;
    try {
      _p.stdin.writeln(m.encode());
    } catch (_) {
      // Gone between the check and the write. The messages end, which says so.
    }
  }

  @override
  void kill() => _p.kill();
}

/// Vesper's own stdin and stdout, as the pop-out window uses them.
class PopParent implements PopLink {
  @override
  Stream<PopMsg> get messages => popMessages(stdin);

  @override
  void send(PopMsg m) {
    try {
      stdout.writeln(m.encode());
    } catch (_) {
      // Vesper has gone, and stdin ends, which says so.
    }
  }

  /// Nothing to stop from this end: the window closes itself.
  @override
  void kill() {}
}
