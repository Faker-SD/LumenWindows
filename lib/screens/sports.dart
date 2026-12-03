import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/brain/teams.dart';
import '../core/data/sports_data.dart';
import '../core/data/sports_layout_data.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../ui/art.dart';
import '../ui/look.dart';
import '../ui/reorder.dart';
import '../ui/tv.dart';
import 'game_card.dart';
import 'page_search.dart';
import 'sports_customize.dart';
import 'sports_days.dart';
import 'sports_fold.dart';
import 'sports_guide.dart';
import 'sports_header.dart';
import 'sports_hidden.dart';
import 'sports_leagues.dart';
import 'sports_teams.dart';
import 'sports_tray.dart';

export 'game_card.dart';

// The pinned header's height on a desktop. A TV's scrolls with the page.
const _headShort = 128.0;
const _headTall = 174.0;

class SportsScreen extends StatefulWidget {
  const SportsScreen({super.key});
  @override
  State<SportsScreen> createState() => _SportsScreenState();
}

class _HeadGlass extends StatelessWidget {
  const _HeadGlass();
  @override
  Widget build(BuildContext context) => Glass0(
    radius: 0,
    rim: false,
    blur: 24,
    child: const DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Ink0.line, width: 0.5))),
      child: SizedBox.expand(),
    ),
  );
}

class _SportsScreenState extends State<SportsScreen> {
  static const _everything = 'All';
  String _sport = _everything;
  String? _league;
  final _page = ScrollController();
  final _find = TextEditingController();
  String _q = '';

  /// The day picked in the day row, or null for All. A day beyond the week
  /// ahead is read from the score feed while the page says so.
  DateTime? _day;
  bool _dayLoading = false;

  Future<void> _pickDay(DateTime? d) async {
    final fetch = d != null && dayNeedsFetch(d);
    setState(() {
      _day = d;
      _dayLoading = fetch;
    });
    if (_page.hasClients) _page.jumpTo(0);
    if (!fetch) return;
    await context.storeOnce.refreshScores(from: d);
    if (mounted && _day == d) setState(() => _dayLoading = false);
  }

  /// Whether anything has scrolled up under the header.
  final _under = ValueNotifier(false);

  /// What the section of games still to come is called: Coming up, or the
  /// picked day's name.
  String _soonTitle = 'Coming up';

  /// Pressing Leagues opens the row of leagues; pressing it again folds it.
  bool _leaguesOpen = false;

  // Leagues opens and folds the row, and on a TV, where the row stays open, goes
  // back to every league. A league picked again goes back to all.
  void _pickLeague(String? v) => setState(() {
    if (v != null) {
      _league = v == _league ? null : v;
    } else if (isTv) {
      _league = null;
    } else {
      _leaguesOpen = !_leaguesOpen;
    }
  });

  @override
  void initState() {
    super.initState();
    _page.addListener(() => _under.value = _page.offset > 2);
  }

  @override
  void dispose() {
    _edge.stop();
    _page.dispose();
    _find.dispose();
    _under.dispose();
    super.dispose();
  }
  bool _picking = false;
  final _picks = <String, MultiPick>{};

  void _toggle(Row0 g) {
    final id = g['id'] as String;
    final s = context.storeOnce;
    setState(() {
      if (_picks.remove(id) == null && _picks.length < multiMost) {
        _picks[id] = MultiPick(g, s.scout.feeds(g, gameKeys(g)).firstOrNull);
      }
    });
  }

  void _stopPicking() => setState(() {
    _picking = false;
    _picks.clear();
  });

  void _open() {
    final ids = {for (final p in _picks.values) ?p.feed?.id};
    if (ids.isEmpty) return;
    context.go('/multiview?add=${ids.map(Uri.encodeComponent).join(',')}');
  }

  // The page stays and only its contents change, so a new tab costs a repaint
  // rather than building every card again.
  void _pickSport(String sport) {
    setState(() {
      _sport = sport;
      _league = null;
    });
    if (_page.hasClients) _page.jumpTo(0);
  }

  // Keeps to the tab that is open, and a new tab keeps the words.
  void _search(String text) {
    setState(() => _q = text);
    if (_page.hasClients) _page.jumpTo(0);
  }

  void _clearSearch() {
    _find.clear();
    _search('');
  }

  Widget _card(Row0 g) => PickHold(on: _picking, child: GameCard(g, picked: _picks.containsKey(g['id']), onPick: _picking ? () => _toggle(g) : null, followed: _p.followed, hide: _p.hideScores));

  Widget _grid(List<Row0> games) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 28),
    sliver: SliverGrid(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 400, mainAxisExtent: GameCard.height, mainAxisSpacing: 12, crossAxisSpacing: 12),
      delegate: SliverChildBuilderDelegate((_, i) => _card(games[i]), childCount: games.length),
    ),
  );

  /// Live now, each competition apart under its own name, as on Lumen's phone (the owner, 2026-12-02),
  /// in the order the games come: the owner's sports, then each one's leagues.
  List<Widget> _liveByLeague(List<Row0> games, {String? drag, String? fold}) {
    if (games.isEmpty) return const [];
    if (isTv) return _section('Live now', games, drag: drag, fold: fold);
    final key = fold ?? '$_sport/Live now';
    final groups = <String, List<Row0>>{};
    for (final g in games) {
      (groups['${g['league'] ?? ''}'] ??= []).add(g);
    }
    if (groups.length == 1) return _section('Live now', games, drag: drag, fold: fold);
    return [
      _head(key, 'Live now', drag: drag),
      if (_unfolded(key))
        for (final e in groups.entries) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(28, 14, 28, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  ?leagueBadge(e.key, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(e.key.isEmpty ? 'Other' : e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(16, w: FontWeight.w700))),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFE53935), borderRadius: BorderRadius.circular(6)),
                    child: Text('${e.value.length} live', style: ts(11.5, w: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ),
          _grid(e.value),
        ],
    ];
  }

  List<Widget> _section(String title, List<Row0> games, {String? drag, String? fold}) {
    if (games.isEmpty) return const [];
    // One row each, so Down moves a section at a time and Right goes through it.
    if (isTv) return [SliverToBoxAdapter(child: Shelf(title, key: ValueKey(title), count: games.length, itemWidth: 340, height: GameCard.height, item: (_, i) => _card(games[i])))];
    final key = fold ?? '$_sport/$title';
    return [_head(key, title, drag: drag), if (_unfolded(key)) _grid(games)];
  }

  // Titles fold their games away on a press, and a TV keeps everything open.
  Set<String> _folded = const {};
  bool _unfolded(String key) => isTv || !_folded.contains(key);

  Widget _fold(String key, String label, {double size = 22, Color? color, Widget? leading}) =>
      FoldTitle(label, open: _unfolded(key), size: size, color: color, leading: leading, onTap: () => context.storeOnce.toggleFold(key));

  Widget _head(String key, String title, {String? drag}) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(28, 32, 28, 12),
    sliver: SliverToBoxAdapter(child: _grab(drag, title, _fold(key, title))),
  );

  // On All, a desktop title can be dragged onto another to move its section.
  List<String> _order = const [];
  late final _edge = EdgeScroll(_page, top: _headShort);

  Widget _grab(String? id, String label, Widget title) => id == null || isTv
      ? title
      : DragTitle(id: id, label: label, order: _order, edge: _edge, onMove: (from, to) => context.storeOnce.saveAllOrder(movedTo(_order, from, to)), child: title);

  // Tournaments are how tennis and golf are followed, so a section splits by them.
  List<Widget> _sectionByEvent(String title, List<Row0> games) {
    if (games.isEmpty || isTv) return _section(title, games);
    final byEvent = <String, List<Row0>>{};
    for (final g in games) {
      (byEvent['${g['event'] ?? g['league']}'] ??= []).add(g);
    }
    if (byEvent.length == 1) return _section(title, games);
    // Leagues keep their usual order. Tournaments keep the order they start in.
    // In one sport, either can be dragged into the order wanted.
    int rank(String name) => leagueList.indexWhere((l) => l.name == name);
    final groups = byEvent.entries.toList();
    if (groups.every((e) => rank(e.key) >= 0)) groups.sort((a, b) => rank(a.key).compareTo(rank(b.key)));
    final sport = _sport;
    final s = context.storeOnce;
    final usual = [for (final l in leagueList) if (l.sport == sport) l.name];
    final order = _p.leagueOrder(sport, [...usual, for (final e in groups) if (!usual.contains(e.key)) e.key]);
    if (sport != _everything) groups.sort((a, b) => order.indexOf(a.key).compareTo(order.indexOf(b.key)));
    final head = '$sport/$title';
    Widget label(String key) {
      final text = _fold('$head/$key', key, size: 15, color: Ink0.dim, leading: leagueBadge(key));
      if (sport == _everything) return text;
      return DragTitle(id: key, label: key, order: order, edge: _edge, onMove: (from, to) => s.saveLeagueOrder(sport, movedTo(order, from, to)), child: text);
    }

    return [
      _head(head, title),
      if (_unfolded(head))
        for (final e in groups) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(28, 6, 28, 10),
            sliver: SliverToBoxAdapter(child: label(e.key)),
          ),
          if (_unfolded('$head/${e.key}')) _grid(e.value),
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
        ],
    ];
  }

  int _hidden(Store s) => _p.hiddenSports.length;

  // The top bar, built in sports_header.dart.
  Widget _header(Store s) => SportsHeader(
    find: _find,
    onSearch: _search,
    hideScores: _p.hideScores,
    onHideScores: () => s.setHideScores(!_p.hideScores),
    picking: _picking,
    onPicking: _picking ? _stopPicking : () => setState(() => _picking = true),
    hidden: _hidden(s),
    onFavorites: () => showDialog<void>(context: context, builder: (_) => const TeamsDialog()),
    onHideSports: _hideSports,
    onArrange: () => showCustomizeSports(context),
  );

  Widget _tab(String sport, int? count, List<String> liked) {
    final fav = liked.contains(sport);
    final tag = Tag(count == null || count == 0 ? sport : '$sport  $count', icon: sport == _everything ? null : (fav ? Icons.star_rounded : sportIcon(sport)), on: _sport == sport, onTap: () => _pickSport(sport));
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: sport == _everything
          ? tag
          : Builder(
              builder: (c) => TvMenu(
                onMenu: () => _sportMenu(c, sport, null),
                child: GestureDetector(behavior: HitTestBehavior.translucent, onSecondaryTapUp: (d) => _sportMenu(c, sport, d.globalPosition), child: tag),
              ),
            ),
    );
  }

  void _hideSports() => showDialog<void>(context: context, builder: (_) => const HiddenSportsDialog());

  Future<void> _sportMenu(BuildContext c, String sport, Offset? at) async {
    final s = c.storeOnce;
    final fav = s.favoriteSports.contains(sport);
    final pick = await menuAt(c, at, [
      (fav ? Icons.star_rounded : Icons.star_outline_rounded, fav ? 'Remove from favorites' : 'Add to favorites'),
      (Icons.visibility_off_outlined, 'Hide $sport'),
    ]);
    if (pick == 0) s.toggleFavoriteSport(sport);
    if (pick == 1 && mounted) {
      if (_sport == sport) _pickSport(_everything);
      s.setSportHidden(sport, true);
    }
  }

  Future<void> _leagueMenu(BuildContext c, String? league, Offset? at) async {
    final s = c.storeOnce;
    if (league == null) {
      final sport = _sport;
      final pick = await menuAt(c, at, [(Icons.tune_rounded, 'Customize leagues')]);
      if (pick == 0 && mounted) await showCustomizeLeagues(context, sport);
      return;
    }
    final pick = await menuAt(c, at, [(Icons.visibility_off_outlined, 'Hide $league')]);
    if (pick == 0 && mounted) {
      if (_league == league) setState(() => _league = null);
      s.setLeagueHidden(league, true);
    }
  }

  // Every sport stays here even on a quiet day, so tennis is always one click.
  // Favorites lead, and everything else keeps its place.
  Widget _tabs(Board all) {
    final s = context.storeOnce;
    final counts = s.sportCounts(all);
    final hidden = _p.hiddenSports;
    final liked = [for (final x in _p.liked) if (!hidden.contains(x)) x];
    // Favorites lead and the rest keep the usual order, until the person drags
    // a sport somewhere else (the owner, 2026-11-17); All always comes first.
    final usual = [
      ...liked,
      for (final sport in sports)
        if (!liked.contains(sport) && !hidden.contains(sport)) sport,
      for (final sport in unscheduledSports)
        if (!liked.contains(sport) && !hidden.contains(sport)) sport,
    ];
    final order = orderedLike(usual, s.sportTabOrder);
    Widget tab(String sport) => _tab(sport, sports.contains(sport) ? counts[sport] : null, liked);
    final pad = EdgeInsets.symmetric(horizontal: 28, vertical: tvListPad.top);
    return SizedBox(
      // Tall enough that a lit pill and its rim are not cut off.
      height: 36 + tvListPad.vertical,
      child: Strip0.list(
        // A remote has nothing to drag with, so a TV keeps the plain bar.
        builder: (c) => isTv
            ? ListView(
                controller: c,
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                padding: pad,
                children: [_tab(_everything, all.all.length, liked), for (final sport in order) tab(sport)],
              )
            : ReorderableListView(
                scrollController: c,
                scrollDirection: Axis.horizontal,
                clipBehavior: tvClip,
                padding: pad,
                buildDefaultDragHandles: false,
                header: _tab(_everything, all.all.length, liked),
                proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
                onReorderItem: (from, to) {
                  final next = [...order];
                  next.insert(to, next.removeAt(from));
                  s.setSportTabOrder(next);
                  setState(() {});
                },
                children: [
                  // A press and a drag moves a sport along the bar; a click still picks it.
                  for (var i = 0; i < order.length; i++)
                    KeyedSubtree(
                      key: ValueKey('sport tab ${order[i]}'),
                      child: ReorderableDragStartListener(index: i, child: tab(order[i])),
                    ),
                ],
              ),
      ),
    );
  }

  // Every league stays listed on a quiet week, in the same order, so each is always one click.
  List<String> _leagueNames() {
    final hidden = _p.hiddenLeagues;
    return [for (final l in leagueList.where((l) => l.sport == _sport && !hidden.contains(l.name))) l.name];
  }

  // The big leagues first, in their usual order, whatever is on today: the NBA
  // always leads basketball (the owner's call, 2026-11-06). Each says how many
  // games it has, so a busy smaller league still shows it is on.
  Widget _leagues(Board b) {
    int count(String n) => b.all.where((g) => g['league'] == n).length;
    // The usual order holds until the user puts them in an order of their own.
    final names = _p.leagueOrder(_sport, _leagueNames());
    String label(String n) => count(n) == 0 ? leagueShort(n) : '${leagueShort(n)}  ${count(n)}';
    final picked = _league;
    // Folded, the row shows Leagues and any league picked. Pressing Leagues
    // opens it to every league. A TV keeps it open, as it moves by focus.
    final open = _leaguesOpen || isTv;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: AnimatedSize(
                duration: motion(context, quick),
                curve: ease,
                alignment: Alignment.centerLeft,
                child: Strip0(
                  child: Picker0<String?>(
                    items: {null: 'Leagues', for (final n in names) if (open || n == picked) n: label(n)},
                    value: picked,
                    onPick: _pickLeague,
                    onMenu: _leagueMenu,
                    leading: (v) => leagueBadge(v, size: 16),
                  ),
                ),
              ),
            ),
            if (!isTv) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(open ? Icons.keyboard_arrow_left_rounded : Icons.keyboard_arrow_right_rounded, size: 20, color: Ink0.faint)),
          ],
        ),
      ),
    );
  }

  // The front page: what is on now, then a shelf per sport with anything on.
  List<Widget> _everythingView(Store s, Board all) {
    // Dragging moves a section among all of them, including those empty today.
    _order = allSections(_p.shown, sportsInOrder(_p.liked), _p.allOrder);
    return [
      for (final id in _order)
        ...switch (id) {
          'teams' => _section('Your teams', _yourGames(all), drag: id, fold: 'all/$id'),
          // Every game on now, in your order of sports, then each sport's own order of leagues.
          'live' => _liveByLeague(inSportOrder(all.live, [for (final x in _order) if (x.startsWith('sport:')) x.substring('sport:'.length)], _p.leagueOrder), drag: id, fold: 'all/$id'),
          'later' => _section('Today', all.later.take(9).toList(), drag: id, fold: 'all/$id'),
          'soon' => _section(_soonTitle, all.soon.take(9).toList(), drag: id, fold: 'all/$id'),
          'finished' => const <Widget>[],
          _ => _shelf(id, id.substring('sport:'.length), all),
        },
    ];
  }

  List<Widget> _shelf(String id, String sport, Board all) {
    final b = all.ofSport(sport);
    final games = [...b.live, ...b.later, ...b.soon].take(16).toList();
    if (games.isEmpty) return const [];
    final key = 'all/$id';
    if (!_unfolded(key)) {
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 2),
          sliver: SliverToBoxAdapter(child: SizedBox(height: 38, child: _grab(id, sport, _fold(key, sport, leading: Icon(sportIcon(sport), size: 22, color: Ink0.dim))))),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: Shelf(
          sport,
          key: ValueKey(id),
          count: games.length,
          itemWidth: 340,
          height: GameCard.height,
          more: 'See all',
          onMore: () => _pickSport(sport),
          item: (_, i) => _card(games[i]),
          wrapTitle: (t) => isTv ? t : _grab(id, sport, _fold(key, sport, leading: Icon(sportIcon(sport), size: 22, color: Ink0.dim))),
        ),
      ),
    ];
  }

  // A sport's sections, or search results, in the order Customize keeps.
  List<Widget> _inOrder(Board b, List<Widget> Function(String, List<Row0>) part, {List<Widget> teams = const []}) => [
    for (final id in _p.shown)
      ...switch (id) {
        'teams' => teams,
        'live' => part('Live now', b.live),
        'later' => part('Today', b.later),
        'soon' => part(_soonTitle, b.soon),
        _ => const <Widget>[],
      },
  ];

  List<Widget> _foundView(Board b) {
    final place = _sport == _everything ? 'on the schedule' : 'in $_sport';
    if (b.all.isEmpty) {
      return [SliverFillRemaining(hasScrollBody: false, child: Blank('No games match "$_q"', 'Nothing $place for the next few days. Channels and the guide may still have it.', action: SearchEverything(_q)))];
    }
    return [
      ..._inOrder(b, _sectionByEvent),
      SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(28, 16, 28, 0), child: Align(alignment: Alignment.centerLeft, child: SearchEverything(_q)))),
    ];
  }

  List<Widget> _sportView(Board b) {
    // Tournaments split tennis and golf. Elsewhere, All splits by league, so
    // Soccer reads as La Liga, Premier League and so on.
    final byEvent = _sport == 'Tennis' || _sport == 'Golf' || _sport == 'Racing' || _sport == 'Fighting' || _league == null;
    final part = byEvent ? _sectionByEvent : _section;
    return [
      if (b.all.isEmpty) SliverToBoxAdapter(child: SizedBox(height: 260, child: Blank('No ${_league ?? _sport} games', _day == null ? 'Nothing is on the schedule for the next few days.' : 'Nothing is on the schedule for ${dayLabel(_day!)}.'))),
      ..._inOrder(b, part, teams: _league == null ? _section('Your teams', _yourGames(b)) : const []),
      SliverToBoxAdapter(child: OnYourGuide(_sport)),
    ];
  }

  // What the page last read from the store, and whether the store has changed since.
  late SportsPrefs _p;
  Board? _all;
  DateTime? _boardDay;
  bool _stale = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stale = true;
  }

  List<Row0> _yourGames(Board b) {
    final mine = _p.followed;
    return mine.isEmpty ? const [] : [...b.live, ...b.later, ...b.soon].where((g) => gameKeys(g).any(mine.contains)).take(9).toList();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    // The games and settings are read again only when the store changes or
    // another day is picked. Picking a tab, a league or a section reuses them.
    if (_stale || _boardDay != _day || _all == null) {
      _stale = false;
      _boardDay = _day;
      _p = SportsPrefs(s);
      _folded = _p.folded;
      final today = dayOnly(DateTime.now());
      final onToday = _day == null || _day == today;
      // A hidden sport or league leaves the tabs, the All page and its counts.
      // Results stay with their competition. With no day picked, only today's.
      _all = (_day == null ? s.board() : s.dayBoard(_day!))
          .without(_p.hiddenSports, _p.hiddenLeagues)
          .resultsInPlace(today: onToday, since: _day == null ? today.millisecondsSinceEpoch ~/ 1000 : 0);
      _soonTitle = onToday ? 'Coming up' : dayLabel(_day!);
    }
    final all = _all!;
    if (_p.hiddenSports.contains(_sport)) {
      _sport = _everything;
      _league = null;
    }
    if (_p.hiddenLeagues.contains(_league)) _league = null;
    final inSport = _sport == _everything ? all : all.ofSport(_sport);
    final b = _league == null ? inSport : inSport.only(_league!);
    final unscheduled = unscheduledSports.contains(_sport);
    final found = _q.isEmpty ? null : b.matching(_q);
    final rows = _sport != _everything && _leagueNames().length >= 2;
    final days = !unscheduled;
    final top = (rows ? _headTall : _headShort) + (days ? dayRowH : 0);
    _edge.top = top;
    final head = Padding(
      padding: EdgeInsets.only(bottom: isTv ? 6 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_header(s), _tabs(all), if (days) DayBar(value: _day, onPick: _pickDay), if (rows) _leagues(inSport)],
      ),
    );
    return TvBackScope(
      active: _picking || _league != null || _q.isNotEmpty || _day != null,
      onBack: () {
        if (_picking) return _stopPicking();
        if (_q.isNotEmpty) return _clearSearch();
        if (_league != null) return setState(() => _league = null);
        _pickDay(null);
      },
      child: PickLayer(
      tray: _picking ? PickTray(_picks.values.toList(), onRemove: _toggle, onOpen: _open) : null,
      child: Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
          // A TV moves card by card, so its header goes up with the page rather
          // than staying pinned over cards, and comes back with focus.
          child: TvInset(
            top: isTv ? 0 : top,
            child: CustomScrollView(
              controller: _page,
              clipBehavior: tvClip,
              slivers: [
                SliverToBoxAdapter(child: isTv ? head : SizedBox(height: top)),
                if (found == null && !unscheduled && _day != null && (_dayLoading || (_sport == _everything && b.all.isEmpty)))
                  SliverFillRemaining(hasScrollBody: false, child: _dayLoading ? Blank('Loading ${dayLabel(_day!)}', 'Reading the scores for that day.') : Blank('No games ${dayLabel(_day!)}', 'Nothing is on the schedule for that day.'))
                else if (found == null && !unscheduled && _sport == _everything && b.all.isEmpty)
                  const SliverFillRemaining(hasScrollBody: false, child: Blank('No games loaded', 'Scores appear here when the live feed responds. Check your connection if this stays empty.'))
                else
                  // Focus starts on the first game, below the header.
                  TvStart(
                    child: SliverMainAxisGroup(
                      slivers: [
                        if (found != null)
                          ..._foundView(found)
                        else if (unscheduled)
                          SliverToBoxAdapter(child: OnYourGuide(_sport, alone: true))
                        else if (_sport == _everything)
                          ..._everythingView(s, b)
                        else ..._sportView(b),
                      ],
                    ),
                  ),
                SliverToBoxAdapter(child: SizedBox(height: _picking && !isTv ? 130 : 36)),
              ],
            ),
          ),
          ),
        ),
        if (!isTv)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Stack(
              children: [
                // The header sits on the page. Glass only arrives with something to
                // cover, so at rest nothing marks it off from what is below.
                Positioned.fill(
                  child: IgnorePointer(
                    child: ValueListenableBuilder(
                      valueListenable: _under,
                      builder: (_, under, _) => AnimatedOpacity(
                        opacity: under ? 1 : 0,
                        duration: motion(context, quick),
                        curve: ease,
                        child: under ? const _HeadGlass() : const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                head,
              ],
            ),
          ),
      ],
      ),
      ),
    );
  }
}
