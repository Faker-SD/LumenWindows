import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../log.dart';
import '../sources/skip_segments.dart';
import '../sources/stremio.dart';
import '../store.dart';
import 'addon_data.dart';
import 'our_addons.dart';
import 'addon_prefs.dart';

/// How a title's stream is chosen when Play is pressed.
const streamPicks = {'manual': 'I choose', 'first': 'The first one', 'pattern': 'The first matching a pattern'};

/// Ready patterns for picking a stream, as in Nuvio's presets.
const patternPresets = {'Best quality': r'2160p|4K|UHD|Remux', 'Full HD': r'1080p', 'HDR or Dolby Vision': r'HDR|DV|Dolby ?Vision', 'Small files': r'720p|480p', 'Cached on debrid': r'\+|⚡|cached|instant'};

// The last stream that played for a title or episode, kept for this session
// only: its address can carry a debrid key, so it is never written down.
final _lastLink = <String, ({AddonStream stream, DateTime at})>{};
final _skips = <String, Future<List<SkipPart>>>{};

// Streams asked for ahead, as a title's page opens, so Play has one at once.
// In memory only, for ten minutes: their addresses can carry a debrid key.
class _Ask {
  final at = DateTime.now();
  DateTime? firstAt;
  List<FoundStream> got = const [];
  bool finished = false;
  final waiters = <void Function()>[];
  void tell() {
    for (final w in [...waiters]) {
      w();
    }
  }
}

final _asks = <String, _Ask>{};
const _askKeep = Duration(minutes: 10);

// How stream addons mark a file the debrid service already holds.
final _cached = RegExp(r'(⚡|\[\+\]|\bcached\b|\b(RD|AD|PM|TB|DL)\+)', caseSensitive: false);

/// The Movies and Series player's settings, under Settings, Streams and
/// Player, and what it fetches as an episode or film starts.
extension PlayExtras on Store {
  bool _flag(String name, {bool first = true}) => (pref('addons.$name') ?? (first ? '1' : '0')) == '1';
  void _flagTo(String name, bool v) => setPref('addons.$name', v ? '1' : '0');

  /// Manual, the first stream, or the first matching [streamPattern].
  String get streamPick {
    final v = pref('addons.pick');
    // The owner asked for Play to start at once: the first stream, unless changed in Settings.
    return streamPicks.containsKey(v) ? v! : 'first';
  }

  set streamPick(String v) => setPref('addons.pick', v);
  String get streamPattern => pref('addons.pattern') ?? patternPresets['Best quality']!;
  set streamPattern(String v) => setPref('addons.pattern', v);

  /// Seconds to wait for more addons to answer before picking, 0 for the first answer.
  int get pickWait => int.tryParse(pref('addons.pick_wait') ?? '') ?? 1;
  set pickWait(int v) => setPref('addons.pick_wait', '$v');

  bool get reuseLastLink => _flag('reuse_link');
  set reuseLastLink(bool v) => _flagTo('reuse_link', v);

  // Next episode.
  bool get preferBinge => _flag('binge');
  set preferBinge(bool v) => _flagTo('binge', v);

  /// When the next episode card comes: 'seconds' before the end, or at a 'percent'.
  String get nextWhen => pref('addons.next_when') == 'percent' ? 'percent' : 'seconds';
  set nextWhen(String v) => setPref('addons.next_when', v);
  int get nextSeconds => int.tryParse(pref('addons.next_s') ?? '') ?? 40;
  set nextSeconds(int v) => setPref('addons.next_s', '$v');
  int get nextPercent => int.tryParse(pref('addons.next_pct') ?? '') ?? 96;
  set nextPercent(int v) => setPref('addons.next_pct', '$v');

  /// The next episode starts by itself after its countdown.
  bool get autoNextEpisode => _flag('auto_next');
  set autoNextEpisode(bool v) => _flagTo('auto_next', v);

  /// After this many episodes in a row with no press, Vesper asks if anyone is still watching. Zero is never.
  /// On by default after one (someone asleep: the owner, 2026-12-07).
  int get stillWatchingAfter => int.tryParse(pref('addons.still') ?? '') ?? 2;

  /// Whether to stop and ask now, after [quiet] episodes in a row with no press.
  bool stillAsk(int quiet) => stillWatchingAfter > 0 && quiet >= stillWatchingAfter;
  set stillWatchingAfter(int v) => setPref('addons.still', '$v');

  // Films.
  bool get filmRecommendations => _flag('recs');
  set filmRecommendations(bool v) => _flagTo('recs', v);

  // Skipping.
  bool get skipButtons => _flag('skip');
  set skipButtons(bool v) => _flagTo('skip', v);
  bool autoSkips(String kind) => _flag('auto_skip_$kind', first: false);
  void setAutoSkip(String kind, bool v) => _flagTo('auto_skip_$kind', v);

  // Pausing.
  bool get pauseDetails => _flag('pause_details');
  set pauseDetails(bool v) => _flagTo('pause_details', v);

  // Subtitles from addons.
  bool get addonSubtitles => _flag('subs');
  set addonSubtitles(bool v) => _flagTo('subs', v);

  /// The stream to play for [key] (a film id or an episode's video id), when
  /// the last one should be used again.
  AddonStream? lastLink(String key) {
    final l = _lastLink[key];
    if (!reuseLastLink || l == null || DateTime.now().difference(l.at).inHours >= 6) return null;
    return l.stream;
  }

  void keepLastLink(String key, AddonStream s) => _lastLink[key] = (stream: s, at: DateTime.now());

  /// Picks from [all] as Settings, Streams says, or null for the owner to choose.
  AddonStream? pickStream(List<FoundStream> all, {String? binge, String? addon}) {
    final list = arrangeStreams(all, sort: streamSort, hide: streamHide);
    if (list.isEmpty) return null;
    if (binge != null && preferBinge) {
      final same = list.where((f) => f.stream.binge == binge).firstOrNull;
      if (same != null) return same.stream;
    }
    if (addon != null) {
      final same = list.where((f) => f.addon == addon).firstOrNull;
      if (same != null && streamPick != 'pattern') return same.stream;
    }
    switch (streamPick) {
      case 'first':
        // A stream the debrid service already holds starts at once and seldom fails.
        return (list.where((f) => _cached.hasMatch('${f.stream.name} ${f.stream.title}')).firstOrNull ?? list.first).stream;
      case 'pattern':
        try {
          final re = RegExp(streamPattern, caseSensitive: false);
          final hit = list.where((f) => re.hasMatch('${f.stream.name} ${f.stream.title} ${f.addon}')).firstOrNull;
          return (hit ?? (addon != null ? list.first : null))?.stream;
        } on FormatException {
          return list.first.stream;
        }
      default:
        return addon != null ? list.first.stream : null;
    }
  }

  _Ask _askFor(String type, String id) {
    final now = DateTime.now();
    _asks.removeWhere((_, a) => now.difference(a.at) > _askKeep);
    final k = '$type|$id';
    final had = _asks[k];
    // One that found nothing is asked again.
    if (had != null && !(had.finished && had.got.isEmpty)) return had;
    final a = _Ask();
    _asks[k] = a;
    unawaited(addonStreams(type, id, (byAddon) {
      a.got = [for (final l in byAddon) ...l];
      if (a.got.isNotEmpty) a.firstAt ??= DateTime.now();
      a.tell();
    }).then((_) {}, onError: (Object _) {}).whenComplete(() {
      a.finished = true;
      a.tell();
    }));
    return a;
  }

  /// [id]'s streams as they come, given at once when they were asked for
  /// ahead; [fresh] asks again. Gives back what stops the telling.
  void Function() streamsNow(String type, String id, void Function(List<FoundStream> got, bool done) on, {bool fresh = false}) {
    if (fresh) _asks.remove('$type|$id');
    final a = _askFor(type, id);
    void tell() => on(a.got, a.finished);
    a.waiters.add(tell);
    tell();
    return () => a.waiters.remove(tell);
  }

  /// The stream to try when one did not play: the next one not [tried],
  /// those the debrid service holds first.
  /// With [byAddon] (Autoplay "First addon in my list"), the first stream of
  /// the next addon in the person's order that has not failed yet, as they
  /// asked (2026-11-10), not the next stream of the same addon.
  /// Under "First addon, best quality", the next as they were put in order for it.
  Future<AddonStream?> nextStream(String type, String id, Set<String> tried, {bool byAddon = false}) async {
    final a = _askFor(type, id);
    if (!a.finished && a.got.isEmpty) {
      final done = Completer<void>();
      void seen() {
        if ((a.finished || a.got.isNotEmpty) && !done.isCompleted) done.complete();
      }
      a.waiters.add(seen);
      await done.future.timeout(const Duration(seconds: 15), onTimeout: () {});
      a.waiters.remove(seen);
    }
    if (byAddon && watchPref('watch.autoplay') == 'firstbest') return a.got.where((f) => !tried.contains(f.stream.url)).firstOrNull?.stream;
    if (byAddon) {
      final failed = {for (final f in a.got) if (tried.contains(f.stream.url)) f.addon};
      final fresh = [for (final f in a.got) if (!failed.contains(f.addon) && !tried.contains(f.stream.url)) f];
      if (fresh.isNotEmpty) return fresh.first.stream;
    }
    final left = [for (final f in arrangeStreams(a.got, sort: streamSort, hide: streamHide)) if (!tried.contains(f.stream.url)) f];
    return (left.where((f) => _cached.hasMatch('${f.stream.name} ${f.stream.title}')).firstOrNull ?? left.firstOrNull)?.stream;
  }

  /// [got], already found elsewhere (Movies & Shows' stream page), as [id]'s
  /// streams, so the Sources list shows them at once without asking again.
  void seedStreams(String type, String id, List<FoundStream> got) {
    if (got.isEmpty) return;
    _asks['$type|$id'] = _Ask()
      ..got = got
      ..finished = true
      ..firstAt = DateTime.now();
  }

  /// Asks the addons for [id]'s streams now, for Play to find them ready.
  void streamsAhead(String type, String id) {
    if (streamPick == 'manual' || useExternalPlayer) return;
    _askFor(type, id);
  }

  /// Waits for streams for [id] as Settings, Streams says, then picks one.
  /// Streams asked for ahead are used at once.
  Future<AddonStream?> findAndPick(String type, String id, {String? binge, String? addon, bool needPick = true}) async {
    final a = _askFor(type, id);
    final done = Completer<AddonStream?>();
    Timer? cut;
    void decide() {
      cut?.cancel();
      if (!done.isCompleted) done.complete(pickStream(a.got, binge: binge, addon: addon));
    }

    void seen() {
      if (done.isCompleted) return;
      if (a.finished) return decide();
      if (a.got.isEmpty) return;
      // The same binge group or addon is worth taking at once.
      if (binge != null && preferBinge && a.got.any((f) => f.stream.binge == binge)) return decide();
      // The wait counts from the first answer, which may have come while the page was open.
      final left = pickWait * 1000 - DateTime.now().difference(a.firstAt ?? DateTime.now()).inMilliseconds;
      if (left <= 0) return decide();
      cut ??= Timer(Duration(milliseconds: left), decide);
    }

    a.waiters.add(seen);
    seen();
    final got = await done.future;
    a.waiters.remove(seen);
    return got;
  }

  /// Subtitles the addons offer for [id], in [langs] first (three-letter or
  /// two-letter codes), at most a few per language.
  Future<List<AddonSubtitle>> addonSubtitlesFor(String type, String id, Set<String> langs, {AddonStream? stream}) async {
    if (!addonSubtitles) return const [];
    final out = <AddonSubtitle>[];
    for (final a in await addons()) {
      if (!addonOn(a) || !a.manifest.gives('subtitles', type, id)) continue;
      try {
        // Labelled with the addon's name, such as OpenSubtitles v3, for the subtitle list.
        out.addAll([for (final x in await a.client.subtitles(type, id, file: stream?.fileHints ?? const {})) AddonSubtitle(x.url, x.lang, label: a.manifest.name)]);
      } on AddonFailure catch (e) {
        vlog.now('addons', '${a.manifest.name} gave no subtitles: $e');
      }
    }
    final per = <String, int>{};
    bool wanted(AddonSubtitle x) => langs.isEmpty || langs.any((l) => x.lang.toLowerCase().startsWith(l.toLowerCase()));
    final picked = <AddonSubtitle>[];
    for (final x in [...out.where(wanted), ...out.where((x) => !wanted(x))]) {
      final n = per[x.lang] = (per[x.lang] ?? 0) + 1;
      if (n <= (wanted(x) ? 4 : 1) && picked.length < 24) picked.add(x);
    }
    return picked;
  }

  /// Intro, recap and credits times for a film or episode, from IntroDB, and
  /// AniSkip for anime with a MyAnimeList id.
  Future<List<SkipPart>> skipParts(String id, {int? season, int? episode}) {
    if (!skipButtons) return Future.value(const []);
    final key = '$id:$season:$episode';
    return _skips[key] ??= () async {
      final client = SkipSegments();
      final parts = <SkipPart>[];
      if (id.startsWith('tt')) parts.addAll(await client.introDb(id, season: season, episode: episode));
      if (id.startsWith('mal:') && episode != null) parts.addAll(await client.aniSkip(id.substring(4), episode));
      return parts;
    }();
  }
}

/// Three-letter codes for the two-letter ones Vesper's settings use, so
/// addon subtitles in eng or spa match en or es.
String threeLetter(String code) => const {'en': 'eng', 'es': 'spa', 'fr': 'fre', 'de': 'ger', 'it': 'ita', 'pt': 'por', 'ru': 'rus', 'ja': 'jpn', 'ko': 'kor', 'zh': 'chi', 'ar': 'ara', 'nl': 'dut', 'pl': 'pol', 'tr': 'tur', 'sv': 'swe'}[code] ?? code;

/// A subtitle fetched here first, so the player only opens a local file and
/// never waits on the network itself (that wait froze the screen). Null when
/// it cannot be fetched in time; kept in the temp folder, not the library.
Future<String?> localSubtitle(String url, int n) async {
  try {
    final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty || res.bodyBytes.length > 5 << 20) return null;
    final name = Uri.parse(url).path.split('.').last.toLowerCase();
    final ext = const {'srt', 'vtt', 'ass', 'ssa', 'sub'}.contains(name) ? name : 'srt';
    final dir = Directory(p.join(Directory.systemTemp.path, 'vesper-subs'));
    await dir.create(recursive: true);
    final f = File(p.join(dir.path, 'sub-$pid-$n.$ext'));
    await f.writeAsBytes(res.bodyBytes, flush: true);
    return f.path;
  } on Object {
    return null;
  }
}
