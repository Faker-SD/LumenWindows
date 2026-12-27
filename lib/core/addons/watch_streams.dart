import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import '../data/addon_data.dart';
import '../data/iptv_copies.dart';
import '../data/look_data.dart';
import '../db.dart';
import '../sources/failure.dart';
import '../store.dart';
import 'addon_client.dart';
import 'stream_headers.dart' show rememberHeaders;
import 'stream_trim.dart';
import 'streams.dart';
import 'watch_rows.dart';

/// One addon's answer to "how can I watch this".
class StreamGroup {
  const StreamGroup({required this.addonId, required this.addonName, this.streams = const [], this.problem, this.loading = false, this.arrived = 0});
  final int addonId;
  final String addonName;
  final List<WatchStream> streams;
  final String? problem;
  final bool loading;

  /// When it answered, as a running count: lower came first. The list shows
  /// answers in this order, so a late one lands below what is already there.
  final int arrived;
}

// Tier 2, easy to change here.
/// How long an addon's streams stay in memory, so Back and open again costs
/// nothing. Never on disk: their links hold the person's key. Links of this
/// kind are resolved by the addon when played, so they stay good this long.
const streamsKeep = Duration(minutes: 10);

/// Most addon answers kept at once, about ten episodes' worth.
const streamsMost = 30;

/// How long one addon gets to list streams. Those that gather many others,
/// such as AIOStreams, often take several seconds, and each fills in its
/// own group, so a slow one holds up only itself.
const streamsWait = Duration(seconds: 15);

/// Most titles asked ahead at once, before anyone opens them.
const streamsAheadMost = 2;

/// The clock the memory goes by. Tests move it on.
DateTime Function() streamsNow = DateTime.now;

// Above this, reading a reply runs off the UI.
const _bigReply = 32 * 1024;

class _Answer {
  /// Done only once the memory knows how it went.
  late final Future<StreamGroup> future;

  /// Set once it answered well.
  StreamGroup? group;
  DateTime? at;
}

// By profile, addon and title, oldest first. A failure is let go once it is
// known, so the next look asks again.
final _kept = <String, _Answer>{};
final _ahead = <String>{};
var _arrivals = 0;

/// For tests, and when the person switches profile.
void clearStreamCache() {
  _kept.clear();
  _ahead.clear();
}

void _trim() {
  final now = streamsNow();
  _kept.removeWhere((_, a) => a.at != null && now.difference(a.at!) >= streamsKeep);
  while (_kept.length > streamsMost) {
    final old = _kept.entries.where((e) => e.value.at != null).firstOrNull;
    if (old == null) break;
    _kept.remove(old.key);
  }
}

List<WatchStream>? _parse(String body, int addonId, String addonName) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } catch (_) {
    return null;
  }
  return parseStreams(json, addonId: addonId, addonName: addonName);
}

// Asks once, reads the reply, and in a big one every stream, off the UI.
Future<List<WatchStream>> _read(AddonClient c, String path, int addonId, String addonName) async {
  if (c.base == vesperCatalogLink) return parseStreams(await c.fetch(path), addonId: addonId, addonName: addonName);
  final body = await c.fetchBody(path, wait: streamsWait);
  final out = body.length > _bigReply ? await Isolate.run(() => _parse(body, addonId, addonName)) : _parse(body, addonId, addonName);
  if (out != null) rememberHeaders(out);
  return out ?? (throw const AddonFailure(AddonProblem.badReply));
}

extension WatchStreams on Store {
  List<WatchAddon> _askers(String type, String id) => [
    for (final a in watchAddons(enabledOnly: true))
      if (a.manifest.serves('stream', type, id)) a,
  ];

  // Addon [a]'s answer for the title: kept, on its way, or asked now. The
  // profile is part of the key: each numbers its own addons from 1, and a
  // stream's link is signed with that person's own debrid key.
  _Answer _answer(WatchAddon a, String type, String id, {bool fresh = false}) {
    final key = '${activeProfile(db)}|${a.id}|$type|$id';
    final have = _kept[key];
    if (have != null && !fresh && (have.at == null || streamsNow().difference(have.at!) < streamsKeep)) return have;
    final ans = _Answer();
    ans.future = _ask(a, type, id).then((r) {
      if (_kept[key] == ans) {
        if (r.$2) {
          ans
            ..group = r.$1
            ..at = streamsNow();
        } else {
          _kept.remove(key);
        }
        _trim();
      }
      return r.$1;
    });
    _kept
      ..remove(key)
      ..[key] = ans;
    return ans;
  }

  // Never throws. A failure is shown, but not kept.
  Future<(StreamGroup, bool)> _ask(WatchAddon a, String type, String id) async {
    (StreamGroup, bool) done({List<WatchStream> streams = const [], String? problem, bool keep = true}) =>
        (StreamGroup(addonId: a.id, addonName: a.manifest.name, streams: streams, problem: problem, arrived: ++_arrivals), keep);
    try {
      final c = await addonClient(a.id);
      if (c == null) return done();
      return done(streams: await _read(c, 'stream/${Uri.encodeComponent(type)}/${Uri.encodeComponent(id)}.json', a.id, a.manifest.name));
    } on AddonFailure catch (e) {
      return done(problem: e.message, keep: false);
    } catch (_) {
      // Nothing to say: shown as no streams.
      return done(keep: false);
    }
  }

  /// Asks every addon that has streams for [id] at once. [onGroups] hears the
  /// whole list, in the person's addon order, at once with what is in memory
  /// and again each time an addon answers. An answer already on its way, as
  /// one asked ahead, is joined, not asked twice. [fresh] skips what is in memory.
  Future<void> loadStreams(String type, String id, void Function(List<StreamGroup> groups) heard, {bool fresh = false}) async {
    // Vesper's own filters, Settings, Playback, cut each addon's answer here.
    final trim = StreamTrim.read(watchPref);
    void onGroups(List<StreamGroup> g) => heard(trim.cutGroups(g));
    // add-ons off: Lumen's catalog plays from the TV source, its own copies only (the owner, 2026-12-23)
    if (moviesAddonsOff) {
      heard([const StreamGroup(addonId: iptvCopiesId, addonName: iptvCopiesName, loading: true)]);
      final meta = await loadMeta(type, id.split(':').first);
      var g = meta == null || meta.name.isEmpty
          ? const StreamGroup(addonId: iptvCopiesId, addonName: iptvCopiesName, problem: notInIptv)
          : await iptvStreams(type, id, meta.name);
      if (g.streams.isEmpty && g.problem == null) {
        g = StreamGroup(addonId: iptvCopiesId, addonName: iptvCopiesName, problem: type == 'series' && iptvCopiesOf('series', meta!.name).isNotEmpty ? episodeNotInIptv : notInIptv);
      }
      if (!closed) heard([g]);
      return;
    }
    final groups = <StreamGroup>[];
    final waits = <Future<void>>[];
    for (final (i, a) in _askers(type, id).indexed) {
      final ans = _answer(a, type, id, fresh: fresh);
      groups.add(ans.group ?? StreamGroup(addonId: a.id, addonName: a.manifest.name, loading: true));
      if (ans.group != null) continue;
      waits.add(ans.future.then((g) {
        groups[i] = g;
        if (!closed) onGroups(List.of(groups));
      }));
    }
    onGroups(List.of(groups));
    await Future.wait(waits);
  }

  /// Starts asking for [id]'s streams before anyone opens them, as when the
  /// pointer rests on an episode, so the list is often ready on click. At most
  /// [streamsAheadMost] titles at once; more are let go, never queued.
  void streamsAhead(String type, String id) {
    if (closed) return;
    final title = '${activeProfile(db)}|$type|$id';
    if (_ahead.contains(title) || _ahead.length >= streamsAheadMost) return;
    final waiting = [
      for (final a in _askers(type, id))
        if (_answer(a, type, id) case final ans when ans.at == null) ans.future,
    ];
    if (waiting.isEmpty) return;
    _ahead.add(title);
    unawaited(Future.wait(waiting).whenComplete(() => _ahead.remove(title)));
  }
}
