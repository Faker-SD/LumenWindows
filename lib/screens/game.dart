import 'dart:async';

import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:go_router/go_router.dart';

import '../core/brain/finder.dart';
import '../core/brain/scores.dart';
import '../core/data/sports_data.dart';
import '../core/db.dart';
import '../core/device.dart' show isTv;
import '../core/engine.dart';
import '../core/store.dart';
import '../ui/look.dart';
import '../ui/reorder.dart';
import '../ui/tv.dart' show TvBackScope, TvMenu, TvStart;
import 'feed_search.dart';
import 'game_addon_events.dart';
import 'game_addon_preview.dart';
import 'game_board.dart';
import 'game_channels.dart';
import 'game_facts.dart';
import 'game_feeds.dart';
import 'game_next.dart';
import 'game_strip.dart';
import 'match_goals.dart' show soccerGame;
import 'game_layout.dart';
import 'game_preview.dart';
import 'highlights.dart';
import 'match_centre.dart';
import 'player_languages.dart';
import 'popout.dart' show leavePage;
import 'sports.dart';
import 'sports_hidden.dart' show menuAt;

const _sideW = 340.0;
// The "Also on now" title over the games beside the preview.
const _onNowTitleH = 40.0;

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.id});
  final String id;
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  bool _reveal = false;
  bool _released = false;
  late final _kept = FeedKeeper(() {
    if (mounted) setState(() {});
  });
  List<Feed>? get _feeds => context.storeOnce.listsOff ? const [] : _kept.list;

  /// The feed the user asked to preview, and whether they closed the one that opened by itself.
  String? _previewing;
  bool _stopped = false;

  /// Channels found with the search under the best feed, which can preview too.
  List<Feed> _found = const [];

  /// The best feed plays by itself only once the page has been open a moment.
  bool _settled = false;
  Timer? _settle;

  // Feeds drag into order, and the page scrolls while one is carried near an edge.
  final _scroll = ScrollController();
  late final _edge = EdgeScroll(_scroll);

  @override
  void initState() {
    super.initState();
    _previewing = takePendingPreview(widget.id);
    addonPreviews.addListener(_again); _wait();
  }

  void _again() => mounted ? setState(() {}) : null;
  void _wait() {
    _settle?.cancel(); _settled = false;
    _settle = Timer(previewDelay, () {
      if (mounted) setState(() => _settled = true);
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    _kept.dispose(); addonPreviews.removeListener(_again);
    _edge.stop();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(GameScreen old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _kept.reset();
      _reveal = false;
      _previewing = takePendingPreview(widget.id);
      _stopped = false;
      _found = const [];
      _wait();
    }
  }

  void _preview(String? id) => setState(() {
    if (id != null) stopAddonPreview(widget.id);
    _previewing = id;
    _stopped = id == null;
  });

  List<Feed> _load(Store s, Row0 g) => s.listsOff ? const [] : _kept.load(s, g);

  Widget _backs(Widget child) => TvBackScope(
    onBack: _back,
    child: isTv ? child : Listener(onPointerDown: (e) => e.buttons & kBackMouseButton != 0 ? _back() : null, child: CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.escape): _back}, child: child)),
  );
  void _back() => leavePage(() => context.canPop() ? context.pop() : context.go('/sports'));

  // A preview's stream carries on full screen; without one the preview lets go first (one stream accounts).
  Future<void> _watch(Store s, Row0 g, Feed f, [Engine? warm, bool whole = false]) async {
    s.voteFeed(gameKeys(g), f.id, 1);
    if (!_released) {
      setState(() => _released = true);
      if (warm == null) await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return unawaited(warm?.dispose());
    }
    final back = await playGame(context, f.id, gameTitle(g), _load(s, g), warm: warm, whole: whole, game: '${g['id']}');
    // Another game was picked in the player: its page takes this one's place.
    final moved = takeMovedTo();
    if (moved != null && mounted) return context.pushReplacement('/game/${Uri.encodeComponent(moved)}');
    if (mounted) {
      // Closed with the player's close key, the channel it was on goes on here as the preview.
      setState(() {
        _released = false;
        _previewing = back ?? _previewing;
      });
    }
  }

  void _wrong(Store s, Row0 g, Feed f) {
    s.voteFeed(gameKeys(g), f.id, Score.votedWrong);
    setState(() {
      _kept.stale(_kept.without(f.id));
      if (_previewing == f.id) _previewing = null;
    });
  }

  // What plays: the feed pressed Preview on, or the best match (not a hand pick) two seconds after opening; none while an addon's event does.
  Feed? _shown(Store s, Row0 g, List<Feed> feeds) {
    if (feeds.isEmpty && _found.isEmpty || addonPreviews.value.containsKey('${g['id']}')) return null;
    final best = feeds.isEmpty ? null : bestMatchOf(feeds);
    final id = _previewing ?? (best != null && _settled && !_stopped && s.previewsGame(g, best, nowS()) ? best.id : null);
    return [...feeds, ..._found].where((f) => f.id == id).firstOrNull;
  }

  // A right click pins a channel to the game's competition (adding it to every game in it), moves a
  // feed up or down (kept for the competition), or removes a channel that does not work from every game.
  // A remote's menu key has no pointer, so [at] is null and the menu opens under the row.
  Future<void> _pinMenu(BuildContext c, Store s, Row0 g, Feed f, Offset? at) async {
    final league = '${g['league'] ?? ''}';
    if (league.isEmpty) return;
    final pinned = s.pinnedChannels(league).contains(f.id);
    final ids = [for (final x in _feeds ?? const <Feed>[]) x.id];
    final at0 = ids.indexOf(f.id);
    final up = at0 > 0;
    final down = at0 >= 0 && at0 < ids.length - 1;
    final pick = await menuAt(c, at, [
      (pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, pinned ? 'Unpin from $league' : 'Pin to $league'),
      if (up) (Icons.arrow_upward_rounded, 'Move up'),
      if (down) (Icons.arrow_downward_rounded, 'Move down'),
      (Icons.delete_outline_rounded, 'Remove from $league'),
    ]);
    if (pick == null || !mounted) return;
    // The list changes on screen at once, and is read again behind it.
    List<Feed>? now;
    if (pick == 1 + (up ? 1 : 0) + (down ? 1 : 0)) {
      // from this competition only; Find another channel still finds it
      setFeedRemovedIn(s, league, f.id, true);
      if (_previewing == f.id) _previewing = null;
      now = _kept.without(f.id);
    } else if (pick == 0) {
      s.setPinned(league, f.id, !pinned);
    } else {
      // The second choice is Move up when there is one, else Move down.
      final by = pick == 1 && up ? -1 : 1;
      ids.insert(at0 + by, ids.removeAt(at0));
      s.saveFeedOrder(league, ids);
      now = _kept.inOrder(ids);
    }
    setState(() => _kept.stale(now));
  }

  Widget _pinnable(Store s, Row0 g, Feed f, Widget child) => Builder(
    builder: (c) => TvMenu(
      onMenu: () => _pinMenu(c, s, g, f, null),
      child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTapUp: (d) => _pinMenu(c, s, g, f, d.globalPosition), child: child),
    ),
  );

  Widget _row(Store s, Row0 g, Feed f, Feed? shown) =>
      _pinnable(s, g, f, FeedRow(f, previewing: shown == f, onWatch: () => _watch(s, g, f), onPreview: () => _preview(shown == f ? null : f.id)));

  // A feed dragged onto another takes its place. The order is kept for the
  // competition, the same order Move up and Move down keep. A TV has no
  // dragging, and keeps those two in the menu.
  Widget _dragged(Store s, Row0 g, Feed f, List<Feed> feeds, Widget row) {
    final league = '${g['league'] ?? ''}';
    if (isTv || league.isEmpty) return row;
    final order = [for (final x in feeds) x.id];
    return DragTitle(
      id: f.id,
      label: f.title,
      order: order,
      edge: _edge,
      hint: false,
      onMove: (from, to) {
        final ids = movedTo(order, from, to);
        s.saveFeedOrder(league, ids);
        setState(() => _kept.stale(_kept.inOrder(ids)));
      },
      child: row,
    );
  }

  Widget _player(Store s, Row0 g, Feed f) =>
      GamePreview(f.id, key: ValueKey(f.id), onFull: (warm) => _watch(s, g, f, warm, true), onClose: () => _preview(null), onFailed: () => _previewNext(s, g, f), game: () => WatchingGame(gameTitle(g), _load(s, g), '${g['id']}'));

  // A feed that does not play hands the preview to the next one, so dead channels are passed over.
  void _previewNext(Store s, Row0 g, Feed f) {
    final list = [..._load(s, g), ..._found];
    final at = list.indexWhere((x) => x.id == f.id);
    if (!mounted || at < 0 || at + 1 >= list.length) return;
    _preview(list[at + 1].id);
  }

  Widget _feedsPart(Store s, Row0 g, List<Feed> feeds, Feed? shown) {
    if (g['state'] == 'post') {
      return Text('This has finished.', style: ts(15, c: Ink0.dim));
    }
    final search = FeedSearch(row: (f) => _row(s, g, f, shown), onFound: (found) => setState(() => _found = found));
    if (feeds.isEmpty) {
      // Until the first search comes back, the page is up and says so.
      final finding = _feeds == null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [if (!s.listsOff) finding ? Text('Finding feeds for this game.', style: ts(15, c: Ink0.dim)) : NoFeed(g), if (!s.listsOff) search, GameAddonEvents(g, visit: this, lead: s.listsOff, onOpen: () => _preview(null))],
      );
    }
    final best = feeds.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _pinnable(
          s,
          g,
          best,
          BestFeed(
            best,
            live: g['state'] == 'in',
            previewing: shown == best,
            onWatch: () => _watch(s, g, best),
            onPreview: () => _preview(shown == best ? null : best.id),
            onWrong: () => _wrong(s, g, best),
          ),
        ),
        // the addons' live events for this game before the other feeds (the owner, 2026-12-04; first, 2026-12-20)
        GameAddonEvents(g, visit: this, onOpen: () => _preview(null)),
        search,
        if (feeds.length > 1) ...[
          const Section('Other feeds'),
          for (final f in feeds.skip(1).take(20)) _dragged(s, g, f, feeds, _row(s, g, f, shown)),
        ],
        RemovedFeedsBar(onChanged: () => setState(_kept.stale), league: '${g['league'] ?? ''}'),
      ],
    );
  }

  /// The channels as on the TV: one list, with sort, languages, Recheck and Add-on (game_channels.dart).
  Widget _channelsPart(Store s, Row0 g, List<Feed> feeds, Feed? shown) => GameChannels(
    feeds: feeds,
    home: '${g['home'] ?? ''}',
    away: '${g['away'] ?? ''}',
    finding: _feeds == null,
    none: s.listsOff ? const SizedBox.shrink() : NoFeed(g),
    row: (f, _) => _dragged(s, g, f, feeds, _row(s, g, f, shown)),
    onRecheck: () => setState(_kept.stale),
    addons: GameAddonEvents(g, visit: this, lead: s.listsOff, onOpen: () => _preview(null)),
    search: FeedSearch(row: (f) => _row(s, g, f, shown), onFound: (found) => setState(() => _found = found)),
    removed: RemovedFeedsBar(onChanged: () => setState(_kept.stale), league: '${g['league'] ?? ''}'),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final g = s.game(widget.id);
    if (g == null) {
      return Blank('Game not found', 'It may have dropped off the schedule.', action: Action0('Back to Sports', onTap: () => context.go('/sports')));
    }
    final hide = s.hideScores && !_reveal;
    // Whoever plays on from a finished match has won it, so with scores hidden
    // these players' other matches stay out of the side lists.
    final spoils = hide && g['kind'] == 'duel' && g['state'] != 'pre';
    bool sameFolk(Row0 o) => spoils && [o['home'], o['away']].any((n) => n != null && (n == g['home'] || n == g['away']));
    // Also on now is the same sport, this competition first; the rest of that
    // sport, then the other sports, follow below. With no other game of the
    // sport on, the other sports take its place.
    // Every live game, so the side lists can sort them by sport and competition.
    final live = s.otherLive(widget.id, limit: 80).where((o) => !sameFolk(o)).toList();
    final sport = gameSport(g);
    final mine = [...live.where((o) => gameSport(o) == sport && o['league'] == g['league']), ...live.where((o) => gameSport(o) == sport && o['league'] != g['league'])];
    final rest = live.where((o) => gameSport(o) != sport).toList();
    final others = mine.isNotEmpty ? mine : rest;
    final elsewhere = mine.isNotEmpty ? rest.take(8).toList() : const <Row0>[];
    final coming = spoils ? const <Row0>[] : s.nextFor(g);
    final comingTitle = g['kind'] == 'duel' ? 'Coming up for these players' : (g['kind'] == 'field' ? 'Coming up' : 'Coming up for these teams');
    // A finished game has no Watch to start on, so a remote begins on the match centre's tabs.
    final centre = TvStart(child: MatchCentre(g, key: ValueKey(widget.id), hide: hide, hideOthers: s.hideScores));
    final feeds = g['state'] == 'post' ? const <Feed>[] : _load(s, g);
    // While the first search runs, the page keeps the place its feeds will take.
    // With no feed found, the place stays for a channel the search below
    // previews (the owner's ask, 2026-11-10).
    final shelf = g['state'] != 'post';
    final shown = _released ? null : _shown(s, g, feeds);
    final bare = GameBoard(g, hide: hide, onReveal: () => setState(() => _reveal = true)); final board = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [const Align(alignment: Alignment.centerLeft, child: GameBack()), bare]);
    // no Back key (the owner, 2026-12-21): Esc, a remote's Back or the mouse's back button go back
    return _backs(LayoutBuilder(
      builder: (_, box) {
        final room = box.maxWidth - 56;
        // Room for three across: the preview, the score between, and what else is on.
        final trio = box.maxWidth >= 1400;
        final wide = box.maxWidth >= 1040;
        // A TV's preview is smaller (the owner's Google TV, 2026-11-11), so the
        // score and the feeds keep their room on the one fixed screen.
        final previewW = isTv ? (room * 0.3).clamp(300.0, 380.0) : (room * 0.4).clamp(trio ? 520.0 : 360.0, trio ? 760.0 : 560.0);
        final previewH = previewW * 9 / 16;
        // On a TV the preview's keys sit in a row under the picture (game_preview.dart).
        final keysH = isTv && shown != null ? 46.0 : 0.0;
        // A set height, so the top row is measured without asking the video.
        Widget picture([double? w]) => SizedBox(
          width: w ?? previewW,
          height: (w == null ? previewH : w * 9 / 16) + keysH,
          // an addon's event left playing full screen goes on here (game_addon_preview.dart)
          child: withAddonPreview('${g['id']}', onFull: (p) => context.push(p), () => shown != null
              ? _player(s, g, shown)
              : feeds.isEmpty
              ? const NoPreview()
              : PreviewSlot(feeds.first, onPreview: () => _preview(feeds.first.id))),
        );
        // As many other games as stand beside the preview; the rest go below.
        final fit = trio && others.isNotEmpty ? ((previewH - _onNowTitleH + 10) / (GameCard.height + 10)).floor().clamp(1, others.length) : 0;
        final below = others.skip(fit).take(10).toList();
        // The rest of the competition's round, under what else is on, without games already listed there.
        final round = spoils ? const <Row0>[] : s.sameRound(g).where((o) => !others.any((x) => x['id'] == o['id'])).toList();
        final more = mine.isEmpty || sport.isEmpty ? 'More on now' : 'More ${sport.toLowerCase()} on now';
        final side = [
          if (below.isNotEmpty) gameList(fit > 0 ? more : 'Also on now', below),
          if (elsewhere.isNotEmpty) gameList('Other sports on now', elsewhere),
          if (round.isNotEmpty) gameList('${g['league']} this round', round),
          if (coming.isNotEmpty) gameList(comingTitle, coming),
        ];
        // A finished game has its highlights where a live one has its preview,
        // left of the board, at the preview's size.
        final clips = offersHighlights(g);
        final Widget top;
        if (trio && (shelf || fit > 0 || clips)) {
          top = IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shelf) ...[picture(), const SizedBox(width: 22)] else if (clips) ...[SizedBox(width: previewW, height: previewH, child: HighlightsCard(g)), const SizedBox(width: 22)],
                Expanded(child: board),
                if (fit > 0) ...[const SizedBox(width: 22), SizedBox(width: _sideW, child: gameOnNow(others.take(fit)))],
              ],
            ),
          );
        } else if (wide && (shelf || clips)) {
          top = IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shelf) ...[picture(), const SizedBox(width: 22)] else if (clips) ...[SizedBox(width: previewW, height: previewH, child: HighlightsCard(g)), const SizedBox(width: 22)],
                Expanded(child: board),
              ],
            ),
          );
        } else {
          top = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (clips) ...[AspectRatio(aspectRatio: 16 / 9, child: HighlightsCard(g)), const SizedBox(height: 22)],
              board,
              if (shown != null || addonPreviews.value.containsKey('${g['id']}')) ...[const SizedBox(height: 22), AspectRatio(aspectRatio: 16 / 9, child: withAddonPreview('${g['id']}', onFull: (p) => context.push(p), () => shown == null ? const NoPreview() : _player(s, g, shown)))],
            ],
          );
        }
        // The feeds keep their own room under the smaller TV preview.
        final feedsW = isTv ? (previewW < 440 ? 440.0 : previewW) : previewW;
        final rest = <Widget>[
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (shelf) ...[
                  SizedBox(width: feedsW, child: _feedsPart(s, g, feeds, shown)),
                  const SizedBox(width: 22),
                  Expanded(child: centre),
                ] else
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_feedsPart(s, g, feeds, shown), centre]),
                  ),
                if (side.isNotEmpty) ...[
                  const SizedBox(width: 22),
                  SizedBox(width: _sideW, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: side)),
                ],
              ],
            )
          else ...[
            _feedsPart(s, g, feeds, shown),
            centre,
            ...side,
          ],
        ];
        // On a TV the preview and the score stay put at the top, and only the
        // feeds, stats and other games under them scroll as the remote goes
        // down (the owner's Google TV, 2026-11-11). Back on the remote leaves.
        if (isTv) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(28, 4, 28, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                top,
                const SizedBox(height: 14),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(bottom: 36),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rest),
                  ),
                ),
              ],
            ),
          );
        }
        // A game on, on a PC: laid out as on Lumen's TV, the other games along the top, the preview and the
        // score, the match's tabs under them, the channels down the right (the owner, 2026-12-05).
        // A finished one the same, its highlights where the preview goes, the games on now first along the top.
        if (wide) {
          final leftW = (room - 22) * 13 / 20;
          // the score beside the preview with room for its card (about 450 wide), else above it
          final next = leftW >= 860;
          final w = next ? (leftW * 0.6 < leftW - 460 ? leftW * 0.6 : leftW - 460) : leftW;
          final pic = shelf ? picture(w) : SizedBox(width: w, height: w * 9 / 16, child: clips ? HighlightsCard(g) : DecoratedBox(decoration: ShapeDecoration(color: Ink0.panel, shape: squircle(22))));
          return gameTvLayout(hideScores: s.hideScores, strip: spoils ? [...others, ...elsewhere] : stripGames(s, g), picture: pic, beside: next, board: hide ? bare : GameFacts(g, key: ValueKey('f${widget.id}')), centre: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [TvStart(child: MatchCentre(g, key: ValueKey(widget.id), hide: hide, hideOthers: s.hideScores, momentumAside: true, inLeaders: soccerGame(g) || spoils ? null : NextGames(g, key: ValueKey('n${widget.id}'), top: false))), if (g['kind'] == 'team') ...[if (!spoils && soccerGame(g)) NextGames(g, key: ValueKey('n${widget.id}'))] else gameStripRow(comingTitle, coming, hideScores: s.hideScores)]), feeds: _channelsPart(s, g, shelf ? feeds : _load(s, g), shown), scroll: _scroll);
        }
        // A scroll view of one column, not a list: a list lets go of rows that
        // scroll out of sight, which would stop the preview and cut its sound.
        return SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(28, 4, 28, 36),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            const SizedBox(height: 22),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // While a game is on, its feeds sit under the preview and the
                  // stats, lineups and table under the score, side by side.
                  if (shelf) ...[
                    SizedBox(width: previewW, child: _feedsPart(s, g, feeds, shown)),
                    const SizedBox(width: 22),
                    Expanded(child: Transform.translate(offset: const Offset(0, -28), child: centre)),
                  ] else
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_feedsPart(s, g, feeds, shown), centre]),
                    ),
                  if (side.isNotEmpty) ...[
                    const SizedBox(width: 22),
                    SizedBox(width: _sideW, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: side)),
                  ],
                ],
              )
            else ...[
              _feedsPart(s, g, feeds, shown),
              centre,
              ...side,
            ],
          ],
          ),
        );
      },
    ));
  }
}
