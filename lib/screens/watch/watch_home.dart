import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/addons/addon_client.dart';
import '../../core/addons/stremio.dart';
import '../../core/addons/watch_preview.dart' show previewTvAfter;
import '../../core/addons/watch_collections.dart';
import '../../core/addons/watch_rows.dart';
import '../../core/data/addon_data.dart';
import '../../core/data/profile_data.dart' show ProfileData;
import '../../core/data/watch_progress_data.dart';
import '../../ui/look.dart';
import '../../ui/tv.dart';
import '../../core/data/look_data.dart' show LookData;
import '../../core/data/watch_look_data.dart';
import '../../ui/watch_look.dart';
import '../../core/addons/watch_filter.dart';
import 'watch_go.dart' show watchOpenTitle;
import 'watch_collections_view.dart';
import 'watch_continue.dart';
import 'watch_customize.dart';
import 'watch_filters.dart';
import 'watch_grid.dart';
import 'watch_hero.dart';
import 'watch_home_rows.dart';
import 'watch_hover.dart';
import 'watch_hover_card.dart';
import 'watch_preview.dart';
import 'watch_soon.dart';

// The TV rail already sits on the left, so the page needs less margin there.
const _tvSide = 24.0;

// Height kept for the filter menus where no banner is under them.
const _menusRoom = 72.0;

/// Further pages of one row, asked for with `skip` as the row nears its end.
class _Pages {
  final items = <MetaPreview>[];
  int got = 0;
  bool busy = false;
  bool done = false;
}

/// Movies & Shows: Home. A banner, then a row for every addon catalog.
class WatchHome extends StatefulWidget {
  const WatchHome({super.key, this.customize = false});

  /// Opens with Customize already open beside the page, as Settings' Home
  /// rows key asks.
  final bool customize;
  @override
  State<WatchHome> createState() => _WatchHomeState();
}

class _WatchHomeState extends State<WatchHome> with WatchFiltering<WatchHome> {
  /// The rows as last shown, kept while the app runs: Movies opened again shows them at once while they're read
  /// again, not an empty page first (the owner, 2026-12-21: dark, then the films, each time).
  static List<WatchRow>? _last;
  static Object? _lastFor;
  List<WatchRow>? _rows;
  bool _ready = false;
  final _pages = <String, _Pages>{};

  // On a TV the banner follows the focused poster once focus rests.
  MetaPreview? _banner;
  Timer? _bannerWait;
  final _first = FocusNode(debugLabel: 'watch first poster');
  final _firstCard = FocusNode(debugLabel: 'watch continue first');
  final _area = FocusNode(debugLabel: 'watch home', canRequestFocus: false, skipTraversal: true);
  bool _entered = false;

  // The PC hover cards, closed when the page changes under them.
  final _hover = GlobalKey<WatchHoverHostState>();

  // The filter menus keep their state between the banner and the grid.
  final _bar = GlobalKey(debugLabel: 'watch filters');
  final _barFirst = FocusNode(debugLabel: 'watch filter type');
  final _rowsScope = FocusScopeNode(debugLabel: 'watch home rows');
  final _grid = ScrollController();

  @override
  ValueNotifier<WatchFilter> choiceIn(WatchFilterScope scope) => scope.home;

  @override
  void initState() {
    super.initState();
    // another profile's rows are never shown here
    final me = context.storeOnce.openProfile.id;
    if (_lastFor != me) _last = null;
    _lastFor = me;
    _rows = _last;
    unawaited(_start());
    _ready = true;
  }

  // A new profile gets its starter addons first, so its Home has rows the first time.
  // The rows at once; the starter addons checked after, behind them, and the rows read again only if one was
  // added. Waiting on them first kept Movies black for seconds when one didn't answer (the owner, 2026-12-21).
  Future<void> _start() async {
    final s = context.storeOnce;
    // after this frame: reading the rows tells the store, which can't change while the page is being built
    await Future<void>.microtask(() {});
    if (!mounted) return;
    final before = s.watchAddons().length;
    final rows = s.loadHomeRows(_got);
    await s.addStarterAddons();
    if (mounted && s.watchAddons().length != before) {
      await s.loadHomeRows(_got);
    } else {
      await rows;
    }
  }

  @override
  void dispose() {
    _bannerWait?.cancel();
    _first.dispose();
    _firstCard.dispose();
    _area.dispose();
    _barFirst.dispose();
    _rowsScope.dispose();
    _grid.dispose();
    super.dispose();
  }

  void _choose(WatchFilter f) {
    _hover.currentState?.shut();
    filter = f;
  }

  @override
  void settledChanged() {
    if (_grid.hasClients) _grid.jumpTo(0);
  }

  // The three menus, or nothing when no addon can answer them.
  // none with the rail on the left: Search, Library and Downloads are on it (the owner, 2026-12-02)
  Widget? _menus() => !isTv && context.store.railMenu ? null : plan.shown || !isTv ? WatchFilterBar(key: _bar, plan: plan, filter: filter, firstNode: _barFirst, onChanged: _choose, places: true) : null;

  // Once anything is picked, the banner and rows give way to one grid.
  Widget _filtered(double side) {
    final f = settled;
    final feed = this.feed;
    return CustomScrollView(
      controller: _grid,
      clipBehavior: tvClip,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(padding: EdgeInsets.fromLTRB(side, isTv ? tvSafe.top + 4 : W0.top, side, 22), child: _menus()),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 14),
            child: Text(
              plan.title(f),
              key: const ValueKey('watch grid title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: wt(isTv ? 26 : 30, w: FontWeight.w800, spacing: -0.6),
            ),
          ),
        ),
        if (feed == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Text('Nothing matches these choices.', style: wt(16, c: W0.text2)),
            ),
          )
        else
          WatchGridSliver(feed: feed, side: side, onOpen: _open, empty: 'Nothing matches these choices yet.'),
      ],
    );
  }

  // On a TV, Up from the top row reaches the menus over the banner, and Left
  // past the first poster reaches the rail, as the frame does.
  void _moveInRows(TraversalDirection d, bool menus) {
    final at = FocusManager.instance.primaryFocus;
    if (at == null || tvMove(at, d)) return;
    final c = at.context;
    if (c != null && tvScrollOn(c, d)) return;
    if (d == TraversalDirection.up && menus && _barFirst.context != null) return _barFirst.requestFocus();
    if (d == TraversalDirection.left) tvNav.toBar?.call();
  }

  // The menus over the top of the banner, at the page's side margin.
  Widget _overTop(Widget below, double side) {
    final menus = _menus();
    if (menus == null) return below;
    return Stack(
      children: [
        below,
        Positioned(left: side, right: side, top: W0.top, child: menus),
      ],
    );
  }

  void _got(List<WatchRow> rows) {
    if (!mounted) return;
    // a row still being read keeps what it showed last time
    final was = {for (final r in _last ?? const <WatchRow>[]) r.key: r};
    rows = [for (final r in rows) r.items.isEmpty && r.problem == null && (was[r.key]?.items.isNotEmpty ?? false) ? was[r.key]! : r];
    _last = rows;
    // The first answer comes while the page is still being set up.
    if (!_ready) {
      _rows = rows;
    } else {
      setState(() => _rows = rows);
    }
    if (isTv && !_entered) WidgetsBinding.instance.addPostFrameCallback((_) => _enter());
  }

  // A TV starts on the first Continue watching card, or else the first poster,
  // once there is one, unless focus already moved somewhere on this page.
  void _enter() {
    final to = _firstCard.context != null ? _firstCard : _first;
    if (!mounted || _entered || to.context == null) return;
    _entered = true;
    if (!_area.hasFocus) to.requestFocus();
  }

  List<MetaPreview> _items(WatchRow r) {
    final more = _pages[r.key]?.items;
    if (more == null || more.isEmpty) return withoutSoon(context.storeOnce, r.items, _soonFound);
    final seen = <String>{};
    return withoutSoon(context.storeOnce, [
      for (final m in [...r.items, ...more])
        if (seen.add(m.id)) m,
    ], _soonFound);
  }

  // A film found to be not out yet leaves the rows it was in.
  void _soonFound() {
    if (mounted) setState(() {});
  }

  VoidCallback? _moreFor(WatchRow r) {
    if (r.loading || r.problem != null || r.items.isEmpty) return null;
    if (!r.catalog.extra.any((e) => e.name == 'skip')) return null;
    if (_pages[r.key]?.done ?? false) return null;
    return () => _more(r);
  }

  Future<void> _more(WatchRow r) async {
    final pages = _pages.putIfAbsent(r.key, _Pages.new);
    if (pages.busy || pages.done) return;
    pages.busy = true;
    final store = context.storeOnce;
    try {
      final got = await store.watchFetch(r.addonId, AddonClient.catalogPath(r.catalog.type, r.catalog.id, skip: r.items.length + pages.got), parseMetas) ?? const <MetaPreview>[];
      if (!mounted) return;
      final had = {for (final m in _items(r)) m.id};
      setState(() {
        pages.got += got.length;
        pages.items.addAll(got);
        // An empty page, or one of titles already shown, means the end.
        pages.done = got.every((m) => had.contains(m.id));
      });
    } catch (_) {
      // A further page that fails just ends the row; what is shown stays.
      if (mounted) setState(() => pages.done = true);
    } finally {
      pages.busy = false;
    }
  }

  void _open(MetaPreview m) {
    _hover.currentState?.shut();
    watchOpenTitle(context, m.type, m.id);
  }

  void _focused(MetaPreview m) {
    _bannerWait?.cancel();
    _bannerWait = Timer(W0.hero, () {
      if (mounted) setState(() => _banner = m);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!settled.isEmpty) return WatchHoverHost(key: _hover, onOpen: _open, child: _filtered(isTv ? _tvSide : W0.side(context)));
    final rows = _rows;
    if (rows == null) return const SizedBox.expand();
    if (rows.isEmpty) {
      // Addons that only give streams, such as AIOStreams, bring no rows of their own.
      final names = [if (!context.store.moviesAddonsOff) for (final a in context.store.watchAddons(enabledOnly: true)) a.manifest.name];
      return _Empty(streamsOnly: names);
    }
    final shown = [
      for (final r in rows)
        if (r.loading || r.problem != null || _items(r).isNotEmpty) r,
    ];
    final lead = shown.where((r) => _items(r).isNotEmpty).firstOrNull;
    // Look, Banner from: the first row, one the person chose, or all of them.
    final hero = spotlightOr(context.store, () => mounted ? setState(() {}) : null, heroItems(context.store.heroFrom, shown, _items));
    // Posters open their hover cards over this, and a TV's banner plays its preview.
    final page = WatchHoverHost(key: _hover, onOpen: _open, child: isTv ? _tv(shown, lead, hero) : _pc(shown, lead, hero));
    if (isTv) return page;
    // Customize, at the top right as on our Movies Home, opens beside the page.
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: _custom ? (_) => setState(() => _custom = false) : null, child: page),
        ),
        if (!_custom)
          Positioned(
            top: W0.top + 8,
            right: 28,
            // on a dark plate of its own, so it shows over any banner (the owner, 2026-12-02)
            child: DecoratedBox(
              decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(999)),
              child: WPill('Customize', icon: Icons.tune_rounded, onTap: () => setState(() => _custom = true)),
            ),
          ),
        if (_custom)
          Positioned(
            top: W0.top,
            right: 0,
            bottom: 0,
            width: 480,
            child: WatchCustomizePanel(onClose: () => setState(() => _custom = false), onChanged: () => unawaited(context.storeOnce.loadHomeRows(_got))),
          ),
      ],
    );
  }

  late bool _custom = widget.customize;

  List<Widget> _rowViews(List<WatchRow> shown, WatchRow? lead, double side) => [
    if (context.store.continueWatching() case final started when started.isNotEmpty && context.store.continueShown)
      Padding(
        padding: EdgeInsets.only(bottom: isTv ? 18 : 26),
        child: WatchContinueRow(key: const ValueKey('watch continue'), items: started, side: side, firstNode: isTv ? _firstCard : null, onFocusItem: isTv ? _focused : null),
      ),
    // Collections, rows of big cards each a folder of titles, sit among the
    // rows in Home's one order; one never placed comes before the rows.
    for (final e in _mixed(shown))
      if (e case final WatchCollection c)
        Padding(
          padding: EdgeInsets.only(bottom: isTv ? 18 : 26),
          child: WatchCollectionRow(key: ValueKey('watch collection ${c.id}'), collection: c, side: side),
        )
      else if (e case (final int i, final WatchRow r))
        Padding(
          padding: EdgeInsets.only(bottom: isTv ? 18 : 26),
          child: WatchRowView(
            key: ValueKey(r.key),
            row: r,
            items: _items(r),
            side: side,
            onOpen: _open,
            onMore: _moreFor(r),
            onFocusItem: isTv ? _focused : null,
            firstNode: isTv && r == lead ? _first : null,
            onSeeAll: () => _seeAll(r),
            onArrange: (m) => _arrange(r, m),
            first: i == 0,
            last: i == shown.length - 1,
          ),
        ),
  ];

  List<Object> _mixed(List<WatchRow> shown) {
    final s = context.store;
    final cols = [
      // add-ons off: no collections either, Lumen's catalog alone (the owner, 2026-12-23)
      if (!s.moviesAddonsOff)
      for (final c in s.watchCollections)
        // one whose lists need a TMDB key shows too, saying so (WatchCollectionRow)
        if (!c.hidden && c.folders.any((f) => f.sources.isEmpty || context.storeOnce.folderSources(f).isNotEmpty || f.sources.any((x) => x.addon == 'vesper.catalog'))) c,
    ];
    final order = s.homeOrder;
    final entries = <(double, Object)>[
      for (final (i, c) in cols.indexed)
        (
          switch (order.indexOf(watchCollectionKey(c.id))) {
            -1 => -1000.0 + i,
            final at => at.toDouble(),
          },
          c,
        ),
      for (final (i, r) in shown.indexed)
        (
          switch (order.indexOf(r.key)) {
            -1 => 100000.0 + i,
            final at => at.toDouble(),
          },
          (i, r),
        ),
    ];
    final sorted = [for (var i = 0; i < entries.length; i++) i]..sort((a, b) => entries[a].$1 == entries[b].$1 ? a - b : entries[a].$1.compareTo(entries[b].$1));
    return [for (final i in sorted) entries[i].$2];
  }

  void _seeAll(WatchRow r) {
    _hover.currentState?.shut();
    context.push('/watch/all/${r.addonId}/${Uri.encodeComponent(r.catalog.type)}/${Uri.encodeComponent(r.catalog.id)}');
  }

  // Moves or hides a row for this profile, and shows the new order at once
  // with what each row already holds. Settings, Look brings hidden rows back.
  void _arrange(WatchRow r, RowMove m) {
    final s = context.storeOnce;
    switch (m) {
      case RowMove.up:
        s.moveHomeRow(r.key, -1);
      case RowMove.down:
        s.moveHomeRow(r.key, 1);
      case RowMove.hide:
        s.setHomeRowHidden(r.key, true);
    }
    final have = {for (final x in _rows ?? const <WatchRow>[]) x.key: x};
    setState(
      () => _rows = [
        for (final c in s.homeRowChoices())
          if (!c.hidden) ?have[c.key],
      ],
    );
  }

  Widget _pc(List<WatchRow> shown, WatchRow? lead, List<MetaPreview> hero) {
    final w = MediaQuery.sizeOf(context).width;
    final side = W0.side(context);
    final heroH = (w * 0.5).clamp(420.0, 560.0 * watchHeroScale(w));
    final banner = wlook(context).banner;
    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        _overTop(
          banner != WBanner.off && hero.isNotEmpty
              ? KeyedSubtree(
                  key: const ValueKey('watch hero'),
                  child: PcHero(items: hero.take(banner == WBanner.still ? 1 : 10).toList(), height: heroH, side: side, onOpen: _open),
                )
              // Rows still on their way keep the banner's room, so nothing jumps.
              : SizedBox(height: banner != WBanner.off && shown.any((r) => r.loading) ? heroH : (plan.shown ? W0.top + _menusRoom : W0.top)),
          side,
        ),
        ..._rowViews(shown, lead, side),
      ],
    );
  }

  Widget _tv(List<WatchRow> shown, WatchRow? lead, List<MetaPreview> hero) {
    // Changes follows the poster in focus, Still keeps the first title, Off has none.
    final mode = wlook(context).banner;
    final banner = mode == WBanner.off ? null : (mode == WBanner.still ? hero.firstOrNull : _banner ?? hero.firstOrNull);
    return Focus(
      focusNode: _area,
      child: LayoutBuilder(
        builder: (_, box) {
          final menus = _menus();
          final rowsH = mode == WBanner.off ? box.maxHeight - (menus == null ? 24 : _menusRoom + 12) : box.maxHeight * 0.52;
          return Stack(
            children: [
              // Once focus rests on a title, its muted preview plays in the banner.
              Positioned.fill(
                child: WatchBackdrop(
                  banner,
                  tv: true,
                  clip: banner == null || mode != WBanner.changes ? null : WatchPreviewClip(banner, key: ValueKey('watch tv preview ${banner.id}'), after: previewTvAfter),
                ),
              ),
              if (menus != null) Positioned(left: _tvSide, right: _tvSide, top: tvSafe.top + 4, child: menus),
              if (banner != null)
                Positioned(
                  left: _tvSide,
                  bottom: rowsH + 16,
                  width: math.max(box.maxWidth * 0.42, 320),
                  child: KeyedSubtree(
                    key: const ValueKey('watch hero'),
                    child: AnimatedSwitcher(
                      duration: motion(context, const Duration(milliseconds: 400)),
                      layoutBuilder: (now, old) => Stack(alignment: Alignment.bottomLeft, children: [...old, ?now]),
                      child: KeyedSubtree(key: ValueKey(banner.id), child: WatchTvBanner(banner)),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: rowsH,
                child: Actions(
                  actions: {
                    DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
                      onInvoke: (i) {
                        _moveInRows(i.direction, menus != null);
                        return null;
                      },
                    ),
                  },
                  // Its own scope, so moving about the rows never jumps to the menus.
                  child: FocusScope(
                    node: _rowsScope,
                    child: TvStart(
                      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: _rowViews(shown, lead, _tvSide)),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Nothing to show yet: no addons, or only addons that give streams without
/// lists of titles. Says which, and what to do.
class _Empty extends StatelessWidget {
  const _Empty({this.streamsOnly = const []});
  final List<String> streamsOnly;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, W0.top, 24, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.theaters_rounded, size: 48, color: W0.text3),
            const SizedBox(height: 16),
            if (streamsOnly.isEmpty)
              Text(
                'Add an addon to fill Movies & Shows. Paste its link on the Addons page.',
                textAlign: TextAlign.center,
                style: wt(18, c: W0.text2, height: 1.45),
              )
            else ...[
              Text(
                '${_names(streamsOnly)} ${streamsOnly.length == 1 ? 'gives' : 'give'} streams, but no lists of titles.',
                textAlign: TextAlign.center,
                style: wt(20, w: FontWeight.w700, height: 1.35),
              ),
              const SizedBox(height: 10),
              Text(
                'Home is built from lists of movies and series. Add an addon that has them, and your streams play from its titles.',
                textAlign: TextAlign.center,
                style: wt(16, c: W0.text2, height: 1.5),
              ),
            ],
            const SizedBox(height: 24),
            TvStart(
              child: WPlayPill('Add an addon', icon: Icons.add_rounded, onTap: () => context.go('/watch/addons')),
            ),
          ],
        ),
      ),
    ),
  );
}

String _names(List<String> n) => n.length <= 2 ? n.join(' and ') : '${n.take(n.length - 1).join(', ')} and ${n.last}';
