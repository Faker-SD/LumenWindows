import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/addons/streams.dart';
import '../../core/addons/trailer_link.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/vesper_catalog_meta.dart' show imdbIdPattern;
import '../../core/addons/watch_preview.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/addons/watch_streams.dart';
import '../../core/addons/watch_subtitles.dart' show showAudioPref;
import '../../core/data/addon_data.dart';
import '../../core/data/player_prefs.dart' show ContentLanguage, audioLanguagePref;
import '../../core/data/watch_progress_data.dart';
import '../../core/device.dart';
import '../../core/knobs.dart';
import '../../core/store.dart';
import '../../ui/look.dart';
import '../popout.dart' show popOut;
import 'watch_next.dart';
import 'watch_preview_deck.dart';

export 'watch_preview_deck.dart';

// The muted preview on a hover card, or on a TV's banner. One player serves
// the whole app, made when Movies & Shows opens. A PC keeps it until Vesper
// closes; a TV lets it go when Movies & Shows closes. The player itself is in
// watch_preview_deck.dart.

/// The one preview playing, if any, for the whole app. Each clip that asks
/// gets a turn; only the newest turn plays, and stopping it lets the stream go.
class WatchPreviews extends ChangeNotifier {
  PreviewDeck? _deck;
  int _turns = 0;
  int _owner = 0;
  bool _shown = false;
  int? _quality;
  bool _sound = false;
  int _users = 0;
  Timer? _end, _out, _check, _wait, _grace;
  Completer<List<StreamGroup>?>? _finding;
  PreviewOf? _what;

  /// The player, once a preview has needed one.
  PreviewDeck? get deck => _deck;

  /// The turn that holds the player now, or 0.
  int get owner => _owner;

  /// True while [turn]'s picture is on screen.
  bool showing(int turn) => turn != 0 && turn == _owner && _shown;

  /// True once [turn] found a stream and the player is opening it.
  bool playing(int turn) => turn != 0 && turn == _owner && _opened == turn && _deck != null;
  int _opened = 0;

  /// True once [turn] looked and found no ready stream to play.
  bool foundNothing(int turn) => turn != 0 && turn == _nothingFor;
  int _nothingFor = 0;

  /// The turn is the Trailer window's: it plays beside a pop-out, with sound,
  /// for [trailerLength] (the owner, 2026-11-11: the window showed the
  /// picture and nothing more while a channel played in the pop-out).
  bool _trailer = false;

  /// The quality of [turn]'s stream, once one was found.
  int? qualityOf(int turn) => turn != 0 && turn == _owner ? _quality : null;

  /// Sound on. Off at first, and kept until Vesper closes.
  bool get sound => _sound;
  void setSound(bool on) {
    _sound = on;
    unawaited(_deck?.setSound(on));
    notifyListeners();
  }

  /// A page that can show previews is open. The player is made now, before
  /// any hover, so the first preview does not wait for it to start.
  void hold() {
    _users++;
    if (budget.previewClips) _deck ??= makePreviewDeck()..showing.addListener(_picture);
  }

  /// A page that showed previews closed. Once none is open the preview stops;
  /// a PC keeps its player for the next visit, a TV lets it go.
  void letGo() {
    if (--_users > 0) return;
    // Moving between pages of Movies & Shows lets go and holds in one frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_users > 0) return;
      if (!isTv) {
        _owner = 0;
        return _halt();
      }
      release();
    });
  }

  /// Asks for [what]'s ready stream and plays it muted, unless the full player
  /// is up, in the audio language the full player would choose for [show]
  /// (the film, or the series an episode is from). Only a file named for
  /// [title] plays, when given. A newer start, or [stop], ends it. Returns its turn.
  /// Asking again for what is already on its way keeps that turn, so a hover
  /// card takes over the preview its poster started.
  /// [made] is the language the title was made in, which the preview plays
  /// in and looks for first, over the person's own audio settings.
  int start(Store s, PreviewOf what, {String? show, String? title, Future<ContentLanguage?>? made, bool trailer = false, Future<String?>? youtube}) {
    if (_owner != 0 && what == _what && trailer == _trailer) return _owner;
    _halt();
    _what = what;
    _trailer = trailer;
    final turn = _owner = ++_turns;
    unawaited(_run(s, turn, what, show ?? what.id, title, made, youtube));
    _tell();
    return turn;
  }

  /// Stops [turn]'s preview at once and lets its stream go.
  void stop(int turn) {
    if (turn == 0 || turn != _owner) return;
    _owner = 0;
    _halt();
    _tell();
  }

  // Told after this moment, as a page may stop its preview while it builds.
  void _tell() => scheduleMicrotask(notifyListeners);

  /// Stops and drops the player.
  void release() {
    _owner = 0;
    _halt();
    final d = _deck;
    _deck = null;
    d?.showing.removeListener(_picture);
    if (d != null) unawaited(d.dispose());
  }

  /// Back to how Vesper starts. For tests.
  @visibleForTesting
  void reset() {
    release();
    _sound = false;
    _users = 0;
  }

  // Never while the player is open or a stream plays in the small pop-out inside
  // Vesper. Beside the pop-out's own window, previews play, quiet.
  // The Trailer window plays beside the pop-out too.
  bool _wanted(Store s, int turn) => _owner == turn && !playerOnTop && (_trailer || !popOut.active) && !s.closed;

  Future<void> _run(Store s, int turn, PreviewOf what, String show, String? title, Future<ContentLanguage?>? made, [Future<String?>? youtube]) async {
    if (!_wanted(s, turn)) return;
    // the title's YouTube trailer first, as Nuvio's (the owner, 2026-12-03); none: a moment of the film
    final yt = youtube == null ? null : await youtube.catchError((Object _) => null);
    final link = yt == null ? null : await trailerLink(yt);
    if (link != null && _wanted(s, turn)) {
      final d = _deck ??= makePreviewDeck()..showing.addListener(_picture);
      _opened = turn;
      _quality = null;
      notifyListeners();
      _check ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (playerOnTop || (!_trailer && popOut.active)) stop(_owner);
      });
      // muted unless the card's speaker was turned on: its sound comes with it, to turn on there
      await d.setSound(_sound && (_trailer || !popOut.windowed));
      if (!_wanted(s, turn)) return;
      _looping = true;
      await d.open(link, 0, audio: trailerSound(yt!), loop: true);
      return;
    }
    _looping = false;
    if (!_wanted(s, turn)) return;
    final mine = StreamPrefs.read(s.watchPref);
    final groups = await _find(s, turn, what.type, what.id, mine, title);
    final original = await (made ?? Future<ContentLanguage?>.value()).catchError((Object _) => null);
    // A release in the title's own language first, such as a Japanese or dual
    // audio file for an anime rather than an English dub.
    final prefs = original != null && watchLanguages.containsKey(original.name) ? StreamPrefs(maxQuality: mine.maxQuality, language: original.name, skipCam: mine.skipCam, smaller: mine.smaller) : mine;
    final stream = groups == null ? null : previewStream(groups, prefs, title: title);
    if (groups == null || stream == null || !_wanted(s, turn)) {
      if (_owner == turn) {
        _nothingFor = turn;
        notifyListeners();
      }
      return;
    }
    final d = _deck ??= makePreviewDeck()..showing.addListener(_picture);
    _opened = turn;
    // The card says the quality Play would start, which may be sharper than
    // the lighter stream the preview plays.
    _quality = bestStream([for (final g in groups) ...g.streams.where((x) => x.playable)], prefs: prefs)?.quality ?? stream.quality;
    notifyListeners();
    // The full player opening over the page stops the preview.
    _check ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (playerOnTop || (!_trailer && popOut.active)) stop(_owner);
    });
    // Quiet beside the pop-out window, which plays its own sound.
    await d.setSound(_sound && (_trailer || !popOut.windowed));
    if (!_wanted(s, turn)) return;
    final language = original ?? previewLanguage(show: s.watchPref(showAudioPref(show)), global: s.pref(audioLanguagePref));
    await d.open(stream.url!, what.at, language: language);
  }

  // The addons' answers so far, once every addon answered, or [previewGrace]
  // after one named a ready stream the preview may play, or when the wait ran
  // out. A slow addon holds up only itself.
  Future<List<StreamGroup>?> _find(Store s, int turn, String type, String id, StreamPrefs prefs, String? title) {
    final done = _finding = Completer<List<StreamGroup>?>();
    var groups = const <StreamGroup>[];
    void settle() {
      if (!done.isCompleted) done.complete(_owner == turn ? groups : null);
    }

    _wait = Timer(previewWaitMost, settle);
    unawaited(
      s
          .loadStreams(type, id, (g) {
            groups = g;
            if (!g.any((x) => x.loading)) return settle();
            if (_grace == null && _owner == turn && previewStream(g, prefs, title: title) != null) _grace = Timer(previewGrace, settle);
          })
          .catchError((Object _) {})
          .whenComplete(settle),
    );
    return done.future;
  }

  /// A YouTube trailer plays: it loops, with no end to its turn.
  bool _looping = false;

  void _picture() {
    final d = _deck;
    if (d == null || !d.showing.value || _owner == 0 || _shown) return;
    _shown = true;
    final turn = _owner;
    // a YouTube trailer starts over by itself while the card stays open (the owner, 2026-12-03): no end
    if (_looping) {
      notifyListeners();
      return;
    }
    _end = Timer(_trailer ? trailerLength : previewLength, () {
      // The picture comes back, then the stream goes.
      _shown = false;
      notifyListeners();
      _out = Timer(const Duration(milliseconds: 600), () => stop(turn));
    });
    notifyListeners();
  }

  void _halt() {
    for (final t in [_end, _out, _check, _wait, _grace]) {
      t?.cancel();
    }
    _end = _out = _check = _wait = _grace = null;
    if (_finding case final f? when !f.isCompleted) f.complete(null);
    _finding = null;
    _what = null;
    _shown = false;
    _quality = null;
    _opened = 0;
    _nothingFor = 0;
    _trailer = false;
    final d = _deck;
    if (d != null) unawaited(d.stop());
  }
}

/// The app's one preview.
final watchPreviews = WatchPreviews();

// Details on their way, so the poster's warm-up, its card and the card's
// preview ask the addons once between them. Only while on their way: once
// they come, the store keeps them.
final _metaComing = <String, Future<Meta?>>{};

/// [m]'s full details, or null while none came or no addon has them. A [Meta]
/// with its episodes is used as it is. Asked once however many wait on it.
Future<Meta?> watchMetaShared(Store s, MetaPreview m) {
  if (m is Meta && m.videos.isNotEmpty) return Future.value(m);
  final key = '${identityHashCode(s)}|${m.type}|${m.id}';
  // A block, not an arrow: returning the removed future would wait on itself.
  return _metaComing[key] ??= s.loadMeta(m.type, m.id).catchError((Object _) => null).whenComplete(() {
    _metaComing.remove(key);
  });
}

/// Starts on what [m]'s preview will need the moment the pointer lands on its
/// poster, before its card opens: for a series the details that say which
/// episode, then the streams, which the store keeps a while and shares with
/// the preview when it asks. Asking ahead is capped by the store, so sweeping
/// along a row starts at most a couple.
void warmPreview(Store s, MetaPreview m) {
  if (!budget.previewClips || s.closed) return;
  if (m.type == 'movie') {
    if (previewOf(m) case final w?) s.streamsAhead(w.type, w.id);
    return;
  }
  // A series never started begins at its first episode, whose usual address
  // is known without the details, so its streams are asked alongside them.
  if (imdbIdPattern.hasMatch(m.id) && s.watchProgress(m.type, m.id) == null) s.streamsAhead(m.type, '${m.id}:1:1');
  unawaited(
    watchMetaShared(s, m).then((full) {
      if (full == null || s.closed) return;
      if (previewOf(m, videoId: watchNextFor(s, full).videoId) case final w?) s.streamsAhead(w.type, w.id);
    }),
  );
}

/// Starts [m]'s preview, for a series the episode Play would start, while
/// [still] holds. Its turn, or 0. Asking twice for one title keeps one turn.
Future<int> askPreview(Store s, MetaPreview m, bool Function() still, {bool trailer = false}) async {
  String? videoId;
  // The language it was made in comes from its details, asked alongside the streams.
  final details = watchMetaShared(s, m);
  if (m.type != 'movie') {
    final full = await details;
    if (!still() || full == null) return 0;
    videoId = watchNextFor(s, full).videoId;
  }
  final what = previewOf(m, videoId: videoId);
  final made = details.then((full) => titleLanguage(full ?? m)).timeout(previewLanguageWait, onTimeout: () => titleLanguage(m));
  // the trailer's YouTube id from its details, a moment allowed for them
  final youtube = details.then((full) => full?.trailers.firstOrNull).timeout(const Duration(seconds: 3), onTimeout: () => null);
  return what == null || !still() ? 0 : watchPreviews.start(s, what, show: m.id, title: m.name, made: made, trailer: trailer, youtube: youtube);
}

/// A muted preview of [m] that fades in over whatever is beneath it once its
/// picture moves, and out again after [previewLength]. It asks after [after],
/// and only on a device that can afford it, with motion allowed, while its page
/// is the one in front. Leaving, or the full player opening, stops it.
class WatchPreviewClip extends StatefulWidget {
  const WatchPreviewClip(this.m, {super.key, this.after = previewAfter, this.onShowing, this.onQuality, this.trailer = false, this.onNothing});
  final MetaPreview m;
  final Duration after;

  /// The Trailer window's clip: asked for whatever the device or motion
  /// settings say about previews, since the person pressed for it.
  final bool trailer;

  /// Hears that no ready stream was found to play.
  final VoidCallback? onNothing;

  /// Hears when the picture comes and goes, for a sound key.
  final ValueChanged<bool>? onShowing;

  /// Hears the stream's quality, such as 2160, once one is found.
  final ValueChanged<int>? onQuality;

  @override
  State<WatchPreviewClip> createState() => _WatchPreviewClipState();
}

class _WatchPreviewClipState extends State<WatchPreviewClip> {
  int _turn = 0;
  Timer? _wait;
  bool _live = false;
  bool _asked = false;
  bool _was = false;
  bool _mine = false;
  int? _quality;

  @override
  void initState() {
    super.initState();
    watchPreviews.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final live = (widget.trailer || (budget.previewClips && !MediaQuery.disableAnimationsOf(context))) && TickerMode.valuesOf(context).enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    if (live == _live) return;
    _live = live;
    if (!live) {
      // A page over this one, or less motion asked for: the picture stays.
      _quit();
      _was = _mine = false;
      return;
    }
    if (!_asked) _wait = Timer(widget.after, _ask);
  }

  @override
  void dispose() {
    watchPreviews.removeListener(_changed);
    _quit();
    super.dispose();
  }

  Future<void> _ask() async {
    _asked = true;
    final turn = await askPreview(context.storeOnce, widget.m, () => mounted && _live, trailer: widget.trailer);
    if (!mounted) return;
    if (turn == 0) widget.onNothing?.call();
    // A preview its poster started may already be showing.
    _turn = turn;
    _changed();
  }

  void _quit() {
    _wait?.cancel();
    _wait = null;
    if (_turn != 0) watchPreviews.stop(_turn);
    _turn = 0;
  }

  void _changed() {
    if (!mounted) return;
    final on = watchPreviews.showing(_turn);
    final mine = watchPreviews.playing(_turn);
    if (watchPreviews.foundNothing(_turn)) widget.onNothing?.call();
    final q = watchPreviews.qualityOf(_turn);
    if (q != null && q != _quality) widget.onQuality?.call(_quality = q);
    if (on == _was && mine == _mine) return;
    if (on != _was) widget.onShowing?.call(on);
    setState(() {
      _was = on;
      _mine = mine;
    });
  }

  @override
  Widget build(BuildContext context) {
    final deck = watchPreviews.deck;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _was ? 1 : 0,
        duration: motion(context, previewFadeIn),
        curve: Curves.easeOut,
        child: _mine && deck != null ? KeyedSubtree(key: const ValueKey('watch preview picture'), child: deck.view()) : const SizedBox.expand(),
      ),
    );
  }
}
